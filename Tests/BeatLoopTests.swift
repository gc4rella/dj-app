import AVFAudio
import XCTest
@testable import DJApp

final class BeatLoopTests: XCTestCase {
    private let grid = Beatgrid(bpm: 120, firstBeatOffset: 0.1) // a beat every 0.5 s

    func testRegionSurvivesPackingAndRejectsEmptySpans() {
        let region = LoopRegion(start: 44_100, end: 3_000_000)!
        XCTAssertEqual(LoopRegion(bits: region.bits), region)
        XCTAssertNil(LoopRegion(bits: 0))
        XCTAssertNil(LoopRegion(start: 10, end: 10))
    }

    func testWrapKeepsPhaseAndLeavesEarlierPositionsAlone() {
        let region = LoopRegion(start: 100, end: 200)!
        XCTAssertEqual(region.wrap(50), 50)
        XCTAssertEqual(region.wrap(199.5), 199.5)
        XCTAssertEqual(region.wrap(200.25), 100.25)
        XCTAssertEqual(region.wrap(430), 130)
    }

    func testLoopSnapsToNearestBeat() {
        let late = grid.loop(beats: 4, near: 1.2)
        XCTAssertEqual(late.lowerBound, 1.1, accuracy: 1e-9)
        XCTAssertEqual(late.upperBound, 3.1, accuracy: 1e-9)
        XCTAssertEqual(grid.loop(beats: 4, near: 1.05).lowerBound, 1.1, accuracy: 1e-9)
        XCTAssertEqual(grid.loop(beats: 0.5, near: 1.3).lowerBound, 1.35, accuracy: 1e-9)
    }

    func testLoopNeverStartsBeforeTheTrack() {
        let offBeat = Beatgrid(bpm: 120, firstBeatOffset: 0.45)
        XCTAssertEqual(offBeat.loop(beats: 1, near: 0).lowerBound, 0.45, accuracy: 1e-9)
    }

    /// Renders the real audio graph offline and checks the playhead stays in the loop.
    func testRenderedPlaybackStaysInsideTheLoop() throws {
        let deck = Deck()
        let engine = AVAudioEngine()
        let format = AVAudioFormat(standardFormatWithSampleRate: EngineFormat.sampleRate, channels: 2)!
        try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 1024)
        engine.attach(deck.sourceNode)
        engine.connect(deck.sourceNode, to: engine.mainMixerNode, format: format)
        try engine.start()
        defer { engine.stop() }

        deck.load(TrackBuffer(channelCount: 2, frameCount: 4 * 44_100, sampleRate: EngineFormat.sampleRate))
        deck.seek(toSeconds: 0.9)
        deck.setLoop(seconds: 1.0..<1.5)
        deck.play()
        let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1024)!
        func render(seconds: Double) throws {
            for _ in 0..<Int(seconds * EngineFormat.sampleRate / 1024) {
                XCTAssertEqual(try engine.renderOffline(1024, to: output), .success)
            }
        }

        try render(seconds: 0.2)
        for _ in 0..<20 {
            try render(seconds: 0.13)
            XCTAssertGreaterThanOrEqual(deck.positionSeconds, 1.0)
            XCTAssertLessThan(deck.positionSeconds, 1.5 + 0.001)
        }
        deck.setLoop(seconds: nil)
        try render(seconds: 1)
        XCTAssertGreaterThan(deck.positionSeconds, 1.5)
    }
}

@MainActor
final class DeckBeatLoopTests: XCTestCase {
    private func loadedDeck() async throws -> DeckViewModel {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("loop_\(UUID().uuidString)_120.wav")
        try DemoLoopGenerator.writeFourOnFloor(to: url, bpm: 120, bars: 8) // 16 s
        defer { try? FileManager.default.removeItem(at: url) }
        let vm = DeckViewModel(id: "T", deck: Deck())
        vm.load(url: url)
        let deadline = Date().addingTimeInterval(15)
        while !vm.beatgridDetected {
            guard Date() < deadline else { XCTFail("analysis timed out"); break }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        return vm
    }

    func testResizingARunningLoopKeepsItsStart() async throws {
        let vm = try await loadedDeck()
        vm.seek(toSeconds: 4)
        vm.toggleBeatLoop()
        let first = try XCTUnwrap(vm.beatLoop)
        vm.resizeLoop(by: -1)
        let halved = try XCTUnwrap(vm.beatLoop)
        XCTAssertEqual(vm.loopBeats, 2)
        XCTAssertEqual(halved.lowerBound, first.lowerBound, accuracy: 1e-9)
        XCTAssertEqual(halved.upperBound - halved.lowerBound,
                       (first.upperBound - first.lowerBound) / 2, accuracy: 1e-9)
        vm.toggleBeatLoop()
        XCTAssertNil(vm.beatLoop)
    }

    func testSeekingPastTheLoopReleasesItButSeekingBackDoesNot() async throws {
        let vm = try await loadedDeck()
        vm.seek(toSeconds: 4)
        vm.toggleBeatLoop()
        vm.seek(toSeconds: 1)
        XCTAssertNotNil(vm.beatLoop)
        vm.seek(toSeconds: 12)
        XCTAssertNil(vm.beatLoop)
    }

    func testLoopThatWouldOverrunTheTrackIsRefused() async throws {
        let vm = try await loadedDeck()
        vm.seek(toSeconds: vm.durationSeconds - 0.2)
        vm.toggleBeatLoop()
        XCTAssertNil(vm.beatLoop)
    }
}
