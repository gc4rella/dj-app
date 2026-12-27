import XCTest

final class Live: XCTestCase {
    func shot(_ name: String) {
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "/tmp/shots/\(name).png"))
    }
    func testSearchDownloadLoad() {
        continueAfterFailure = false
        let app = XCUIApplication(bundleIdentifier: "com.dj-app.DJApp")
        app.launch()
        let load = app.buttons["Load a track into deck A"]
        XCTAssertTrue(load.waitForExistence(timeout: 30))
        let deck = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Deck A,'")).firstMatch
        let before = deck.label
        load.tap()
        let find = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Find tracks online'")).firstMatch
        XCTAssertTrue(find.waitForExistence(timeout: 10)); find.tap()
        let releases = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'CC BY' OR label CONTAINS[c] 'Public domain' OR label CONTAINS[c] 'CC0'"))
        let browsed = releases.firstMatch.waitForExistence(timeout: 60)
        shot("1-browse"); XCTAssertTrue(browsed)
        let top = releases.firstMatch.label
        app.buttons["Techno"].tap()
        sleep(1)
        XCTAssertTrue(releases.firstMatch.waitForExistence(timeout: 60))
        shot("2-techno")
        print("LIVE browse top: \(top) | techno top: \(releases.firstMatch.label)")
        releases.firstMatch.tap()
        let tracks = app.buttons.matching(NSPredicate(format: "label CONTAINS 'MB' AND enabled == true"))
        let listed = tracks.firstMatch.waitForExistence(timeout: 60)
        shot("3-release"); XCTAssertTrue(listed)
        let track = tracks.firstMatch.label
        print("LIVE track: \(track)")
        tracks.firstMatch.tap()
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: app.navigationBars.firstMatch)
        let closed = XCTWaiter().wait(for: [gone], timeout: 180)
        shot("4-after"); XCTAssertEqual(closed, .completed)
        let title = track.components(separatedBy: ",")[0]
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "Deck A, \(title)"), object: deck)
        let t = Date()
        let loaded = XCTWaiter().wait(for: [ready], timeout: 180)
        print("LIVE load wait \(Date().timeIntervalSince(t))s, deck: \(deck.label)")
        shot("4b-loaded"); XCTAssertEqual(loaded, .completed)
        let time = app.buttons["Remaining time"]
        let t0 = time.value as? String ?? "?"
        app.buttons["Play deck A"].tap()
        sleep(5)
        let t1 = time.value as? String ?? "?"
        shot("5-playing")
        print("LIVE deck before: \(before) | after: \(deck.label) | time \(t0) -> \(t1)")
        XCTAssertNotEqual(t0, t1)
        // Saved in the library with its credit.
        load.tap(); sleep(2); app.swipeUp(); sleep(1); shot("6-library")
    }
}
