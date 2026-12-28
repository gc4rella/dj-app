import XCTest
@testable import DJApp

@MainActor
final class DeckViewModelTests: XCTestCase {
    private func makeDeck(bpm: Double?) -> DeckViewModel {
        let vm = DeckViewModel(id: "T", deck: Deck())
        vm.metadata = TrackMetadata(title: "t", artist: "a", bpm: bpm)
        vm.loadState = .loaded
        return vm
    }

    func testSyncMatchesOtherDeckBPM() {
        let a = makeDeck(bpm: 124)
        let b = makeDeck(bpm: 128)
        a.sync(to: b)
        XCTAssertEqual(a.effectiveBPM!, 128, accuracy: 0.01)
    }

    func testSyncMatchesHalfAndDoubleTime() {
        let slow = makeDeck(bpm: 86)
        let fast = makeDeck(bpm: 174)
        slow.sync(to: fast)
        XCTAssertEqual(slow.effectiveBPM!, 87, accuracy: 0.01)
        fast.sync(to: slow)
        XCTAssertEqual(fast.effectiveBPM!, 174, accuracy: 0.01)
    }

    func testSyncRefusesTemposTooFarApart() {
        let slow = makeDeck(bpm: 100)
        let fast = makeDeck(bpm: 140)
        slow.tempoPercent = 1
        XCTAssertFalse(slow.canSync(to: fast))
        slow.sync(to: fast)
        XCTAssertEqual(slow.tempoPercent, 1, accuracy: 0.001)
    }

    func testSyncFollowsOtherDecksTempoFader() {
        let a = makeDeck(bpm: 126)
        let b = makeDeck(bpm: 128)
        b.tempoPercent = -2 // b now ~125.4 effective
        a.sync(to: b)
        XCTAssertEqual(a.effectiveBPM!, b.effectiveBPM!, accuracy: 0.01)
    }

    func testCanSyncRequiresBothBPMs() {
        let known = makeDeck(bpm: 120)
        let unknown = makeDeck(bpm: nil)
        XCTAssertFalse(known.canSync(to: unknown))
        XCTAssertFalse(unknown.canSync(to: known))
        XCTAssertTrue(known.canSync(to: makeDeck(bpm: 120)))
    }

    // MARK: - Beatgrid + phase-aligned SYNC (real load path)

    private func writeLoop(bpm: Double) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("vm_loop_\(UUID().uuidString).wav")
        try DemoLoopGenerator.writeFourOnFloor(to: url, bpm: bpm, bars: 8)
        return url
    }

    private func loadAndAnalyze(_ vm: DeckViewModel, url: URL) async throws {
        vm.load(url: url)
        let deadline = Date().addingTimeInterval(15)
        while !vm.beatgridDetected {
            if case .failed(let message) = vm.loadState { XCTFail("load failed: \(message)"); return }
            guard Date() < deadline else { XCTFail("analysis timed out"); return }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
    }

    func testLoadDetectsBeatgridFromAudio() async throws {
        let url = try writeLoop(bpm: 124)
        defer { try? FileManager.default.removeItem(at: url) }
        let vm = DeckViewModel(id: "T", deck: Deck())
        try await loadAndAnalyze(vm, url: url)
        XCTAssertTrue(vm.beatgridDetected)
        XCTAssertEqual(vm.beatgrid!.bpm, 124, accuracy: 0.5)
    }

    func testSyncAlignsBeatPhaseWhenBothPlaying() async throws {
        let urlA = try writeLoop(bpm: 124)
        let urlB = try writeLoop(bpm: 128)
        defer {
            try? FileManager.default.removeItem(at: urlA)
            try? FileManager.default.removeItem(at: urlB)
        }
        let a = DeckViewModel(id: "A", deck: Deck())
        let b = DeckViewModel(id: "B", deck: Deck())
        try await loadAndAnalyze(a, url: urlA)
        try await loadAndAnalyze(b, url: urlB)

        // No engine running, so playheads stay where we put them.
        a.togglePlay(); b.togglePlay()
        a.seek(toSeconds: 3.1)
        b.seek(toSeconds: 2.7)
        a.sync(to: b)

        XCTAssertEqual(a.effectiveBPM!, b.effectiveBPM!, accuracy: 0.01)
        let phaseA = a.beatgrid!.beatPhase(at: a.playheadSeconds)
        let phaseB = b.beatgrid!.beatPhase(at: b.playheadSeconds)
        let wrapped = min(abs(phaseA - phaseB), 1 - abs(phaseA - phaseB))
        XCTAssertLessThan(wrapped, 0.02, "beats not aligned after SYNC")
    }

    func testSyncDoesNotMovePausedDeck() async throws {
        let urlA = try writeLoop(bpm: 124)
        let urlB = try writeLoop(bpm: 128)
        defer {
            try? FileManager.default.removeItem(at: urlA)
            try? FileManager.default.removeItem(at: urlB)
        }
        let a = DeckViewModel(id: "A", deck: Deck())
        let b = DeckViewModel(id: "B", deck: Deck())
        try await loadAndAnalyze(a, url: urlA)
        try await loadAndAnalyze(b, url: urlB)

        a.seek(toSeconds: 3.0)
        a.sync(to: b)   // paused: tempo matches, playhead must not jump
        XCTAssertEqual(a.effectiveBPM!, b.effectiveBPM!, accuracy: 0.01)
        XCTAssertEqual(a.playheadSeconds, 3.0, accuracy: 0.001)
    }

    func testBarStartIsRememberedForTheTrack() async throws {
        let suite = "bar-start-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let url = try writeLoop(bpm: 120)
        defer { try? FileManager.default.removeItem(at: url) }
        let track = TrackRef(id: "loop", title: "Loop", url: url, isBundled: false)

        func loadedDeck() async throws -> DeckViewModel {
            let vm = DeckViewModel(id: "T", deck: Deck(), defaults: defaults)
            vm.load(track: track)
            let deadline = Date().addingTimeInterval(15)
            while !vm.beatgridDetected, Date() < deadline {
                try await Task.sleep(nanoseconds: 20_000_000)
            }
            return vm
        }

        let first = try await loadedDeck()
        XCTAssertFalse(first.barStartConfirmed)
        let original = try XCTUnwrap(first.beatgrid)
        first.seek(toSeconds: original.firstBeatOffset + 2 * original.secondsPerBeat)
        first.setBarStart()
        let second = try await loadedDeck()
        XCTAssertTrue(second.barStartConfirmed)
        XCTAssertEqual(second.beatgrid!.firstBeatOffset,
                       original.firstBeatOffset + 2 * original.secondsPerBeat, accuracy: 0.001)
    }

    func testRapidSecondLoadWinsOverFirst() async throws {
        let url1 = try writeLoop(bpm: 100)
        let url2 = try writeLoop(bpm: 140)
        defer {
            try? FileManager.default.removeItem(at: url1)
            try? FileManager.default.removeItem(at: url2)
        }
        let vm = DeckViewModel(id: "T", deck: Deck())
        vm.load(url: url1)     // superseded immediately
        try await loadAndAnalyze(vm, url: url2)
        XCTAssertEqual(vm.beatgrid!.bpm, 140, accuracy: 0.5,
                       "stale first load overwrote the newer one")
    }

    func testCueIgnoredWhenNotLoaded() {
        let vm = DeckViewModel(id: "T", deck: Deck())
        vm.setCuePoint()
        XCTAssertEqual(vm.cuePointSeconds, 0)
        vm.cue() // must not crash or change state on an empty deck
        XCTAssertFalse(vm.isPlaying)
    }

    func testLoopToggleRequiresLoadedTrack() {
        let vm = DeckViewModel(id: "T", deck: Deck())
        vm.toggleLoop()
        XCTAssertFalse(vm.isLooping)

        vm.loadState = .loaded
        vm.toggleLoop()
        XCTAssertTrue(vm.isLooping)
        vm.toggleLoop()
        XCTAssertFalse(vm.isLooping)
    }

    func testPlayAfterTheEndStartsAgainFromTheCuePoint() async throws {
        let url = try writeLoop(bpm: 124)
        defer { try? FileManager.default.removeItem(at: url) }
        let vm = DeckViewModel(id: "T", deck: Deck())
        try await loadAndAnalyze(vm, url: url)
        vm.seek(toSeconds: 2)
        vm.setCuePoint()

        vm.seek(toSeconds: vm.durationSeconds)
        vm.togglePlay()
        XCTAssertTrue(vm.isPlaying)
        XCTAssertEqual(vm.playheadSeconds, 2, accuracy: 0.001)

        // A cue point at the very end can't be played from either.
        vm.pause()
        vm.seek(toSeconds: vm.durationSeconds)
        vm.setCuePoint()
        vm.togglePlay()
        XCTAssertEqual(vm.playheadSeconds, 0, accuracy: 0.001)

        // Anywhere else, play carries on from where the deck is.
        vm.pause()
        vm.seek(toSeconds: 5)
        vm.togglePlay()
        XCTAssertEqual(vm.playheadSeconds, 5, accuracy: 0.001)
    }

    func testPauseStopsOldBufferWhileReplacementIsLoading() {
        let deck = Deck()
        let buffer = TrackBuffer(channelCount: EngineFormat.channelCount,
                                 frameCount: 32,
                                 sampleRate: EngineFormat.sampleRate)
        deck.load(buffer)
        deck.play()
        XCTAssertTrue(deck.isPlaying)

        let vm = DeckViewModel(id: "T", deck: deck)
        vm.loadState = .loading
        vm.pause()

        XCTAssertFalse(deck.isPlaying)
        XCTAssertFalse(vm.isPlaying)
    }
}
