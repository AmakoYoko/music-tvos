import SwiftUI

@main
struct MusicTVApp: App {
    @StateObject private var state = AppState.shared
    @StateObject private var player = Player.shared
    @Environment(\.scenePhase) private var phase

    init() { API.restore() }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(state)
                .environmentObject(player)
                .preferredColorScheme(.dark)
                .tint(state.accent)
                .task {
                    state.startIdleWatch()
                    try? await Task.sleep(nanoseconds: 500_000_000)
                    ActivityRecognizer.install()
                    guard state.paired else { return }
                    await state.loadConfig()
                    Live.shared.connect()
                }
                .onChange(of: phase) { _, p in
                    if p == .active, state.paired { Live.shared.connect(); state.wake() }
                }
        }
    }
}

/// Appairage si besoin, sinon les onglets envoyés par le serveur ; « En cours » et l'économiseur s'ouvrent par-dessus.
struct RootView: View {
    @EnvironmentObject var state: AppState
    @EnvironmentObject var player: Player

    var body: some View {
        Group {
            if !state.paired {
                PairView()
            } else if let cfg = state.config {
                TabView(selection: $state.tab) {
                    ForEach(cfg.tabs) { tab in
                        TabContent(tab: tab)
                            .tabItem { Label(tab.title, systemImage: tab.icon) }
                            .tag(tab.id)
                    }
                }
            } else if let err = state.configError {
                ErrorView(message: err) { Task { await state.loadConfig() } }
            } else {
                ProgressView().scaleEffect(1.5)
            }
        }
        .fullScreenCover(isPresented: $player.showNowPlaying) { NowPlayingView() }
        .fullScreenCover(isPresented: Binding(get: { state.saver && !player.showNowPlaying }, set: { if !$0 { state.wake() } })) { ScreensaverView() }
    }
}

struct TabContent: View {
    let tab: TVTab
    var body: some View {
        NavigationStack {
            Group {
                if tab.id == "search" { SearchView() } else { PageView(name: tab.id) }
            }
            .navigationDestination(for: Route.self) { r in
                switch r {
                case .collection(let kind, let id): CollectionView(kind: kind, id: id)
                }
            }
        }
    }
}

struct ErrorView: View {
    let message: String
    var retry: () -> Void
    var body: some View {
        VStack(spacing: 30) {
            Image(systemName: "wifi.exclamationmark").font(.system(size: 80)).foregroundStyle(.secondary)
            Text(message).font(.title3).multilineTextAlignment(.center).foregroundStyle(.secondary)
            Button("Réessayer", action: retry)
        }
        .padding(80)
    }
}
