import Foundation
import UIKit

/// Synchro façon Spotify Connect (src/live.ts) : l'Apple TV se signale (SSE /api/live, kind « tv »), publie son état quand elle
/// joue et obéit aux autres appareils (PWA, appli iPhone) : transfert de la lecture (« takeover »), commandes « do ».
@MainActor
final class Live: ObservableObject {
    static let shared = Live()

    let me: String = {
        if let d = UserDefaults.standard.string(forKey: "music.device") { return d }
        let d = "tv-" + UUID().uuidString.prefix(8).lowercased()
        UserDefaults.standard.set(d, forKey: "music.device")
        return d
    }()
    var name: String { UserDefaults.standard.string(forKey: "music.name") ?? "Apple TV" }

    @Published private(set) var activeId: String?
    @Published private(set) var connected = false
    /// Dernier état publié par l'appareil actif (quand ce n'est pas l'Apple TV) : « Reprendre ici »
    @Published private(set) var remote: [String: Any]?

    private var task: Task<Void, Never>?
    private var timer: Timer?
    private var lastPub = Date.distantPast
    private var pubTask: Task<Void, Never>?
    private var claimSoon = false { didSet { if claimSoon { holdUntil = Date().addingTimeInterval(6) } } }
    /// Juste après avoir pris la main, l'ancien appareil publie encore un peu : on ne s'arrête pas pour autant.
    private var holdUntil = Date.distantPast
    private let player = Player.shared

    func connect() {
        guard task == nil, API.isPaired else { return }
        player.onChange = { [weak self] important in self?.publish(force: important) }
        task = Task { [weak self] in
            while !Task.isCancelled {
                await self?.listen()
                self?.connected = false
                try? await Task.sleep(nanoseconds: 3_000_000_000)
            }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { _ in
            Task { @MainActor in if Live.shared.player.playing { Live.shared.publish() } }
        }
    }
    func disconnect() {
        task?.cancel(); task = nil
        timer?.invalidate(); timer = nil
        connected = false
    }

    private func listen() async {
        var c = URLComponents(url: API.url("/api/live"), resolvingAgainstBaseURL: false)!
        c.queryItems = [.init(name: "id", value: me), .init(name: "name", value: name), .init(name: "kind", value: "tv")]
        var r = URLRequest(url: c.url!)
        r.timeoutInterval = 90
        r.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        guard let (bytes, resp) = try? await API.session.bytes(for: r), (resp as? HTTPURLResponse)?.statusCode == 200 else { return }
        connected = true
        do {
            for try await line in bytes.lines {
                guard line.hasPrefix("data: "), let d = line.dropFirst(6).data(using: .utf8),
                      let m = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { continue }
                handle(m)
            }
        } catch {}
    }

    private func handle(_ m: [String: Any]) {
        switch m["type"] as? String {
        case "ping":
            Task { try? await API.post("/api/live/alive", ["id": me]) }
        case "hello", "devices":
            activeId = m["activeId"] as? String
            if let st = m["state"] as? [String: Any] { remote = st }
        case "state":
            activeId = m["activeId"] as? String
            remote = m["state"] as? [String: Any]
            // un autre appareil a pris la main : on se tait (comme la PWA)
            if activeId != me, player.playing, Date() > holdUntil { player.pause() }
        case "cmd":
            command(m["cmd"] as? String ?? "", m["args"], from: m["from"] as? String)
        default: break
        }
    }

    private func command(_ cmd: String, _ args: Any?, from: String?) {
        let a = args as? [String: Any] ?? [:]
        switch cmd {
        case "takeover":
            claimSoon = true
            player.loadState(a, autoplay: true)
            player.showNowPlaying = true
            AppState.shared.wake()
            Task {
                // le son doit vraiment démarrer, sinon on prévient l'appareil qui a demandé
                try? await Task.sleep(nanoseconds: 12_000_000_000)
                if player.loading || !player.playing {
                    for to in Set([from, a["requester"] as? String].compactMap { $0 }) {
                        await send(to, "failed", ["message": "\(name) n'a pas pu lancer le son."])
                    }
                }
            }
        case "do":
            claimSoon = true
            perform(a["name"] as? String ?? "", a["args"] as? [Any] ?? [])
        case "pause": player.pause()
        case "transferTo":
            if let to = a["to"] as? String, to != me {
                var st = player.snapshot(); st["playing"] = true; st["requester"] = me
                Task { await send(to, "takeover", st) }
            }
        default: break
        }
    }

    private func perform(_ name: String, _ args: [Any]) {
        let tracks = { (i: Int) in (args.indices.contains(i) ? args[i] as? [Any] : nil)?.compactMap(Track.init(json:)) ?? [] }
        let num = { (i: Int) -> Double in args.indices.contains(i) ? ((args[i] as? Double) ?? Double(args[i] as? Int ?? 0)) : 0 }
        switch name {
        case "playList":
            let opts = args.indices.contains(3) ? args[3] as? [String: Any] : nil
            player.playList(tracks(0), at: Int(num(1)), source: args.indices.contains(2) ? args[2] as? [String: Any] : nil, shuffled: opts?["shuffle"] as? Bool ?? false)
            player.showNowPlaying = true
        case "playRadio", "startRadio":
            if let t = args.first.flatMap(Track.init(json:)) { player.playRadio(t, source: args.indices.contains(1) ? args[1] as? [String: Any] : nil); player.showNowPlaying = true }
        case "playNext": player.playNext(tracks(0))
        case "addToQueue": player.addToQueue(tracks(0))
        case "jump": player.jump(Int(num(0)))
        case "remove": player.remove(Int(num(0)))
        case "move": player.move(Int(num(0)), Int(num(1)))
        case "clearUpcoming": player.clearUpcoming()
        case "toggle": player.toggle()
        case "play": player.play()
        case "pause": player.pause()
        case "next": player.next()
        case "prev": player.prev()
        case "seek": player.seek(num(0))
        case "setVolume": player.setVolume(num(0))
        case "toggleShuffle": player.toggleShuffle()
        case "cycleRepeat": player.cycleRepeat()
        default: return
        }
        AppState.shared.wake()
    }

    /// Lecture lancée depuis la télécommande Siri : l'Apple TV prend la main.
    func claim() { claimSoon = true }

    func send(_ to: String, _ cmd: String, _ args: [String: Any]) async {
        _ = try? await API.post("/api/live/cmd", ["to": to, "from": me, "cmd": cmd, "args": args])
    }

    /// Publie l'état (limité à un envoi toutes les 400 ms). Un appareil en pause ne prend pas la main.
    func publish(force: Bool = false) {
        guard API.isPaired, player.current != nil else { return }
        if !player.playing && !claimSoon && activeId != me { return }
        pubTask?.cancel()
        let wait = max(0, 0.4 - Date().timeIntervalSince(lastPub))
        pubTask = Task {
            try? await Task.sleep(nanoseconds: UInt64(wait * 1e9))
            guard !Task.isCancelled else { return }
            lastPub = Date()
            let claim = claimSoon
            claimSoon = false
            if let d = try? await API.post("/api/live/state", ["id": me, "state": player.snapshot(), "claim": claim]),
               let r = try? JSONSerialization.jsonObject(with: d) as? [String: Any], r["active"] as? Bool == true {
                activeId = me
            }
        }
    }
}
