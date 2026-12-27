import AVFAudio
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

    /// Long enough to be decoded in many pieces, and at another sample rate, so gaps or
    /// repeats between pieces would show up as jumps in the sine.
    func testDecodingInPiecesIsSeamless() async throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("sine_\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: url) }
        let frames = 48_000 * 10
        do {
            let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1)!
            let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames))!
            buffer.frameLength = AVAudioFrameCount(frames)
            for i in 0..<frames {
                buffer.floatChannelData![0][i] = Float(0.5 * sin(2 * Double.pi * 100 * Double(i) / 48_000))
            }
            let file = try AVAudioFile(forWriting: url, settings: format.settings)
            try file.write(from: buffer)
        }

        let track = try await TrackLoader.load(url: url, binsPerSecond: 200)

        XCTAssertEqual(track.durationSeconds, 10, accuracy: 0.01)
        XCTAssertEqual(track.bins.count, (track.buffer.frameCount + 220) / 221) // 200 bins a second
        for channel in 0..<2 {
            let samples = track.buffer.channelPointer(channel)
            var largestStep: Float = 0
            // The resampler rings a little at the very ends of the file.
            for i in 1_000..<(track.buffer.frameCount - 2_000) {
                largestStep = max(largestStep, abs(samples[i + 1] - samples[i]))
            }
            XCTAssertGreaterThan(largestStep, 0.005)
            XCTAssertLessThan(largestStep, 0.009)
        }
    }

    func testCancelledLoadStops() async throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("cancel_\(UUID().uuidString).wav")
        try DemoLoopGenerator.writeFourOnFloor(to: url, bpm: 120, bars: 1)
        defer { try? FileManager.default.removeItem(at: url) }
        let load = Task {
            while !Task.isCancelled { await Task.yield() }
            return try await TrackLoader.load(url: url, binsPerSecond: 200)
        }
        load.cancel()
        do {
            _ = try await load.value
            XCTFail("expected cancellation")
        } catch { XCTAssertTrue(error is CancellationError) }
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
