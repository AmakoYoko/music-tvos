import Foundation

/// Titre au format de la file de la PWA (public/js/util.js track()) : la même file passe d'un appareil à l'autre.
struct Track: Codable, Hashable, Identifiable {
    struct Named: Codable, Hashable { let name: String; var id: String? }
    let id: String
    let title: String
    var artists: [Named]?
    var album: Named?
    var thumb: String?
    var duration: Double?
    var auto: Bool?

    var artist: String { (artists ?? []).map(\.name).joined(separator: ", ") }
    var artwork: URL? { thumb.flatMap { $0.isEmpty ? nil : API.url($0) } }
    /// Pochette grand format (écran En cours, économiseur)
    var bigArtwork: URL? { thumb.flatMap { $0.isEmpty ? nil : API.url($0.replacingOccurrences(of: "w544-h544", with: "w1200-h1200")) } }
}
extension Track {
    var json: [String: Any] { (try? JSONSerialization.jsonObject(with: JSONEncoder().encode(self))) as? [String: Any] ?? [:] }
    init?(json: Any) {
        guard let d = try? JSONSerialization.data(withJSONObject: json), let t = try? JSONDecoder().decode(Track.self, from: d) else { return nil }
        self = t
    }
}

struct TVConfig: Decodable {
    let version: Int
    let accent: String
    let tabs: [TVTab]
    let screensaver: Saver?
    let user: String?
    struct Saver: Decodable { let after: Double }
}
struct TVTab: Decodable, Identifiable, Hashable { let id: String; let title: String; let icon: String }

struct Item: Decodable, Identifiable, Hashable {
    let kind: String // song | album | playlist | artist | mpl
    let id: String
    let title: String
    let subtitle: String?
    let image: String?
    let track: Track?
    var imageURL: URL? { image.flatMap { $0.isEmpty ? nil : API.url($0) } }
}
struct Row: Decodable, Identifiable {
    let title: String?
    let style: String?
    let items: [Item]
    var id: String { (title ?? "") + (items.first?.id ?? "") }
}
struct Page: Decodable { let rows: [Row] }

struct Collection: Decodable {
    let title: String
    let subtitle: String?
    let image: String?
    let round: Bool?
    let tracks: [Track]
    let rows: [Row]
    let source: [String: String]?
}

struct Lyrics: Decodable {
    struct Line: Decodable, Hashable { let t: Double; let text: String }
    let lines: [Line]?
    let text: String?
    let source: String?
}

struct Artwork: Decodable, Hashable { let image: String; let title: String; let subtitle: String }
struct Artworks: Decodable { let items: [Artwork] }

struct PairStart: Decodable { let code: String; let token: String; let url: String; let expires: Int }
struct PairStatus: Decodable { let status: String; let cookie: String? }

enum Route: Hashable { case collection(kind: String, id: String) }
