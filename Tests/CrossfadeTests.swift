import XCTest
@testable import DJApp

final class CrossfadeTests: XCTestCase {
    func testCrossfadeEnds() {
        let left = crossfadeGains(0)
        XCTAssertEqual(left.a, 1, accuracy: 1e-5)
        XCTAssertEqual(left.b, 0, accuracy: 1e-5)
        let right = crossfadeGains(1)
        XCTAssertEqual(right.a, 0, accuracy: 1e-5)
        XCTAssertEqual(right.b, 1, accuracy: 1e-5)
    }

    func testCrossfadeCenterEqualPower() {
        let mid = crossfadeGains(0.5)
        XCTAssertEqual(mid.a, Float(2).squareRoot() / 2, accuracy: 1e-5)
        XCTAssertEqual(mid.b, Float(2).squareRoot() / 2, accuracy: 1e-5)
        // equal-power: a^2 + b^2 == 1 across the range
        XCTAssertEqual(mid.a * mid.a + mid.b * mid.b, 1, accuracy: 1e-5)
    }

    func testTempoRate() {
        XCTAssertEqual(rate(forTempoPercent: 0), 1.0, accuracy: 1e-9)
        XCTAssertEqual(rate(forTempoPercent: 8), 1.08, accuracy: 1e-9)
        XCTAssertEqual(rate(forTempoPercent: -8), 0.92, accuracy: 1e-9)
    }
}
