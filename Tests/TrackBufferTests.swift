import XCTest
@testable import DJApp

final class TrackBufferTests: XCTestCase {
    func testStoresFramesAndReads() {
        let buf = TrackBuffer(channelCount: 2, frameCount: 3, sampleRate: 44100)
        buf.copyChannel(0, from: [0, 2, 4])
        buf.copyChannel(1, from: [1, 3, 5])
        XCTAssertEqual(buf.frameCount, 3)
        XCTAssertEqual(buf.channelPointer(0)[1], 2)
        XCTAssertEqual(buf.channelPointer(1)[2], 5)
    }

    func testMonoMixAverages() {
        let buf = TrackBuffer(channelCount: 2, frameCount: 2, sampleRate: 44100)
        buf.copyChannel(0, from: [0, 10])
        buf.copyChannel(1, from: [0, 20])
        XCTAssertEqual(buf.monoMix(0..<2), [0, 15])
        XCTAssertEqual(buf.monoMix(1..<2), [15])
    }

    func testAppendingInPiecesDropsWhatDoesNotFit() {
        let buf = TrackBuffer(channelCount: 1, frameCount: 5, sampleRate: 44100)
        var piece: [Float] = [1, 2, 3]
        func append() {
            piece.withUnsafeMutableBufferPointer { samples in
                withUnsafePointer(to: samples.baseAddress!) { buf.append($0, frames: 3) }
            }
        }
        append()
        append()
        buf.finishAppending()
        XCTAssertEqual(buf.monoMix(0..<buf.frameCount), [1, 2, 3, 1, 2])
    }

    func testFinishingShortensTheBuffer() {
        let buf = TrackBuffer(channelCount: 1, frameCount: 5, sampleRate: 44100)
        buf.finishAppending()
        XCTAssertEqual(buf.frameCount, 0)
    }

    func testDurationSeconds() {
        let buf = TrackBuffer(channelCount: 1, frameCount: 44100, sampleRate: 44100)
        XCTAssertEqual(buf.durationSeconds, 1.0, accuracy: 1e-9)
    }
}
