import XCTest
@testable import DJApp

final class TrackLoaderTests: XCTestCase {
    func testLoadsGeneratedWav() async throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("load_\(UUID().uuidString).wav")
        try DemoLoopGenerator.writeFourOnFloor(to: url, bpm: 120, bars: 1) // ~2s
        defer { try? FileManager.default.removeItem(at: url) }

        let loaded = try await TrackLoader.load(url: url, binsPerSecond: 200)

        XCTAssertEqual(loaded.buffer.sampleRate, EngineFormat.sampleRate, accuracy: 1)
        XCTAssertEqual(loaded.buffer.channelCount, EngineFormat.channelCount)
        XCTAssertGreaterThan(loaded.buffer.frameCount, 0)
        XCTAssertEqual(loaded.durationSeconds, loaded.buffer.durationSeconds, accuracy: 1e-6)
        // ~2 seconds at 200 bins/s -> ~400 bins.
        XCTAssertGreaterThan(loaded.bins.count, 300)
    }

    func testBPMFromTrackName() {
        XCTAssertEqual(bpm(fromTrackName: "house_124"), 124)
        XCTAssertEqual(bpm(fromTrackName: "deep_120"), 120)
        XCTAssertEqual(bpm(fromTrackName: "my_song_98"), 98)
        XCTAssertNil(bpm(fromTrackName: "house124"))      // no underscore separator
        XCTAssertNil(bpm(fromTrackName: "house_124_mix")) // digits not at end
        XCTAssertNil(bpm(fromTrackName: "take_2"))        // single digit: not a BPM
        XCTAssertNil(bpm(fromTrackName: "song_999"))      // outside sane range
        XCTAssertNil(bpm(fromTrackName: "plain"))
    }

    func testThrowsOnMissingFile() async {
        let url = URL(fileURLWithPath: "/nonexistent/\(UUID().uuidString).wav")
        do {
            _ = try await TrackLoader.load(url: url, binsPerSecond: 200)
            XCTFail("expected throw")
        } catch { /* expected */ }
    }
}
