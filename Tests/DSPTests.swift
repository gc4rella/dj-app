import XCTest
@testable import DJApp

final class DSPTests: XCTestCase {
    func testInterpolatedSampleAtIntegerIndex() {
        let samples: [Float] = [0, 1, 2, 3]
        samples.withUnsafeBufferPointer { buf in
            let v = interpolatedSample(buf.baseAddress!, frameCount: 4, at: 2.0)
            XCTAssertEqual(v, 2.0, accuracy: 1e-6)
        }
    }

    func testInterpolatedSampleMidpoint() {
        let samples: [Float] = [0, 10]
        samples.withUnsafeBufferPointer { buf in
            let v = interpolatedSample(buf.baseAddress!, frameCount: 2, at: 0.5)
            XCTAssertEqual(v, 5.0, accuracy: 1e-6)
        }
    }

    func testInterpolatedSampleClampsPastEnd() {
        let samples: [Float] = [0, 10]
        samples.withUnsafeBufferPointer { buf in
            let v = interpolatedSample(buf.baseAddress!, frameCount: 2, at: 5.0)
            XCTAssertEqual(v, 0.0, accuracy: 1e-6) // out of range -> silence
        }
    }

    func testScratchPlaybackRateSupportsForwardReverseAndRest() {
        XCTAssertEqual(scratchPlaybackRate(distanceFrames: 0.25), 0)
        XCTAssertGreaterThan(scratchPlaybackRate(distanceFrames: 64), 0)
        XCTAssertLessThan(scratchPlaybackRate(distanceFrames: -64), 0)
        XCTAssertEqual(scratchPlaybackRate(distanceFrames: 10_000), 12)
        XCTAssertEqual(scratchPlaybackRate(distanceFrames: -10_000), -12)
    }
}
