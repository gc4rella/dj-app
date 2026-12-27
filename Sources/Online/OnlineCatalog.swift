import Foundation

/// An album or EP found in an online catalogue.
struct OnlineRelease: Identifiable, Equatable, Hashable, Sendable {
    let id: String
    let title: String
    let artist: String?
    let license: ContentLicense
    let pageURL: URL
}

/// One downloadable track of an `OnlineRelease`.
struct OnlineTrack: Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    let artist: String?
    let durationSeconds: Double?
    let byteCount: Int64?
    let downloadURL: URL
    let origin: TrackOrigin

    /// Decks hold whole tracks as decoded PCM (about 21 MB a minute), so hour-long
    /// mixes would exhaust a phone's memory.
    static let maxDurationSeconds: Double = 15 * 60
    /// Stand-in limit for files whose length the catalogue doesn't know.
    static let maxBytesWhenLengthUnknown: Int64 = 40_000_000

    var fitsOnDeck: Bool {
        if let durationSeconds { return durationSeconds <= Self.maxDurationSeconds }
        if let byteCount { return byteCount <= Self.maxBytesWhenLengthUnknown }
        return false
    }
}

struct OnlineSearchPage: Equatable, Sendable {
    var releases: [OnlineRelease]
    var hasMore: Bool
}

/// A source whose terms allow its audio to be downloaded and mixed.
/// Services that only offer a sealed player (YouTube) don't belong here.
protocol OnlineCatalog: Sendable {
    func search(_ query: String, commercialUseOnly: Bool, page: Int) async throws -> OnlineSearchPage
    func tracks(in release: OnlineRelease) async throws -> [OnlineTrack]
    /// Downloads to a temporary file, which the caller must move or delete.
    func download(_ track: OnlineTrack) async throws -> URL
}

enum OnlineCatalogError: Error, LocalizedError, Equatable {
    case busy, unavailable, badResponse(Int)

    var errorDescription: String? {
        switch self {
        case .busy: "The catalogue is busy. Wait a moment and try again."
        case .unavailable: "This release isn't available any more."
        case let .badResponse(status): "The catalogue returned an error (\(status))."
        }
    }
}
