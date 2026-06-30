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
        let mono = buf.monoMix()
        XCTAssertEqual(mono, [0, 15])
    }

    func testDurationSeconds() {
        let buf = TrackBuffer(channelCount: 1, frameCount: 44100, sampleRate: 44100)
        XCTAssertEqual(buf.durationSeconds, 1.0, accuracy: 1e-9)
    }
}
