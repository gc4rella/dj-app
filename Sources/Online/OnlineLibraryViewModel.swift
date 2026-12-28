import SwiftUI

@MainActor
final class OnlineLibraryViewModel: ObservableObject {
    enum Phase: Equatable { case idle, loading, loaded, failed(String) }

    @Published var query = ""
    @Published var commercialUseOnly = false
    @Published private(set) var releases: [OnlineRelease] = []
    @Published private(set) var searchPhase: Phase = .idle
    @Published private(set) var hasMore = false

    @Published private(set) var tracks: [OnlineTrack] = []
    @Published private(set) var tracksPhase: Phase = .idle
    @Published private(set) var downloadingID: String?
    @Published private(set) var downloadError: String?

    private let catalog: any OnlineCatalog
    private let library: LibraryViewModel
    private var page = 1
    /// What the listed releases were searched with. "Show more" continues this search even
    /// if the field has been edited since.
    private var submitted = (query: "", commercialUseOnly: false)
    /// Bumped per search; results of a superseded search are dropped.
    private var searchGeneration = 0
    private var openReleaseID: String?

    init(library: LibraryViewModel, catalog: any OnlineCatalog = InternetArchiveCatalog()) {
        self.library = library
        self.catalog = catalog
    }

    func search() async {
        submitted = (query, commercialUseOnly)
        releases = []
        hasMore = false
        await loadPage(1)
    }

    func loadMore() async {
        guard hasMore, searchPhase != .loading else { return }
        await loadPage(page + 1)
    }

    private func loadPage(_ number: Int) async {
        searchGeneration += 1
        let generation = searchGeneration
        let (query, commercialUseOnly) = submitted
        searchPhase = .loading
        do {
            var number = number
            var result = try await catalog.search(query, commercialUseOnly: commercialUseOnly, page: number)
            // Licence filtering can empty a page, so look a little further before giving up.
            for _ in 0..<2 where result.releases.isEmpty && result.hasMore {
                guard generation == searchGeneration else { return }
                number += 1
                result = try await catalog.search(query, commercialUseOnly: commercialUseOnly, page: number)
            }
            guard generation == searchGeneration else { return }
            let known = Set(releases.map(\.id))
            releases += result.releases.filter { !known.contains($0.id) }
            hasMore = result.hasMore
            page = number
            searchPhase = .loaded
        } catch {
            guard generation == searchGeneration else { return }
            searchPhase = Self.isCancellation(error) ? .idle : .failed(error.localizedDescription)
        }
    }

    func open(_ release: OnlineRelease) async {
        openReleaseID = release.id
        tracks = []
        downloadError = nil
        tracksPhase = .loading
        do {
            let found = try await catalog.tracks(in: release)
            guard openReleaseID == release.id else { return }
            tracks = found
            tracksPhase = .loaded
        } catch {
            guard openReleaseID == release.id else { return }
            tracksPhase = Self.isCancellation(error) ? .idle : .failed(error.localizedDescription)
        }
    }

    func isSaved(_ track: OnlineTrack) -> Bool {
        library.track(fromSourceID: track.origin.sourceID) != nil
    }

    /// The library copy of `track`, downloading it first if needed. Returns nil when
    /// the download fails, is cancelled, or another one is already running.
    func save(_ track: OnlineTrack) async -> TrackRef? {
        if let saved = library.track(fromSourceID: track.origin.sourceID) { return saved }
        guard downloadingID == nil, track.fitsOnDeck else { return nil }
        downloadingID = track.id
        downloadError = nil
        defer { downloadingID = nil }
        do {
            let file = try await catalog.download(track)
            do {
                try await Task.detached { try OnlineTrack.checkFitsOnDeck(file) }.value
                try Task.checkCancellation()
            } catch {
                try? FileManager.default.removeItem(at: file)
                throw error
            }
            return try library.addDownload(track, from: file)
        } catch {
            if !Self.isCancellation(error) { downloadError = error.localizedDescription }
            return nil
        }
    }

    private static func isCancellation(_ error: Error) -> Bool {
        error is CancellationError || (error as? URLError)?.code == .cancelled
    }
}
