import XCTest
@testable import DJApp

final class DeckScratchTests: XCTestCase {
    private func makeDeck(durationSeconds: Double = 2) -> Deck {
        let deck = Deck()
        let frames = Int(durationSeconds * EngineFormat.sampleRate)
        deck.load(TrackBuffer(channelCount: EngineFormat.channelCount,
                              frameCount: frames,
                              sampleRate: EngineFormat.sampleRate))
        return deck
    }

    func testScratchAccumulatesHandMovementFromEnginePosition() {
        let deck = makeDeck()
        deck.seek(toSeconds: 0.75)
        deck.beginScratch()

        XCTAssertEqual(deck.scratch(bySeconds: 0.20), 0.95, accuracy: 0.0001)
        XCTAssertEqual(deck.scratch(bySeconds: -0.05), 0.90, accuracy: 0.0001)

        deck.endScratch()
        XCTAssertEqual(deck.positionSeconds, 0.90, accuracy: 0.0001)
    }

    func testScratchCanMoveAwayFromAClampedEndpointImmediately() {
        let deck = makeDeck()
        deck.seek(toSeconds: 0)
        deck.beginScratch()

        XCTAssertEqual(deck.scratch(bySeconds: -0.25), 0, accuracy: 0.0001)
        XCTAssertEqual(deck.scratch(bySeconds: 0.10), 0.10, accuracy: 0.0001)

        deck.endScratch()
        XCTAssertEqual(deck.positionSeconds, 0.10, accuracy: 0.0001)
    }

    func testScratchTouchWithoutMovementDoesNotSeek() {
        let deck = makeDeck()
        deck.seek(toSeconds: 0.5)

        deck.beginScratch()
        deck.endScratch()

        XCTAssertEqual(deck.positionSeconds, 0.5, accuracy: 0.0001)
    }
}
