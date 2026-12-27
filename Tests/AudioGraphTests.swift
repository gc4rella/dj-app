import AVFAudio
import XCTest
@testable import DJApp

final class AudioGraphTests: XCTestCase {
    private let format = AVAudioFormat(standardFormatWithSampleRate: EngineFormat.sampleRate, channels: 2)!

    private func offlineGraph() throws -> AudioGraph {
        let graph = AudioGraph()
        try graph.engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 1024)
        for deck in [graph.deckA, graph.deckB] {
            let frames = 4 * 44_100
            let buffer = TrackBuffer(channelCount: 2, frameCount: frames, sampleRate: EngineFormat.sampleRate)
            let loud = (0..<frames).map { Float(sin(2 * .pi * 110 * Double($0) / 44_100)) }
            buffer.copyChannel(0, from: loud)
            buffer.copyChannel(1, from: loud)
            deck.load(buffer)
        }
        try graph.start()
        return graph
    }

    /// Peak of the output over `seconds`, ignoring the first 100 ms while the limiter settles.
    private func renderPeak(_ graph: AudioGraph, seconds: Double) throws -> Float {
        let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1024)!
        var peak: Float = 0
        for block in 0..<Int(seconds * 44_100 / 1024) {
            XCTAssertEqual(try graph.engine.renderOffline(1024, to: output), .success)
            guard block >= 5 else { continue }
            for i in 0..<Int(output.frameLength) { peak = max(peak, abs(output.floatChannelData![0][i])) }
        }
        return peak
    }

    func testLimiterStopsTwoLoudDecksFromClipping() throws {
        let graph = try offlineGraph()
        defer { graph.engine.stop() }
        graph.deckA.play()
        graph.deckB.play()
        let peak = try renderPeak(graph, seconds: 1) // the decks sum to 2.0 without a limiter
        XCTAssertLessThanOrEqual(peak, 1.01)
        XCTAssertGreaterThan(peak, 0.5)
    }

    func testEngineRestartsWhereTheDeckLeftOff() throws {
        let graph = try offlineGraph()
        defer { graph.engine.stop() }
        graph.deckA.play()
        _ = try renderPeak(graph, seconds: 0.5)
        graph.engine.pause() // what the system does on an output change
        XCTAssertFalse(graph.engine.isRunning)
        let position = graph.deckA.positionSeconds
        try graph.start()
        XCTAssertGreaterThan(try renderPeak(graph, seconds: 0.5), 0.1)
        XCTAssertGreaterThan(graph.deckA.positionSeconds, position)
    }

    func testAppDeclaresBackgroundAudio() {
        XCTAssertEqual(Bundle.main.object(forInfoDictionaryKey: "UIBackgroundModes") as? [String], ["audio"])
    }
}
