import SwiftUI

/// Pochette chargée avec la session (cookies partagés), dégradé en attendant.
struct Cover: View {
    let url: URL?
    var radius: CGFloat = 14
    var round = false
    var body: some View {
        AsyncImage(url: url, transaction: Transaction(animation: .easeOut(duration: 0.25))) { phase in
            if let img = phase.image { img.resizable().scaledToFill() }
            else { LinearGradient(colors: [Color(white: 0.22), Color(white: 0.12)], startPoint: .top, endPoint: .bottom).overlay(Image(systemName: "music.note").font(.system(size: 50)).foregroundStyle(.white.opacity(0.25))) }
        }
        .clipShape(round ? AnyShape(Circle()) : AnyShape(RoundedRectangle(cornerRadius: radius, style: .continuous)))
    }
}

/// Une rangée envoyée par le serveur : cartes (albums, playlists, titres), ronds (artistes) ou liste de titres.
struct RowView: View {
    let row: Row
    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            if let t = row.title { Text(t).font(.system(size: 36, weight: .bold)).padding(.horizontal, 80) }
            if row.style == "songs" {
                SongGrid(items: row.items)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 44) {
                        ForEach(row.items) { ItemCard(item: $0, all: row.items, round: row.style == "round") }
                    }
                    .padding(.horizontal, 80).padding(.vertical, 24)
                }
                .scrollClipDisabled()
            }
        }
    }
}

struct ItemCard: View {
    let item: Item
    let all: [Item]
    var round = false
    @EnvironmentObject var state: AppState
    var size: CGFloat { round ? 240 : 300 }

    var body: some View {
        Group {
            if item.kind == "song", let t = item.track {
                Button { play(t) } label: { Cover(url: item.imageURL, round: round).frame(width: size, height: size) }
                    .contextMenu {
                        Button("Lancer la radio", systemImage: "dot.radiowaves.left.and.right") { state.radio(t) }
                        Button("Lire ensuite", systemImage: "text.insert") { Player.shared.playNext([t]) }
                        Button("Ajouter à la file", systemImage: "text.append") { Player.shared.addToQueue([t]) }
                    }
            } else {
                NavigationLink(value: Route.collection(kind: item.kind, id: item.id)) {
                    Cover(url: item.imageURL, round: round).frame(width: size, height: size)
                }
            }
        }
        .buttonStyle(.borderless)
        .overlay(alignment: .bottom) { caption.offset(y: round ? 90 : 96) }
        .padding(.bottom, 100)
    }
    private var caption: some View {
        VStack(spacing: 4) {
            Text(item.title).font(.system(size: 24, weight: .semibold)).lineLimit(1)
            if let s = item.subtitle, !s.isEmpty { Text(s).font(.system(size: 21)).foregroundStyle(.secondary).lineLimit(1) }
        }
        .frame(width: size)
        .multilineTextAlignment(.center)
    }
    private func play(_ t: Track) {
        let songs = all.compactMap(\.track)
        state.play(songs, at: songs.firstIndex(of: t) ?? 0)
    }
}

/// Titres en grille de 3 colonnes (rangée « songs »)
struct SongGrid: View {
    let items: [Item]
    @EnvironmentObject var state: AppState
    var body: some View {
        let songs = items.compactMap(\.track)
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHGrid(rows: Array(repeating: GridItem(.fixed(110), spacing: 14), count: 4), spacing: 30) {
                ForEach(Array(songs.enumerated()), id: \.offset) { i, t in
                    SongButton(track: t) { state.play(songs, at: i) }.frame(width: 560)
                }
            }
            .padding(.horizontal, 80).padding(.vertical, 20)
        }
        .scrollClipDisabled()
    }
}

struct SongButton: View {
    let track: Track
    var number: Int? = nil
    let action: () -> Void
    @EnvironmentObject var state: AppState
    @EnvironmentObject var player: Player
    var body: some View {
        Button(action: action) {
            HStack(spacing: 22) {
                if let number { Text("\(number)").font(.system(size: 24).monospacedDigit()).foregroundStyle(.secondary).frame(width: 44) }
                else { Cover(url: track.artwork, radius: 8).frame(width: 84, height: 84) }
                VStack(alignment: .leading, spacing: 4) {
                    Text(track.title).font(.system(size: 26, weight: .medium)).lineLimit(1)
                        .foregroundStyle(player.current?.id == track.id ? state.accent : .primary)
                    Text(track.artist).font(.system(size: 22)).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
                if let d = track.duration { Text(clock(d)).font(.system(size: 22).monospacedDigit()).foregroundStyle(.secondary) }
            }
            .padding(.horizontal, 18).padding(.vertical, 10)
        }
        .buttonStyle(.card)
        .contextMenu {
            Button("Lancer la radio", systemImage: "dot.radiowaves.left.and.right") { state.radio(track) }
            Button("Lire ensuite", systemImage: "text.insert") { Player.shared.playNext([track]) }
            Button("Ajouter à la file", systemImage: "text.append") { Player.shared.addToQueue([track]) }
        }
    }
}

/// Raccourci vers l'écran « En cours », en tête des pages quand quelque chose joue
struct NowPlayingBanner: View {
    @EnvironmentObject var player: Player
    @EnvironmentObject var state: AppState
    var body: some View {
        if let t = player.current {
            Button { player.showNowPlaying = true } label: {
                HStack(spacing: 24) {
                    Cover(url: t.artwork, radius: 8).frame(width: 80, height: 80)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(player.playing ? "En cours" : "En pause").font(.system(size: 20, weight: .semibold)).foregroundStyle(state.accent)
                        Text(t.title).font(.system(size: 26, weight: .semibold)).lineLimit(1)
                        Text(t.artist).font(.system(size: 22)).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer()
                    Image(systemName: player.playing ? "waveform" : "pause.fill").font(.system(size: 34)).foregroundStyle(state.accent)
                        .symbolEffect(.variableColor.iterative, isActive: player.playing)
                }
                .padding(18).frame(width: 760)
            }
            .buttonStyle(.card)
            .padding(.horizontal, 80)
        }
    }
}

func clock(_ s: Double) -> String {
    guard s.isFinite, s >= 0 else { return "0:00" }
    let t = Int(s)
    return t >= 3600 ? String(format: "%d:%02d:%02d", t / 3600, t / 60 % 60, t % 60) : String(format: "%d:%02d", t / 60, t % 60)
}
