import XCTest

final class Live: XCTestCase {
    let app = XCUIApplication(bundleIdentifier: "com.dj-app.DJApp")
    var loadButton: XCUIElement { app.buttons["Load a track into deck A"] }
    var play: XCUIElement { app.buttons["Play deck A"] }
    var pause: XCUIElement { app.buttons["Pause deck A"] }
    var time: String { app.buttons["Remaining time"].value as? String ?? "?" }

    /// Touches the middle of the button, like a finger would. XCUITest's own hittable check
    /// can't be relied on here: it reports the button as unreachable on an uncovered deck.
    @discardableResult func pressPlay() -> CGRect {
        let frame = play.frame
        print("LIVE play button \(frame.minY) to \(frame.maxY), window \(app.windows.firstMatch.frame.height)")
        play.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        return frame
    }

    func wait(_ format: String, _ element: XCUIElement, _ seconds: Double) -> Bool {
        let e = XCTNSPredicateExpectation(predicate: NSPredicate(format: format), object: element)
        return XCTWaiter().wait(for: [e], timeout: seconds) == .completed
    }

    /// Picks a library row by its middle, checks that the deck took it, then presses play.
    /// Returns nil when the pick failed, else whether the first press started the deck.
    func round(_ i: Int, _ title: String, settle: Bool) -> Bool? {
        loadButton.tap()
        let row = app.cells.containing(NSPredicate(format: "label CONTAINS %@", title)).firstMatch
        if !row.waitForExistence(timeout: 15) { app.swipeUp() }
        guard row.waitForExistence(timeout: 10) else { print("LIVE \(i) no row \(title)"); return nil }
        row.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let deck = app.buttons.matching(NSPredicate(format: "label == %@", "Deck A, \(title)")).firstMatch
        let closed = wait("exists == false", app.navigationBars["Load Deck A"], 15)
        guard deck.waitForExistence(timeout: 30), closed else {
            print("LIVE \(i) PICK IGNORED \(title), library closed \(closed)")
            return nil
        }
        if settle { sleep(2) }
        let from = time
        let frame = pressPlay()
        let ok = pause.waitForExistence(timeout: 6)
        sleep(2)
        print("LIVE \(i) button \(frame) \(title) settled \(settle) plays \(ok) time \(from) -> \(time)")
        if !ok { pressPlay(); print("LIVE \(i) second press plays \(pause.waitForExistence(timeout: 6))") }
        return ok
    }

    func testBStress() {
        app.launch()
        XCTAssertTrue(loadButton.waitForExistence(timeout: 60))
        let titles = ["Midnight House", "Warehouse Techno", "Neon Garage", "Acid Rush"]
        var bad = 0, unpicked = 0
        for i in 0..<16 {
            switch round(i, titles[(i + 1) % 4], settle: i % 2 == 0) {
            case nil:
                unpicked += 1
                app.terminate(); app.launch(); _ = loadButton.waitForExistence(timeout: 60)
            case false?: bad += 1
            default: break
            }
        }
        print("LIVE RESULT of 16: \(unpicked) picks ignored, \(bad) first presses did nothing")
        XCTAssertEqual(bad + unpicked, 0)
    }

    func testADownload() {
        continueAfterFailure = false
        app.launch()
        XCTAssertTrue(loadButton.waitForExistence(timeout: 60)); loadButton.tap()
        let find = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Find tracks online'")).firstMatch
        XCTAssertTrue(find.waitForExistence(timeout: 20)); find.tap()
        let releases = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'CC BY' OR label CONTAINS[c] 'CC0'"))
        XCTAssertTrue(releases.firstMatch.waitForExistence(timeout: 100)); releases.firstMatch.tap()
        let tracks = app.buttons.matching(NSPredicate(format: "label CONTAINS 'MB' AND enabled == true"))
        XCTAssertTrue(tracks.firstMatch.waitForExistence(timeout: 60))
        let title = tracks.firstMatch.label.components(separatedBy: ",")[0]
        tracks.firstMatch.tap()
        let deck = app.buttons.matching(NSPredicate(format: "label == %@", "Deck A, \(title)")).firstMatch
        XCTAssertTrue(deck.waitForExistence(timeout: 240))
        XCTAssertTrue(wait("exists == false", app.navigationBars.firstMatch, 30))
        let from = time
        pressPlay()
        let ok = pause.waitForExistence(timeout: 6)
        sleep(2)
        print("LIVE DOWNLOAD \(title) plays \(ok) time \(from) -> \(time)")
        // The dead press was on a downloaded track, so repeat with this one too.
        var results = [ok]
        for i in 0..<6 { results.append(round(100 + i, i % 2 == 0 ? "Acid Rush" : title, settle: false) ?? false) }
        print("LIVE DOWNLOAD RESULT \(results)")
        XCTAssertFalse(results.contains(false))
    }
}
