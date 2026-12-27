import XCTest
@testable import DJApp

final class ChannelStripTests: XCTestCase {
    func testFilterIsOffAroundCenter() {
        for position in [0, 0.02, -0.02] {
            let setting = FilterSetting(position: position)
            XCTAssertNil(setting.lowPassHz)
            XCTAssertNil(setting.highPassHz)
        }
    }

    func testFilterSweepsOneSideAtATime() {
        let left = FilterSetting(position: -1)
        XCTAssertEqual(left.lowPassHz!, 120, accuracy: 0.01)
        XCTAssertNil(left.highPassHz)
        let right = FilterSetting(position: 1)
        XCTAssertEqual(right.highPassHz!, 8_000, accuracy: 0.01)
        XCTAssertNil(right.lowPassHz)
        XCTAssertLessThan(FilterSetting(position: -0.6).lowPassHz!, FilterSetting(position: -0.3).lowPassHz!)
    }

    func testFilterDrivesTheDeckEQ() {
        let deck = Deck()
        deck.setFilter(-1)
        XCTAssertFalse(deck.eq.bands[3].bypass)
        XCTAssertTrue(deck.eq.bands[4].bypass)
        deck.setFilter(0)
        XCTAssertTrue(deck.eq.bands[3].bypass)
        XCTAssertTrue(deck.eq.bands[4].bypass)
    }

    func testMeterScaleAndFall() {
        XCTAssertEqual(meterFraction(0), 0)
        XCTAssertEqual(meterFraction(1), 1)
        XCTAssertEqual(meterFraction(2), 1)
        XCTAssertEqual(meterStep(from: 0.2, measured: 0.9), 0.9)
        XCTAssertLessThan(meterStep(from: 0.9, measured: 0), 0.9)
        XCTAssertEqual(meterStep(from: 0.001, measured: 0), 0)
    }
}
