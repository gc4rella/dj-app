import AVFAudio
import XCTest
@testable import DJApp

@MainActor
final class LibraryViewModelTests: XCTestCase {
    private var root: URL!
    private var libraryDir: URL { root.appendingPathComponent("library", isDirectory: true) }

    override func setUp() async throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: libraryDir, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func makeFile(_ path: String, _ contents: String) throws -> URL {
        let url = root.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try Data(contents.utf8).write(to: url)
        return url
    }

    private func imported(_ library: LibraryViewModel) -> [TrackRef] {
        library.tracks.filter { !$0.isBundled }
    }

    private let track = OnlineTrack(
        id: "rel/a.mp3", title: "Hello / World 128", artist: "Someone",
        durationSeconds: 200, byteCount: 5,
        downloadURL: URL(string: "https://archive.org/download/rel/a.mp3")!,
        origin: TrackOrigin(service: "Internet Archive", sourceID: "rel/a.mp3",
                            pageURL: URL(string: "https://archive.org/details/rel")!,
                            license: ContentLicense(licenseURL: "https://creativecommons.org/licenses/by/4.0/")!))

    func testReadsManifestFromEarlierVersions() throws {
        _ = try makeFile("library/my_song_98.mp3", "x")
        try Data(#"["my_song_98.mp3","missing.mp3"]"#.utf8)
            .write(to: libraryDir.appendingPathComponent("manifest.json"))
        XCTAssertEqual(imported(LibraryViewModel(directory: libraryDir)).map(\.title), ["my_song_98"])
    }

    func testDifferentFilesWithTheSameNameAreBothKept() async throws {
        let library = LibraryViewModel(directory: libraryDir)
        await library.importFile(try makeFile("one/01 Intro.mp3", "first"))
        await library.importFile(try makeFile("two/01 Intro.mp3", "second"))
        await library.importFile(root.appendingPathComponent("one/01 Intro.mp3")) // same file again

        let refs = imported(library)
        XCTAssertNil(library.importError)
        XCTAssertEqual(try refs.map { try String(contentsOf: $0.url, encoding: .utf8) }, ["first", "second"])
        XCTAssertEqual(Set(refs.map(\.id)).count, 2)
    }

    func testFailedImportReportsAndLeavesLibraryAlone() async {
        let library = LibraryViewModel(directory: libraryDir)
        await library.importFile(root.appendingPathComponent("nope.mp3"))
        XCTAssertNotNil(library.importError)
        XCTAssertTrue(imported(library).isEmpty)
    }

    func testDownloadKeepsCreditAcrossRelaunch() throws {
        let ref = try LibraryViewModel(directory: libraryDir)
            .addDownload(track, from: try makeFile("tmp/download", "audio"))
        XCTAssertNil(bpm(fromTrackName: ref.url.deletingPathExtension().lastPathComponent))

        let reopened = LibraryViewModel(directory: libraryDir)
        let saved = try XCTUnwrap(reopened.track(fromSourceID: "rel/a.mp3"))
        XCTAssertEqual(saved.title, "Hello / World 128")
        XCTAssertEqual(saved.artist, "Someone")
        XCTAssertEqual(saved.origin, track.origin)
        XCTAssertEqual(saved.url.pathExtension, "mp3")
    }

    func testOnlineSaveDownloadsOnceThenReusesLibraryCopy() async throws {
        let library = LibraryViewModel(directory: libraryDir)
        let file = root.appendingPathComponent("stub.wav")
        try DemoLoopGenerator.writeFourOnFloor(to: file, bpm: 120, bars: 1)
        let catalog = StubCatalog(file: file)
        let online = OnlineLibraryViewModel(library: library, catalog: catalog)

        let first = await online.save(track)
        XCTAssertNotNil(first)
        XCTAssertTrue(online.isSaved(track))
        // The stub's file has been moved, so a second download would fail.
        let second = await online.save(track)
        XCTAssertEqual(second, first)
        XCTAssertNil(online.downloadError)
    }

    func testDownloadLongerThanTheCatalogueSaidIsRejected() async throws {
        // 16 minutes at a tiny sample rate: small on disk, too long for a deck.
        let file = root.appendingPathComponent("long.wav")
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 8_000, channels: 1))
        let frames = AVAudioFrameCount(16 * 60 * 8_000)
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames))
        buffer.frameLength = frames
        do { try AVAudioFile(forWriting: file, settings: format.settings).write(from: buffer) }

        let library = LibraryViewModel(directory: libraryDir)
        let online = OnlineLibraryViewModel(library: library, catalog: StubCatalog(file: file))
        let ref = await online.save(track)
        XCTAssertNil(ref)
        XCTAssertEqual(online.downloadError, OnlineCatalogError.tooLong.localizedDescription)
        XCTAssertTrue(imported(library).isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }

    func testDownloadThatIsNotAudioIsRejected() async throws {
        let library = LibraryViewModel(directory: libraryDir)
        let online = OnlineLibraryViewModel(
            library: library, catalog: StubCatalog(file: try makeFile("page.mp3", "<html></html>")))
        let ref = await online.save(track)
        XCTAssertNil(ref)
        XCTAssertNotNil(online.downloadError)
        XCTAssertTrue(imported(library).isEmpty)
    }

    func testShowMoreContinuesTheSubmittedSearch() async {
        let online = OnlineLibraryViewModel(library: LibraryViewModel(directory: libraryDir),
                                            catalog: StubCatalog(file: nil))
        online.query = "dub"
        await online.search()
        online.query = "edited but not submitted"
        await online.loadMore()
        XCTAssertEqual(online.releases.map(\.title), ["dub", "dub"])
    }

    func testSearchSkipsPagesEmptiedByLicenceFiltering() async throws {
        let online = OnlineLibraryViewModel(library: LibraryViewModel(directory: libraryDir),
                                            catalog: StubCatalog(file: nil, emptyPages: 2))
        await online.search()
        XCTAssertEqual(online.releases.map(\.id), ["page3"])
        await online.loadMore()
        XCTAssertEqual(online.releases.map(\.id), ["page3", "page4"])
    }

    func testFailedDownloadIsReported() async {
        let online = OnlineLibraryViewModel(library: LibraryViewModel(directory: libraryDir),
                                            catalog: StubCatalog(file: nil))
        let ref = await online.save(track)
        XCTAssertNil(ref)
        XCTAssertEqual(online.downloadError, OnlineCatalogError.busy.localizedDescription)
        XCTAssertNil(online.downloadingID)
    }
}

private struct StubCatalog: OnlineCatalog {
    let file: URL?
    var emptyPages = 0

    func search(_ query: String, commercialUseOnly: Bool, page: Int) async throws -> OnlineSearchPage {
        guard page > emptyPages else { return OnlineSearchPage(releases: [], hasMore: true) }
        let release = OnlineRelease(
            id: "page\(page)", title: query, artist: nil,
            license: ContentLicense(licenseURL: "https://creativecommons.org/licenses/by/4.0/")!,
            pageURL: URL(string: "https://archive.org/details/page\(page)")!)
        return OnlineSearchPage(releases: [release], hasMore: true)
    }
    func tracks(in release: OnlineRelease) async throws -> [OnlineTrack] { [] }
    func download(_ track: OnlineTrack) async throws -> URL {
        guard let file else { throw OnlineCatalogError.busy }
        return file
    }
}
