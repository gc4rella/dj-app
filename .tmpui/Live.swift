import XCTest

final class Live: XCTestCase {
    /// The workflow takes the picture from outside, so a slow one can't fail the test.
    func shot(_ name: String) {
        FileManager.default.createFile(atPath: "/tmp/shots/\(name).req", contents: nil)
        for _ in 0..<20 where !FileManager.default.fileExists(atPath: "/tmp/shots/\(name).png") { sleep(1) }
    }
    /// Presses play, reports whether the button flips and the clock moves, then pauses.
    func playCheck(_ app: XCUIApplication, _ what: String) -> Bool {
        let play = app.buttons["Play deck A"], pause = app.buttons["Pause deck A"]
        let time = app.buttons["Remaining time"]
        XCTAssertTrue(play.waitForExistence(timeout: 30))
        sleep(3)
        let from = time.value as? String ?? "?"
        play.tap()
        let flipped = pause.waitForExistence(timeout: 5)
        sleep(4)
        let still = pause.exists
        let to = time.value as? String ?? "?"
        print("LIVE play \(what): button flipped \(flipped), still playing \(still), time \(from) -> \(to)")
        if what.hasPrefix("bundled"), pause.exists { pause.tap() }
        return from != to
    }

    func testSearchDownloadLoad() {
        continueAfterFailure = false
        let app = XCUIApplication(bundleIdentifier: "com.dj-app.DJApp")
        app.launch()
        let load = app.buttons["Load a track into deck A"]
        XCTAssertTrue(load.waitForExistence(timeout: 30))
        let deck = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Deck A,'")).firstMatch
        let before = deck.label
        let control = playCheck(app, "bundled loop, before")
        load.tap()
        let find = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Find tracks online'")).firstMatch
        XCTAssertTrue(find.waitForExistence(timeout: 10)); find.tap()
        let releases = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'CC BY' OR label CONTAINS[c] 'Public domain' OR label CONTAINS[c] 'CC0'"))
        let t1 = Date()
        let browsed = releases.firstMatch.waitForExistence(timeout: 100)
        print("LIVE browse \(browsed) after \(Date().timeIntervalSince(t1))s, texts: \(app.staticTexts.allElementsBoundByIndex.prefix(30).map(\.label))")
        sleep(2); shot("1-browse")
        let top = browsed ? releases.firstMatch.label : "none"
        app.buttons["Techno"].tap()
        sleep(1)
        let t2 = Date()
        let searched = releases.firstMatch.waitForExistence(timeout: 100)
        print("LIVE techno \(searched) after \(Date().timeIntervalSince(t2))s, texts: \(app.staticTexts.allElementsBoundByIndex.prefix(30).map(\.label))")
        sleep(2); shot("2-techno"); XCTAssertTrue(searched)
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
        let downloaded = playCheck(app, "downloaded track")
        shot("5-playing")
        print("LIVE RESULT bundled plays: \(control), downloaded plays: \(downloaded)")
        // Saved in the library with its credit.
        load.tap(); sleep(2); app.swipeUp(); sleep(1); shot("6-library")
        XCTAssertTrue(downloaded)
    }
}
