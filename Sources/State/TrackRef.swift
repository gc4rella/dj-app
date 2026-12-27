import Foundation

/// A track the library can load. `url` resolves to a local, mixable file.
struct TrackRef: Identifiable, Equatable, Codable, Sendable {
    var id: String
    var title: String
    var url: URL
    var isBundled: Bool
    var artist: String? = nil
    /// Where a downloaded track came from; nil for bundled loops and the user's own files.
    var origin: TrackOrigin? = nil
}

/// Provenance and licence of a downloaded track, kept so the credit that Creative
/// Commons licences require is always available.
struct TrackOrigin: Codable, Equatable, Hashable, Sendable {
    var service: String
    /// Identifies the track within `service`.
    var sourceID: String
    var pageURL: URL
    var license: ContentLicense
}
