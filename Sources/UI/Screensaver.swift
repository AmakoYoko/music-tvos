import SwiftUI

/// Économiseur de pochettes : murs de pochettes qui défilent lentement (sens alternés), le titre en cours en bas.
/// N'importe quelle touche le ferme ; lecture/pause agit directement.
struct ScreensaverView: View {
    @EnvironmentObject var state: AppState
    @EnvironmentObject var player: Player
    @State private var arts: [Artwork] = []
    @State private var start = Date()
    private let size: CGFloat = 330, gap: CGFloat = 26, rows = 4

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Color.black.ignoresSafeArea()
            if !arts.isEmpty {
                TimelineView(.animation(minimumInterval: 1 / 30)) { tl in
                    let t = tl.date.timeIntervalSince(start)
                    VStack(spacing: gap) {
                        ForEach(0..<rows, id: \.self) { r in wall(row: r, t: t) }
                    }
                    .rotationEffect(.degrees(-8))
                    .scaleEffect(1.25)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .ignoresSafeArea()
                .overlay(LinearGradient(colors: [.clear, .black.opacity(0.85)], startPoint: .center, endPoint: .bottom).ignoresSafeArea())
            }
            if let c = player.current {
                HStack(spacing: 26) {
                    Cover(url: c.artwork, radius: 10).frame(width: 110, height: 110)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(c.title).font(.system(size: 34, weight: .bold)).lineLimit(1)
                        Text(c.artist).font(.system(size: 26)).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
                    }
                    if player.playing { Image(systemName: "waveform").font(.system(size: 34)).symbolEffect(.variableColor.iterative) }
                }
                .padding(.leading, 100).padding(.bottom, 80)
            }
            // capte le focus : la première pression ferme l'économiseur sans agir sur l'écran du dessous
            Button { state.wake() } label: { Color.clear.frame(maxWidth: .infinity, maxHeight: .infinity) }
                .buttonStyle(Invisible())
                .onMoveCommand { _ in state.wake() }
                .onPlayPauseCommand { player.toggle(); state.wake() }
                .onExitCommand { state.wake() }
        }
        .task {
            arts = ((try? await API.get("/api/tv/artworks", as: Artworks.self))?.items ?? []).shuffled()
            if arts.isEmpty, let c = player.current { arts = [Artwork(image: c.thumb ?? "", title: c.title, subtitle: c.artist)] }
        }
    }

    private func wall(row r: Int, t: Double) -> some View {
        let per = max(1, arts.count / rows)
        let slice = (0..<max(per, 9)).map { arts[(r * per + $0) % arts.count] }
        let w = CGFloat(slice.count) * (size + gap)
        let speed = 14.0 + Double(r % 2) * 6
        var x = CGFloat(t * speed).truncatingRemainder(dividingBy: w)
        if r % 2 == 1 { x = -x }
        return HStack(spacing: gap) {
            ForEach(0..<(slice.count * 2), id: \.self) { i in
                Cover(url: API.url(slice[i % slice.count].image), radius: 14).frame(width: size, height: size)
            }
        }
        .offset(x: r % 2 == 0 ? -x : -w - x)
        .frame(width: 1920, alignment: .leading)
    }
}

private struct Invisible: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label.contentShape(Rectangle()) }
}
