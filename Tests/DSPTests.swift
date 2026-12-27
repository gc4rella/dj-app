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

    /// Follow a finger whose position is reported 60 times a second.
    private func scratchVelocities(fingerSpeed: Double) -> [Double] {
        var position = 0.0, target = 0.0, velocity = 0.0
        return (0..<44_100).map { frame in
            if frame % 735 == 0 { target += 735 * fingerSpeed }
            velocity = scratchVelocity(velocity, distanceFrames: target - position)
            position += velocity
            return velocity
        }
    }

    func testScratchFollowsTheFingerWithoutGaps() {
        for speed in [1.0, -3.0] {
            for velocity in scratchVelocities(fingerSpeed: speed).dropFirst(10_000) {
                XCTAssertEqual(velocity / speed, 1, accuracy: 0.25)
            }
        }
    }

    func testScratchComesToRest() {
        var position = 0.0, velocity = 1.0
        for _ in 0..<44_100 {
            velocity = scratchVelocity(velocity, distanceFrames: 500 - position)
            position += velocity
        }
        XCTAssertEqual(position, 500, accuracy: 0.01)
        XCTAssertEqual(velocity, 0, accuracy: 1e-6)
    }
}
