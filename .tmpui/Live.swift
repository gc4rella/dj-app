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
}
