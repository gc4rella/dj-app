import XCTest
@testable import DJApp

final class CompactDeckLayoutTests: XCTestCase {
    func testTallPhonesKeepTheFullDeck() {
        XCTAssertEqual(CompactDeckLayout(screenHeight: 759), CompactDeckLayout()) // iPhone 16
    }

    func testSlightlyShortPhonesOnlyShrinkThePlatter() {
        let mini = CompactDeckLayout(screenHeight: 728) // iPhone 13 mini
        XCTAssertTrue(mini.showsHeader)
        XCTAssertEqual(mini.platterSize, 122)
    }

    func testIPhoneSEMakesRoomForTheTransportControls() {
        let se = CompactDeckLayout(screenHeight: 647)
        XCTAssertFalse(se.showsHeader)
        XCTAssertEqual(se.platterSize, 101)
    }

    func testPlatterStaysLargeEnoughToScratch() {
        XCTAssertEqual(CompactDeckLayout(screenHeight: 400).platterSize, 96)
    }
}
