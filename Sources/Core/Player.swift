import AVFoundation
import MediaPlayer
import UIKit

/// Lecteur audio : file au format de la PWA, son relayé par le serveur (/api/audio/<id>), écran « À l'écoute » de tvOS,
/// commandes de la télécommande Siri. Chaque changement est publié sur /api/live (Live).
@MainActor
final class Player: ObservableObject {
    static let shared = Player()

    @Published private(set) var queue: [Track] = []
    @Published private(set) var idx = 0
    @Published private(set) var playing = false
    @Published private(set) var loading = false
    @Published private(set) var elapsed: Double = 0
    @Published private(set) var duration: Double = 0
    @Published private(set) var shuffle = false
    @Published private(set) var repeatMode = "off" // off | all | one
    @Published var autoplay = true
    @Published private(set) var volume: Double = 1
    private(set) var source: [String: Any]?
    /// Plein écran « En cours » demandé (ouverture automatique quand une lecture arrive d'un autre appareil)
    @Published var showNowPlaying = false

    var current: Track? { queue.indices.contains(idx) ? queue[idx] : nil }
    var upcoming: ArraySlice<Track> { queue.indices.contains(idx + 1) ? queue[(idx + 1)...] : [] }

    private let av = AVPlayer()
    private var timeObs: Any?
    private var artwork: MPMediaItemArtwork?
    private var radioBusy = false
    var onChange: ((_ important: Bool) -> Void)?

    init() {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, policy: .longFormAudio)
        timeObs = av.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.25, preferredTimescale: 600), queue: .main) { [weak self] t in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.elapsed = t.seconds.isFinite ? t.seconds : 0
                if let d = self.av.currentItem?.duration.seconds, d.isFinite, d > 0, self.current?.duration == nil { self.duration = d }
                let nowPlaying = self.av.timeControlStatus == .playing
                if self.loading && nowPlaying { self.loading = false; self.changed(true) }
            }
        }
        NotificationCenter.default.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: nil, queue: .main) { [weak self] n in
            MainActor.assumeIsolated {
                guard let self, (n.object as? AVPlayerItem) === self.av.currentItem else { return }
                self.ended()
            }
        }
        NotificationCenter.default.addObserver(forName: AVPlayerItem.failedToPlayToEndTimeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.next() }
        }
        remote()
    }

    // MARK: actions (mêmes noms que la PWA : la télécommande envoie {cmd:"do", args:{name, args}})

    func playList(_ tracks: [Track], at i: Int = 0, source: [String: Any]? = nil, shuffled: Bool = false) {
        guard !tracks.isEmpty else { return }
        let start = tracks[min(max(0, i), tracks.count - 1)]
        queue = tracks.map { var t = $0; t.auto = false; return t }
        idx = queue.firstIndex(of: { var s = start; s.auto = false; return s }()) ?? 0
        self.source = source
        if shuffled || shuffle { shuffle = true; shuffleUpcoming() }
        load(at: 0)
    }
    func playRadio(_ t: Track, source: [String: Any]? = nil) {
        var t = t; t.auto = false
        queue = [t]; idx = 0
        self.source = source ?? ["title": "Radio : \(t.title)"]
        load(at: 0)
        Task { await fillRadio(from: t.id, replace: true) }
    }
    func playNext(_ tracks: [Track]) { queue.insert(contentsOf: tracks, at: min(idx + 1, queue.count)); changed(true) }
    func addToQueue(_ tracks: [Track]) {
        let at = queue.lastIndex(where: { $0.auto != true }).map { max($0 + 1, idx + 1) } ?? queue.count
        queue.insert(contentsOf: tracks, at: min(at, queue.count)); changed(true)
    }
    func jump(_ i: Int) { guard queue.indices.contains(i) else { return }; idx = i; load(at: 0) }
    func remove(_ i: Int) { guard queue.indices.contains(i), i != idx else { return }; queue.remove(at: i); if i < idx { idx -= 1 }; changed(true) }
    func move(_ from: Int, _ to: Int) {
        guard queue.indices.contains(from), queue.indices.contains(to) else { return }
        let cur = current
        let t = queue.remove(at: from); queue.insert(t, at: to)
        idx = cur.flatMap { c in queue.firstIndex(of: c) } ?? idx
        changed(true)
    }
    func clearUpcoming() { if idx + 1 < queue.count { queue.removeSubrange((idx + 1)...) }; changed(true) }
    func toggle() { playing ? pause() : play() }
    func play() {
        guard current != nil else { return }
        if av.currentItem == nil { return load(at: elapsed) }
        av.play(); playing = true; changed(true)
    }
    func pause() { av.pause(); playing = false; changed(true) }
    func next() {
        guard idx + 1 < queue.count else {
            if repeatMode == "all", !queue.isEmpty { idx = 0; return load(at: 0) }
            return pause()
        }
        idx += 1; load(at: 0)
    }
    func prev() { if elapsed > 3 || idx == 0 { seek(0) } else { idx -= 1; load(at: 0) } }
    func seek(_ s: Double) { av.seek(to: CMTime(seconds: max(0, s), preferredTimescale: 600)); elapsed = max(0, s); changed(true) }
    func setVolume(_ v: Double) { volume = min(max(v, 0), 1); av.volume = Float(volume); changed(false) }
    func toggleShuffle() { shuffle.toggle(); if shuffle { shuffleUpcoming() }; changed(true) }
    func cycleRepeat() { repeatMode = ["off": "all", "all": "one"][repeatMode] ?? "off"; changed(true) }

    /// État complet reçu d'un autre appareil (transfert de lecture) — même forme que snapshot().
    func loadState(_ st: [String: Any], autoplay play: Bool = true) {
        let q = (st["queue"] as? [Any] ?? []).compactMap(Track.init(json:))
        guard !q.isEmpty else { return }
        queue = q
        idx = min(max(0, st["idx"] as? Int ?? 0), q.count - 1)
        shuffle = st["shuffle"] as? Bool ?? false
        repeatMode = st["repeat"] as? String ?? "off"
        source = st["source"] as? [String: Any]
        autoplay = st["autoplay"] as? Bool ?? true
        if let v = st["volume"] as? Double { volume = v; av.volume = Float(v) }
        let pos = (st["position"] as? Double) ?? Double(st["position"] as? Int ?? 0)
        load(at: pos, start: play)
    }
    func snapshot() -> [String: Any] {
        let start = max(0, idx - 30)
        let q = queue.isEmpty ? [] : Array(queue[start..<min(queue.count, idx + 120)])
        return [
            "queue": q.map(\.json), "idx": idx - start, "position": elapsed, "playing": playing,
            "shuffle": shuffle, "repeat": repeatMode, "source": source ?? NSNull(), "autoplay": autoplay,
            "volume": volume, "device": Live.shared.name,
        ]
    }

    // MARK: interne

    private func load(at position: Double, start: Bool = true) {
        guard let t = current else { return }
        try? AVAudioSession.sharedInstance().setActive(true)
        let asset = AVURLAsset(url: API.url("/api/audio/\(t.id)"), options: [AVURLAssetHTTPCookiesKey: API.cookies])
        av.replaceCurrentItem(with: AVPlayerItem(asset: asset))
        if position > 0 { av.seek(to: CMTime(seconds: position, preferredTimescale: 600)) }
        elapsed = position
        duration = t.duration ?? 0
        if start { av.play(); playing = true; loading = true } else { playing = false }
        artwork = nil
        changed(true)
        loadArtwork(t)
        if autoplay, queue.count - idx <= 2 { Task { await fillRadio(from: t.id, replace: false) } }
    }
    private func ended() {
        if repeatMode == "one" { seek(0); av.play(); return }
        next()
    }
    private func shuffleUpcoming() {
        guard idx + 1 < queue.count else { return }
        queue[(idx + 1)...].shuffle()
    }
    /// « À suivre » automatique : radio YouTube Music du titre (comme la PWA)
    private func fillRadio(from id: String, replace: Bool) async {
        guard !radioBusy else { return }
        radioBusy = true
        defer { radioBusy = false }
        let path = "/api/yt/watch?videoId=\(id)&limit=40" + (replace ? "" : "&radio=true")
        guard let d = try? await API.raw(path), let w = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return }
        let have = Set(queue.map(\.id))
        let add: [Track] = (w["tracks"] as? [[String: Any]] ?? []).compactMap { x in
            guard let vid = x["videoId"] as? String, !have.contains(vid) else { return nil }
            let artists = (x["artists"] as? [[String: Any]] ?? []).compactMap { a in (a["name"] as? String).map { Track.Named(name: $0, id: a["id"] as? String) } }
            let thumbs = (x["thumbnail"] as? [[String: Any]]) ?? (x["thumbnails"] as? [[String: Any]]) ?? []
            var u = thumbs.last?["url"] as? String ?? "https://i.ytimg.com/vi/\(vid)/hqdefault.jpg"
            if let r = u.range(of: #"=w\d+-h\d+.*$"#, options: .regularExpression) { u.replaceSubrange(r, with: "=w544-h544-l90-rj") }
            let len = (x["length"] as? String)?.split(separator: ":").compactMap { Double($0) }.reduce(0) { $0 * 60 + $1 }
            return Track(id: vid, title: x["title"] as? String ?? "", artists: artists, album: nil, thumb: "/api/img?u=\(API.q(u))", duration: len, auto: true)
        }
        guard !add.isEmpty else { return }
        queue.append(contentsOf: add)
        changed(false)
    }
    private func loadArtwork(_ t: Track) {
        guard let url = t.bigArtwork else { return }
        Task {
            guard let (data, _) = try? await API.session.data(from: url), let img = UIImage(data: data), current == t else { return }
            artwork = MPMediaItemArtwork(boundsSize: img.size) { _ in img }
            nowPlaying()
        }
    }
    private func changed(_ important: Bool) {
        nowPlaying()
        onChange?(important)
    }
    private func nowPlaying() {
        guard let t = current else { MPNowPlayingInfoCenter.default().nowPlayingInfo = nil; return }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: t.title,
            MPMediaItemPropertyArtist: t.artist,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: elapsed,
            MPNowPlayingInfoPropertyPlaybackRate: playing ? 1.0 : 0.0,
        ]
        if let a = t.album?.name { info[MPMediaItemPropertyAlbumTitle] = a }
        if let artwork { info[MPMediaItemPropertyArtwork] = artwork }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }
    private func remote() {
        let c = MPRemoteCommandCenter.shared()
        c.playCommand.addTarget { [weak self] _ in self?.play(); return .success }
        c.pauseCommand.addTarget { [weak self] _ in self?.pause(); return .success }
        c.togglePlayPauseCommand.addTarget { [weak self] _ in self?.toggle(); return .success }
        c.nextTrackCommand.addTarget { [weak self] _ in self?.next(); return .success }
        c.previousTrackCommand.addTarget { [weak self] _ in self?.prev(); return .success }
        c.changePlaybackPositionCommand.addTarget { [weak self] e in
            guard let e = e as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            self?.seek(e.positionTime); return .success
        }
    }
}
