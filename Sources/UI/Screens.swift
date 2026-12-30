import CoreImage.CIFilterBuiltins
import SwiftUI

/// Page du serveur (/api/tv/page/<nom>) : rangées dans l'ordre de data/tv-layout.json.
struct PageView: View {
    let name: String
    @State private var rows: [Row] = []
    @State private var error: String?
    @State private var loaded = false

    var body: some View {
        ScrollView(.vertical) {
            LazyVStack(alignment: .leading, spacing: 50) {
                NowPlayingBanner()
                ForEach(rows) { RowView(row: $0) }
                if loaded && rows.isEmpty { Text(error ?? "Rien ici pour l'instant").foregroundStyle(.secondary).padding(80) }
            }
            .padding(.vertical, 40)
        }
        .overlay { if !loaded { ProgressView().scaleEffect(1.5) } }
        .task { if !loaded { await load() } }
        .refreshable { await load() }
    }
    private func load() async {
        do { rows = try await API.get("/api/tv/page/\(name)", as: Page.self).rows; error = nil }
        catch { self.error = error.localizedDescription }
        loaded = true
    }
}

/// Recherche (clavier ou dictée Siri) : titres, artistes, albums, playlists
struct SearchView: View {
    @State private var q = ""
    @State private var rows: [Row] = []
    @State private var busy = false

    var body: some View {
        ScrollView(.vertical) {
            LazyVStack(alignment: .leading, spacing: 50) {
                ForEach(rows) { RowView(row: $0) }
            }
            .padding(.vertical, 40)
        }
        .overlay { if busy && rows.isEmpty { ProgressView() } }
        .searchable(text: $q, prompt: "Titres, artistes, albums")
        .task(id: q) {
            let s = q.trimmingCharacters(in: .whitespaces)
            guard s.count >= 2 else { rows = []; return }
            try? await Task.sleep(nanoseconds: 450_000_000)
            guard !Task.isCancelled else { return }
            busy = true
            let r = try? await API.get("/api/tv/search?q=\(API.q(s))", as: Page.self)
            if !Task.isCancelled { rows = r?.rows ?? [] }
            busy = false
        }
    }
}

/// Album, playlist (YouTube Music ou Music) ou artiste
struct CollectionView: View {
    let kind: String
    let id: String
    @State private var c: Collection?
    @State private var error: String?
    @EnvironmentObject var state: AppState

    var body: some View {
        ScrollView(.vertical) {
            if let c {
                VStack(alignment: .leading, spacing: 50) {
                    HStack(alignment: .bottom, spacing: 60) {
                        Cover(url: c.image.flatMap { $0.isEmpty ? nil : API.url($0) }, radius: 20, round: c.round == true)
                            .frame(width: 420, height: 420).shadow(color: .black.opacity(0.5), radius: 30, y: 20)
                        VStack(alignment: .leading, spacing: 18) {
                            Text(c.title).font(.system(size: 60, weight: .heavy)).lineLimit(2)
                            if let s = c.subtitle, !s.isEmpty { Text(s).font(.system(size: 28)).foregroundStyle(.secondary) }
                            HStack(spacing: 30) {
                                Button { state.play(c.tracks, source: c.source) } label: { Label("Lecture", systemImage: "play.fill").padding(.horizontal, 20) }
                                Button { state.play(c.tracks, source: c.source, shuffled: true) } label: { Label("Aléatoire", systemImage: "shuffle").padding(.horizontal, 20) }
                                if kind == "artist", let t = c.tracks.first {
                                    Button { state.radio(t) } label: { Label("Radio", systemImage: "dot.radiowaves.left.and.right").padding(.horizontal, 20) }
                                }
                            }
                            .disabled(c.tracks.isEmpty)
                            .padding(.top, 10)
                        }
                    }
                    .padding(.horizontal, 80)

                    LazyVStack(spacing: 12) {
                        ForEach(Array(c.tracks.enumerated()), id: \.offset) { i, t in
                            SongButton(track: t, number: kind == "album" ? i + 1 : nil) { state.play(c.tracks, at: i, source: c.source) }
                        }
                    }
                    .padding(.horizontal, 80)

                    ForEach(c.rows) { RowView(row: $0) }
                }
                .padding(.vertical, 50)
            } else if let error {
                ErrorView(message: error) { Task { await load() } }
            }
        }
        .background { backdrop.ignoresSafeArea() }
        .overlay { if c == nil && error == nil { ProgressView().scaleEffect(1.5) } }
        .task { if c == nil { await load() } }
    }
    private var backdrop: some View {
        Cover(url: c?.image.flatMap { $0.isEmpty ? nil : API.url($0) }, radius: 0)
            .blur(radius: 90).opacity(0.45).overlay(Color.black.opacity(0.35))
    }
    private func load() async {
        do { c = try await API.get("/api/tv/collection?kind=\(kind)&id=\(API.q(id))", as: Collection.self); error = nil }
        catch { self.error = error.localizedDescription }
    }
}

/// Connexion : QR code à scanner avec l'iPhone (Lamas ID), comme Video
struct PairView: View {
    @EnvironmentObject var state: AppState
    @State private var pair: PairStart?
    @State private var error: String?

    var body: some View {
        ZStack {
            RadialGradient(colors: [Color(hex: "#3d0b16"), .black], center: .init(x: 0.7, y: 0.3), startRadius: 50, endRadius: 1100).ignoresSafeArea()
            HStack(spacing: 110) {
                VStack(alignment: .leading, spacing: 28) {
                    RoundedRectangle(cornerRadius: 32)
                        .fill(LinearGradient(colors: [Color(hex: "#fa2d48"), Color(hex: "#b5122b")], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 140, height: 140)
                        .overlay(Image(systemName: "music.note").font(.system(size: 70, weight: .semibold)))
                        .shadow(color: Color(hex: "#fa2d48").opacity(0.35), radius: 30, y: 20)
                    Text("Bienvenue dans Music").font(.system(size: 64, weight: .heavy))
                    Text("Connecte-toi avec ton iPhone : pas besoin de taper un mot de passe à la télécommande.")
                        .font(.system(size: 30)).foregroundStyle(.white.opacity(0.75)).frame(maxWidth: 900, alignment: .leading)
                    VStack(alignment: .leading, spacing: 14) {
                        Label("Scanne le code avec l'appareil photo", systemImage: "1.circle.fill")
                        Label("Valide avec Lamas ID", systemImage: "2.circle.fill")
                        Label("Music s'ouvre ici, avec ton compte", systemImage: "3.circle.fill")
                    }
                    .font(.system(size: 28)).foregroundStyle(.white.opacity(0.85))
                    if let p = pair { Text(p.code).font(.system(size: 54, weight: .heavy)).kerning(10).monospacedDigit().padding(.top, 10) }
                    if let error { Text(error).foregroundStyle(.red).font(.system(size: 24)) }
                }
                Group {
                    if let p = pair, let img = qr(p.url) { Image(uiImage: img).interpolation(.none).resizable().scaledToFit().padding(30) }
                    else { ProgressView() }
                }
                .frame(width: 440, height: 440)
                .background(.white, in: RoundedRectangle(cornerRadius: 34))
                .shadow(color: .black.opacity(0.6), radius: 50, y: 30)
            }
        }
        .task { await run() }
    }

    private func run() async {
        while !Task.isCancelled && !state.paired {
            do {
                let d = try await API.post("/api/tv/pair", ["name": "Apple TV"])
                let p = try JSONDecoder().decode(PairStart.self, from: d)
                pair = p
                error = nil
                let until = Date().addingTimeInterval(TimeInterval(p.expires - 10))
                while Date() < until && !Task.isCancelled {
                    try await Task.sleep(nanoseconds: 2_000_000_000)
                    if let s = try? await API.get("/api/tv/pair/\(p.token)", as: PairStatus.self), s.status == "ok", let c = s.cookie {
                        API.store(cookie: c)
                        state.didPair()
                        return
                    }
                }
            } catch {
                self.error = "Serveur injoignable, nouvel essai…"
                try? await Task.sleep(nanoseconds: 5_000_000_000)
            }
        }
    }

    private func qr(_ s: String) -> UIImage? {
        let f = CIFilter.qrCodeGenerator()
        f.message = Data(s.utf8)
        f.correctionLevel = "M"
        guard let out = f.outputImage?.transformed(by: CGAffineTransform(scaleX: 12, y: 12)),
              let cg = CIContext().createCGImage(out, from: out.extent) else { return nil }
        return UIImage(cgImage: cg)
    }
}
