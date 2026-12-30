import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// État global : appairage, configuration envoyée par le serveur, onglet, économiseur de pochettes.
@MainActor
final class AppState: ObservableObject {
    static let shared = AppState()

    @Published var paired = API.isPaired
    @Published var config: TVConfig?
    @Published var configError: String?
    @Published var tab = "home"
    @Published var saver = false
    private var lastActivity = Date()
    private var idleTimer: Timer?

    var accent: Color { Color(hex: config?.accent ?? "#fa2d48") }

    func loadConfig() async {
        do { config = try await API.get("/api/tv/config"); configError = nil }
        catch { configError = error.localizedDescription }
    }
    func didPair() {
        paired = true
        Task { await loadConfig() }
        Live.shared.connect()
    }
    func unpair() {
        guard paired else { return }
        API.logout()
        paired = false
        Player.shared.pause()
        Live.shared.disconnect()
    }

    // MARK: lecture lancée ici (la télécommande Siri) : l'Apple TV devient l'appareil actif
    func play(_ tracks: [Track], at i: Int = 0, source: [String: String]? = nil, shuffled: Bool = false) {
        Live.shared.claim()
        Player.shared.playList(tracks, at: i, source: source, shuffled: shuffled)
        Player.shared.showNowPlaying = true
    }
    func radio(_ t: Track) {
        Live.shared.claim()
        Player.shared.playRadio(t)
        Player.shared.showNowPlaying = true
    }

    // MARK: économiseur (celui de tvOS est désactivé tant que l'appli est ouverte : on affiche le nôtre)
    func startIdleWatch() {
        UIApplication.shared.isIdleTimerDisabled = true
        idleTimer?.invalidate()
        idleTimer = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { _ in
            Task { @MainActor in
                let s = AppState.shared
                let after = s.config?.screensaver?.after ?? 180
                if after > 0, s.paired, !s.saver, Date().timeIntervalSince(s.lastActivity) > after { s.saver = true }
            }
        }
    }
    func wake() {
        lastActivity = Date()
        if saver { saver = false }
    }
}

extension Color {
    init(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#") { s.removeFirst() }
        var v: UInt64 = 0
        Scanner(string: s).scanHexInt64(&v)
        self.init(red: Double((v >> 16) & 0xff) / 255, green: Double((v >> 8) & 0xff) / 255, blue: Double(v & 0xff) / 255)
    }
}

/// Toute pression ou tout glissement sur la télécommande compte comme activité (sans rien intercepter).
final class ActivityRecognizer: UIGestureRecognizer, UIGestureRecognizerDelegate {
    static func install() {
        guard let w = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first,
              !(w.gestureRecognizers ?? []).contains(where: { $0 is ActivityRecognizer }) else { return }
        let r = ActivityRecognizer(target: nil, action: nil)
        r.cancelsTouchesInView = false
        r.delaysTouchesBegan = false
        r.delegate = r
        r.allowedPressTypes = [UIPress.PressType.select, .menu, .playPause, .upArrow, .downArrow, .leftArrow, .rightArrow].map { NSNumber(value: $0.rawValue) }
        w.addGestureRecognizer(r)
    }
    private func ping() { Task { @MainActor in AppState.shared.wake() } }
    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent) { ping(); state = .failed }
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) { ping(); state = .failed }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) { ping(); state = .failed }
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith o: UIGestureRecognizer) -> Bool { true }
}
