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

    func testThrowsOnMissingFile() async {
        let url = URL(fileURLWithPath: "/nonexistent/\(UUID().uuidString).wav")
        do {
            _ = try await TrackLoader.load(url: url, binsPerSecond: 200)
            XCTFail("expected throw")
        } catch { /* expected */ }
    }
}
