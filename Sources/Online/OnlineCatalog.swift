import AVFAudio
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
    /// First filter for files whose length the catalogue doesn't know. A low-bitrate file
    /// can still be too long, so the real length is checked after the download.
    static let maxBytesWhenLengthUnknown: Int64 = 40_000_000

    var fitsOnDeck: Bool {
        if let durationSeconds { return durationSeconds <= Self.maxDurationSeconds }
        if let byteCount { return byteCount <= Self.maxBytesWhenLengthUnknown }
        return false
    }

    /// Throws unless the downloaded `file` is audio short enough for a deck. Opens the
    /// file without decoding it into memory.
    static func checkFitsOnDeck(_ file: URL) throws {
        guard let audio = try? AVAudioFile(forReading: file), audio.length > 0 else {
            throw TrackLoadError.decodeFailed
        }
        if Double(audio.length) / audio.processingFormat.sampleRate > maxDurationSeconds {
            throw OnlineCatalogError.tooLong
        }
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
    /// Downloads to a temporary file with the track's extension, which the caller must
    /// move or delete.
    func download(_ track: OnlineTrack) async throws -> URL
}

enum OnlineCatalogError: Error, LocalizedError, Equatable {
    case busy, unavailable, tooLong, badResponse(Int)

    var errorDescription: String? {
        switch self {
        case .busy: "The catalogue is busy. Wait a moment and try again."
        case .unavailable: "This release isn't available any more."
        case .tooLong: "This track is too long for a deck. The limit is 15 minutes."
        case let .badResponse(status): "The catalogue returned an error (\(status))."
        }
    }
}
