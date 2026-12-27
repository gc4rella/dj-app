import XCTest
@testable import DJApp

final class BeatgridTests: XCTestCase {
    // MARK: - Grid math

    func testBeatPhase() {
        let grid = Beatgrid(bpm: 120, firstBeatOffset: 0.5)   // 0.5 s per beat
        XCTAssertEqual(grid.beatPhase(at: 0.5), 0, accuracy: 1e-9)
        XCTAssertEqual(grid.beatPhase(at: 0.75), 0.5, accuracy: 1e-9)
        XCTAssertEqual(grid.beatPhase(at: 1.0), 0, accuracy: 1e-9)
        XCTAssertEqual(grid.beatPhase(at: 0.25), 0.5, accuracy: 1e-9)  // before beat 0 wraps
    }

    func testNearestBeat() {
        let grid = Beatgrid(bpm: 120, firstBeatOffset: 0.5)
        XCTAssertEqual(grid.nearestBeat(to: 1.1), 1.0, accuracy: 1e-9)
        XCTAssertEqual(grid.nearestBeat(to: 1.4), 1.5, accuracy: 1e-9)
        XCTAssertEqual(grid.nearestBeat(to: 0.5), 0.5, accuracy: 1e-9)
    }

    func testBeatsInRangeMarksDownbeats() {
        let grid = Beatgrid(bpm: 120, firstBeatOffset: 0)
        let beats = grid.beats(in: 0...2.4)                    // beats at 0, .5, 1, 1.5, 2
        XCTAssertEqual(beats.map(\.seconds), [0, 0.5, 1.0, 1.5, 2.0])
        XCTAssertEqual(beats.map(\.isDownbeat), [true, false, false, false, true])
    }

    func testBeatsInEmptyRange() {
        let grid = Beatgrid(bpm: 120, firstBeatOffset: 0)
        XCTAssertTrue(grid.beats(in: 0.1...0.2).isEmpty)
    }

    func testStartingBarMovesDownbeatsButNotBeats() {
        let grid = Beatgrid(bpm: 120, firstBeatOffset: 0.1)
        let moved = grid.startingBar(near: 7.05) // nearest beat is 7.1, two beats into its bar
        XCTAssertEqual(moved.firstBeatOffset, 1.1, accuracy: 1e-9)
        XCTAssertEqual(moved.beatPhase(at: 3.2), grid.beatPhase(at: 3.2), accuracy: 1e-9)
        XCTAssertTrue(moved.beats(in: 7.05...7.15)[0].isDownbeat)
    }

    // MARK: - Analyzer

    /// Click track with a known tempo and start offset, built directly in a buffer.
    private func clickBuffer(bpm: Double, offset: Double, seconds: Double) -> TrackBuffer {
        let sr = 44_100.0
        let frames = Int(seconds * sr)
        var mono = [Float](repeating: 0, count: frames)
        let spb = 60.0 / bpm
        var beat = offset
        while beat < seconds {
            let start = Int(beat * sr)
            let len = Int(0.1 * sr)
            for i in 0..<len where start + i < frames {
                let t = Double(i) / sr
                mono[start + i] += Float(sin(2 * .pi * 100 * t) * exp(-t * 40))
            }
            beat += spb
        }
        let buffer = TrackBuffer(channelCount: 1, frameCount: frames, sampleRate: sr)
        buffer.copyChannel(0, from: mono)
        return buffer
    }

    func testDetectsClickTrackBPMAndOffset() throws {
        for bpm in [98.0, 124.0, 145.0, 174.0] {
            let grid = try XCTUnwrap(
                BeatAnalyzer.analyze(buffer: clickBuffer(bpm: bpm, offset: 0.25, seconds: 30)),
                "no grid for \(bpm) BPM")
            XCTAssertEqual(grid.bpm, bpm, accuracy: 0.5, "BPM for \(bpm)")
            // Offset should land on *some* beat of the click (phase-equivalent).
            let phaseError = min(grid.beatPhase(at: 0.25), 1 - grid.beatPhase(at: 0.25))
            XCTAssertLessThan(phaseError * grid.secondsPerBeat, 0.025,
                              "first-beat offset >25 ms off for \(bpm)")
        }
    }

    func testDetectsGeneratedGrooveLoop() async throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("groove_\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: url) }
        try DemoLoopGenerator.writeGrooveLoop(to: url, bpm: 122, rootMidis: [45, 48, 43, 41], bars: 8)
        let loaded = try await TrackLoader.load(url: url, binsPerSecond: 200)
        let grid = try XCTUnwrap(BeatAnalyzer.analyze(buffer: loaded.buffer))
        XCTAssertEqual(grid.bpm, 122, accuracy: 0.5)
    }

    func testDetectsEveryBundledLoop() async throws {
        for (file, bpm) in [("midnight_house_124", 124.0), ("warehouse_techno_132", 132),
                            ("neon_garage_130", 130), ("acid_rush_128", 128)] {
            let url = try XCTUnwrap(Bundle.main.url(forResource: file, withExtension: "wav")
                ?? Bundle.main.url(forResource: file, withExtension: "wav", subdirectory: "DemoLoops"))
            let loaded = try await TrackLoader.load(url: url, binsPerSecond: 200)
            let grid = try XCTUnwrap(BeatAnalyzer.analyze(buffer: loaded.buffer), file)
            XCTAssertEqual(grid.bpm, bpm, accuracy: 0.2, file)
        }
    }

    func testGridHoldsOverALongTrack() throws {
        let grid = try XCTUnwrap(
            BeatAnalyzer.analyze(buffer: clickBuffer(bpm: 127.97, offset: 0.25, seconds: 300)))
        let lastBeat = 0.25 + 638 * 60 / 127.97
        XCTAssertEqual(grid.nearestBeat(to: lastBeat), lastBeat, accuracy: 0.02)
        XCTAssertGreaterThan(grid.confidence, 0.5)
    }

    func testSilentIntroDoesNotSkewTheTempo() throws {
        let grid = try XCTUnwrap(
            BeatAnalyzer.analyze(buffer: clickBuffer(bpm: 120, offset: 31, seconds: 90)))
        XCTAssertEqual(grid.bpm, 120, accuracy: 0.05)
        XCTAssertEqual(grid.nearestBeat(to: 80), 80, accuracy: 0.02)
    }

    func testReturnsNilOnNoise() {
        var generator = SystemRandomNumberGenerator()
        let noise = (0..<44_100 * 20).map { _ in Float.random(in: -0.3...0.3, using: &generator) }
        let buffer = TrackBuffer(channelCount: 1, frameCount: noise.count, sampleRate: 44_100)
        buffer.copyChannel(0, from: noise)
        XCTAssertNil(BeatAnalyzer.analyze(buffer: buffer))
    }

    func testReturnsNilOnSilence() {
        let buffer = TrackBuffer(channelCount: 1, frameCount: 44_100 * 10, sampleRate: 44_100)
        XCTAssertNil(BeatAnalyzer.analyze(buffer: buffer))
    }

    func testReturnsNilOnTooShortAudio() {
        let buffer = TrackBuffer(channelCount: 1, frameCount: 44_100, sampleRate: 44_100)
        XCTAssertNil(BeatAnalyzer.analyze(buffer: buffer))
    }
}
