import SwiftUI

/// Plein écran « En cours » : pochette, barre de lecture, paroles synchronisées ou file d'attente.
/// Télécommande : lecture/pause, gauche/droite = ±10 s (titre précédent/suivant depuis les boutons), Menu = retour.
struct NowPlayingView: View {
    @EnvironmentObject var player: Player
    @EnvironmentObject var state: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var panel = "lyrics" // lyrics | queue
    @State private var lyrics: Lyrics?
    @State private var lyricsFor: String?

    var body: some View {
        ZStack {
            background
            if let t = player.current {
                HStack(alignment: .center, spacing: 90) {
                    VStack(alignment: .leading, spacing: 34) {
                        Cover(url: t.bigArtwork, radius: 22)
                            .frame(width: 620, height: 620)
                            .shadow(color: .black.opacity(0.55), radius: 40, y: 26)
                            .scaleEffect(player.playing ? 1 : 0.92)
                            .animation(.spring(duration: 0.5), value: player.playing)
                        VStack(alignment: .leading, spacing: 6) {
                            Text(t.title).font(.system(size: 40, weight: .bold)).lineLimit(1)
                            Text(t.artist).font(.system(size: 30)).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
                        }
                        .frame(width: 620, alignment: .leading)
                        ProgressBar().frame(width: 620)
                        controls
                    }
                    .frame(width: 620)
                    Group {
                        if panel == "lyrics" { LyricsPanel(lyrics: lyrics) } else { QueuePanel() }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .padding(.horizontal, 100).padding(.vertical, 60)
            } else {
                Text("Rien en cours").font(.title2).foregroundStyle(.secondary)
            }
        }
        .ignoresSafeArea()
        .onPlayPauseCommand { player.toggle() }
        .onExitCommand { dismiss() }
        .task(id: player.current?.id) { await loadLyrics() }
        .fullScreenCover(isPresented: $state.saver) { ScreensaverView() }
    }

    private var controls: some View {
        HStack(spacing: 26) {
            Button { player.prev() } label: { Image(systemName: "backward.fill") }
            Button { player.toggle() } label: { Image(systemName: player.playing ? "pause.fill" : "play.fill").frame(width: 50) }
            Button { player.next() } label: { Image(systemName: "forward.fill") }
            Button { player.toggleShuffle() } label: { Image(systemName: "shuffle") }.foregroundStyle(player.shuffle ? state.accent : .primary)
            Button { player.cycleRepeat() } label: { Image(systemName: player.repeatMode == "one" ? "repeat.1" : "repeat") }
                .foregroundStyle(player.repeatMode == "off" ? .primary : state.accent)
            Button { panel = panel == "lyrics" ? "queue" : "lyrics" } label: { Image(systemName: panel == "lyrics" ? "list.bullet" : "quote.bubble") }
        }
        .font(.system(size: 30, weight: .semibold))
        .buttonStyle(.bordered)
        .buttonBorderShape(.circle)
    }

    /// Fond : pochette floutée et assombrie, qui suit le titre
    private var background: some View {
        ZStack {
            Color.black
            Cover(url: player.current?.bigArtwork, radius: 0)
                .scaleEffect(1.6).blur(radius: 120).opacity(0.7)
                .animation(.easeInOut(duration: 1.2), value: player.current?.id)
            LinearGradient(colors: [.black.opacity(0.15), .black.opacity(0.6)], startPoint: .top, endPoint: .bottom)
        }
        .ignoresSafeArea()
    }

    private func loadLyrics() async {
        guard let t = player.current, lyricsFor != t.id else { return }
        lyrics = nil
        lyricsFor = t.id
        let path = "/api/tv/lyrics/\(t.id)?title=\(API.q(t.title))&artist=\(API.q(t.artist))&duration=\(Int(t.duration ?? 0))"
        let l = try? await API.get(path, as: Lyrics.self)
        if player.current?.id == t.id { lyrics = l ?? Lyrics(lines: nil, text: nil, source: nil) }
    }
}

struct ProgressBar: View {
    @EnvironmentObject var player: Player
    var body: some View {
        let d = max(player.duration, 1)
        VStack(spacing: 10) {
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.25))
                    Capsule().fill(.white).frame(width: g.size.width * min(1, player.elapsed / d))
                }
            }
            .frame(height: 8)
            HStack {
                Text(clock(player.elapsed))
                Spacer()
                Text("-" + clock(max(0, d - player.elapsed)))
            }
            .font(.system(size: 22).monospacedDigit()).foregroundStyle(.white.opacity(0.6))
        }
    }
}

/// Paroles : la ligne en cours en grand et en blanc, défilement automatique, comme Apple Music
struct LyricsPanel: View {
    let lyrics: Lyrics?
    @EnvironmentObject var player: Player

    var body: some View {
        if let lines = lyrics?.lines, !lines.isEmpty {
            let cur = lines.lastIndex(where: { $0.t <= player.elapsed + 0.25 }) ?? -1
            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 34) {
                        Color.clear.frame(height: 300)
                        ForEach(Array(lines.enumerated()), id: \.offset) { i, l in
                            Text(l.text.isEmpty ? "♪" : l.text)
                                .font(.system(size: 50, weight: .heavy))
                                .foregroundStyle(.white.opacity(i == cur ? 1 : i < cur ? 0.35 : 0.5))
                                .blur(radius: i == cur ? 0 : abs(i - cur) > 2 ? 1.5 : 0.6)
                                .scaleEffect(i == cur ? 1 : 0.96, anchor: .leading)
                                .animation(.easeOut(duration: 0.35), value: cur)
                                .id(i)
                        }
                        Color.clear.frame(height: 500)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .focusable(false)
                .onChange(of: cur) { _, c in withAnimation(.easeInOut(duration: 0.6)) { proxy.scrollTo(max(c, 0), anchor: UnitPoint(x: 0, y: 0.35)) } }
            }
            .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.15), .init(color: .black, location: 0.8), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
        } else if let text = lyrics?.text {
            ScrollView { Text(text).font(.system(size: 34, weight: .semibold)).foregroundStyle(.white.opacity(0.85)).frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 60) }
        } else {
            VStack(spacing: 20) {
                if lyrics == nil { ProgressView() } else {
                    Image(systemName: "quote.bubble").font(.system(size: 70)).foregroundStyle(.white.opacity(0.4))
                    Text("Pas de paroles pour ce titre").font(.system(size: 30)).foregroundStyle(.white.opacity(0.5))
                }
            }
        }
    }
}

/// File d'attente : un clic saute au titre
struct QueuePanel: View {
    @EnvironmentObject var player: Player
    @EnvironmentObject var state: AppState
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("À suivre").font(.system(size: 34, weight: .bold))
            ScrollView(.vertical) {
                LazyVStack(spacing: 10) {
                    ForEach(Array(player.upcoming.enumerated()), id: \.offset) { off, t in
                        SongButton(track: t) { player.jump(player.idx + 1 + off) }
                    }
                }
                .padding(.vertical, 20)
            }
        }
    }
}
