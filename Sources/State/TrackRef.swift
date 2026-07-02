import Foundation

/// A track the library can load. `url` resolves to a local, mixable file.
struct TrackRef: Identifiable, Equatable, Codable, Sendable {
    var id: String
    var title: String
    var url: URL
    var isBundled: Bool
}
