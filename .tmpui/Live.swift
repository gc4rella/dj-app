import XCTest

/// Loads and plays over and over, pressing play as soon as the deck allows it.
final class Live: XCTestCase {
    func testLoadPlayStress() {
        continueAfterFailure = true
        let app = XCUIApplication(bundleIdentifier: "com.dj-app.DJApp")
        app.launch()
        let load = app.buttons["Load a track into deck A"]
        XCTAssertTrue(load.waitForExistence(timeout: 60))
        let deck = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Deck A,'")).firstMatch
        let play = app.buttons["Play deck A"], pause = app.buttons["Pause deck A"]
        let titles = ["Midnight House", "Warehouse Techno", "Neon Garage", "Acid Rush"]
        var bad = 0
        for i in 0..<16 {
            let title = titles[(i + 1) % 4]
            load.tap()
            let row = app.cells.containing(NSPredicate(format: "label CONTAINS %@", title)).firstMatch
            guard row.waitForExistence(timeout: 20) else { print("LIVE \(i) no row"); continue }
            row.tap()
            let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "Deck A, \(title)"), object: deck)
            _ = XCTWaiter().wait(for: [ready], timeout: 60)
            // Odd rounds press at once; even rounds wait for the sheet to settle.
            if i % 2 == 0 { sleep(2) }
            // The closing library sheet covers the button for a moment.
            let hittable = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hittable == true"), object: play)
            _ = XCTWaiter().wait(for: [hittable], timeout: 30)
            NSLog("LIVE \(i) tapping play")
            play.tap()
            let ok = pause.waitForExistence(timeout: 6)
            if !ok { bad += 1 }
            print("LIVE \(i) \(title) settle \(i % 2 == 0) plays \(ok) play enabled \(play.exists ? play.isEnabled : true)")
            if !ok { play.tap(); print("LIVE \(i) second press plays \(pause.waitForExistence(timeout: 6))") }
        }
        print("LIVE RESULT \(bad) of 16 first presses did nothing")
        XCTAssertEqual(bad, 0)
    }

    func testDownloadThenPlay() {
        continueAfterFailure = false
        let app = XCUIApplication(bundleIdentifier: "com.dj-app.DJApp")
        app.launch()
        let load = app.buttons["Load a track into deck A"]
        XCTAssertTrue(load.waitForExistence(timeout: 60)); load.tap()
        let find = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Find tracks online'")).firstMatch
        XCTAssertTrue(find.waitForExistence(timeout: 20)); find.tap()
        let releases = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'CC BY' OR label CONTAINS[c] 'CC0'"))
        XCTAssertTrue(releases.firstMatch.waitForExistence(timeout: 100))
        app.buttons["Techno"].tap(); sleep(1)
        XCTAssertTrue(releases.firstMatch.waitForExistence(timeout: 100)); releases.firstMatch.tap()
        let tracks = app.buttons.matching(NSPredicate(format: "label CONTAINS 'MB' AND enabled == true"))
        XCTAssertTrue(tracks.firstMatch.waitForExistence(timeout: 60))
        let title = tracks.firstMatch.label.components(separatedBy: ",")[0]
        tracks.firstMatch.tap()
        let deck = app.buttons.matching(NSPredicate(format: "label == %@", "Deck A, \(title)")).firstMatch
        XCTAssertTrue(deck.waitForExistence(timeout: 240))
        let time = app.buttons["Remaining time"]
        let from = time.value as? String ?? "?"
        let button = app.buttons["Play deck A"]
        let hittable = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hittable == true"), object: button)
        _ = XCTWaiter().wait(for: [hittable], timeout: 30)
        button.tap()
        let plays = app.buttons["Pause deck A"].waitForExistence(timeout: 6)
        sleep(4)
        let to = time.value as? String ?? "?"
        print("LIVE DOWNLOAD \(title): plays \(plays), time \(from) -> \(to)")
        XCTAssertTrue(plays); XCTAssertNotEqual(from, to)
    }
}
