import AVFAudio
import XCTest
@testable import DJApp

/// Renders a deck offline and inspects the samples it produces.
final class DeckRenderTests: XCTestCase {
    private let format = AVAudioFormat(standardFormatWithSampleRate: EngineFormat.sampleRate, channels: 2)!
    private let block = 512
    private var engine: AVAudioEngine!
    private var deck: Deck!

    override func setUpWithError() throws {
        deck = Deck()
        engine = AVAudioEngine()
        try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 512)
        engine.attach(deck.sourceNode)
        engine.connect(deck.sourceNode, to: engine.mainMixerNode, format: format)
        try engine.start()
        deck.load(sine())
    }

    override func tearDown() { engine.stop() }

    /// 100 Hz at 0.5: neighbouring samples never differ by more than about 0.007.
    private func sine() -> TrackBuffer {
        let frames = 4 * 44_100
        let buffer = TrackBuffer(channelCount: 2, frameCount: frames, sampleRate: EngineFormat.sampleRate)
        let samples = (0..<frames).map { Float(0.5 * sin(2 * .pi * 100 * Double($0) / 44_100)) }
        buffer.copyChannel(0, from: samples)
        buffer.copyChannel(1, from: samples)
        return buffer
    }

    private func render(blocks: Int, size: Int = 512, before: (Int) -> Void = { _ in }) throws -> [Float] {
        let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(size))!
        var samples: [Float] = []
        for i in 0..<blocks {
            before(i)
            XCTAssertEqual(try engine.renderOffline(AVAudioFrameCount(size), to: output), .success)
            samples += UnsafeBufferPointer(start: output.floatChannelData![0], count: Int(output.frameLength))
        }
        return samples
    }

    private func largestStep(_ samples: [Float]) -> Float {
        zip(samples, samples.dropFirst()).map { abs($1 - $0) }.max() ?? 0
    }

    func testPlayPauseSeekAndLoadDoNotClick() throws {
        // Quarter-cycle positions, where the sine is at its peak: the worst place to cut.
        deck.seek(toSeconds: 1.0025)
        let samples = try render(blocks: 60) { i in
            switch i {
            case 5: self.deck.play()
            case 15: self.deck.seek(toSeconds: 2.0075)
            case 25: self.deck.pause()
            case 35: self.deck.play()
            case 45: self.deck.load(self.sine())
            default: break
            }
        }
        XCTAssertGreaterThan(samples.map(abs).max()!, 0.4)
        XCTAssertLessThan(largestStep(samples), 0.03)
        XCTAssertEqual(samples.last, 0)
    }

    func testReplacedTrackIsFreedOnceItsFadeOutHasPlayed() throws {
        deck.play()
        _ = try render(blocks: 2)
        deck.load(sine())
        deck.reclaimMemory()
        XCTAssertEqual(deck.tracksInMemory, 2) // the audio thread may still be reading it
        _ = try render(blocks: 2)
        deck.reclaimMemory()
        XCTAssertEqual(deck.tracksInMemory, 1)
    }

    /// With small buffers a fade-in spans several callbacks, so a change can land mid-fade.
    func testInterruptedFadeInDoesNotClick() throws {
        deck.seek(toSeconds: 1.0025)
        let samples = try render(blocks: 12, size: 128) { i in
            switch i {
            case 2: self.deck.play()
            case 3: self.deck.seek(toSeconds: 2.0025)
            case 4: self.deck.pause()
            default: break
            }
        }
        XCTAssertGreaterThan(samples.map(abs).max()!, 0.1)
        XCTAssertLessThan(largestStep(samples), 0.03)
    }

    func testScratchingSoundsContinuous() throws {
        deck.seek(toSeconds: 1)
        deck.beginScratch()
        // One touch update per 512-frame block, moving at normal playing speed.
        let samples = try render(blocks: 80) { _ in
            self.deck.scratch(bySeconds: 512 / EngineFormat.sampleRate)
        }
        let settled = samples.dropFirst(10 * block)
        let silent = settled.filter { abs($0) < 0.001 }.count
        XCTAssertLessThan(Double(silent) / Double(settled.count), 0.05)
        XCTAssertLessThan(largestStep(Array(settled)), 0.03)
    }

    func testHeldPlatterFallsSilent() throws {
        deck.seek(toSeconds: 1.0025)
        deck.play()
        _ = try render(blocks: 10)
        deck.pause()
        deck.beginScratch()
        let samples = try render(blocks: 60)
        XCTAssertLessThan(samples.suffix(block).map(abs).max()!, 0.001)
        deck.endScratch()
    }
}
