import AVFAudio
import XCTest
@testable import DJApp

/// Builds a mix sample by sample: 5 s of deck A, an overlap, then 5 s of deck B.
private struct MixScript {
    var overlap = 16.0
    var a = DeckSample(loadID: 1, isPlaying: true, position: 60, rms: 0.2)
    var b = DeckSample(loadID: 1, isPlaying: false, position: 10, rms: 0.2)
    /// Adjusts the decks during the overlap; `progress` runs from 0 to 1.
    var during: (_ mix: inout MixSample, _ progress: Double) -> Void = { _, _ in }
    var after: (_ mix: inout MixSample) -> Void = { _ in }

    static let step = 0.05

    func samples() -> [MixSample] {
        var result: [MixSample] = []
        var deckA = a, deckB = b
        let leadIn = Int(5 / Self.step), mixing = Int(overlap / Self.step), total = 2 * leadIn + mixing
        for i in 0..<total {
            if i == leadIn { deckB.isPlaying = true }
            if i == leadIn + mixing { deckA.isPlaying = false }
            var mix = MixSample(time: Double(i) * Self.step, a: deckA, b: deckB)
            if i >= leadIn, i < leadIn + mixing { during(&mix, Double(i - leadIn) / Double(mixing)) }
            if i >= leadIn + mixing { after(&mix) }
            result.append(mix)
            if deckA.isPlaying { deckA.position += Self.step * rate(forTempoPercent: deckA.tempoPercent) }
            if deckB.isPlaying { deckB.position += Self.step * rate(forTempoPercent: deckB.tempoPercent) }
        }
        return result
    }

    func transitions() -> [Transition] {
        var recorder = TransitionRecorder()
        return samples().compactMap { recorder.add($0) }
    }
}

/// Swaps the basslines halfway and trades volume at constant power.
private func cleanMix(_ mix: inout MixSample, _ progress: Double) {
    let gains = crossfadeGains(progress)
    mix.a.gain = max(Double(gains.a), 0.1)
    mix.b.gain = max(Double(gains.b), 0.1)
    if progress < 0.5 { mix.b.eqLow = -24 } else { mix.a.eqLow = -24 }
}

final class TransitionRecorderTests: XCTestCase {
    func testRecordsOneTransitionFromTheFirstDeckToTheSecond() throws {
        let found = MixScript().transitions()
        XCTAssertEqual(found.count, 1)
        let transition = try XCTUnwrap(found.first)
        XCTAssertEqual(transition.incoming, .b)
        XCTAssertEqual(transition.duration, 16, accuracy: 0.11)
        XCTAssertEqual(transition.samples[transition.overlap.lowerBound].time - transition.samples[0].time,
                       TransitionRecorder.margin, accuracy: 0.11)
    }

    func testCutsAndPulledBackTracksAreNotTransitions() {
        XCTAssertTrue(MixScript(overlap: 1).transitions().isEmpty)
        var pulledBack = MixScript().samples()
        for i in pulledBack.indices where pulledBack[i].time >= 15 {
            pulledBack[i].a.isPlaying = true
            pulledBack[i].b.isPlaying = false
        }
        var recorder = TransitionRecorder()
        XCTAssertTrue(pulledBack.compactMap { recorder.add($0) }.isEmpty)
    }

    func testSwitchingBackAfterAMomentOfTheNewTrackIsNotATransition() {
        var samples = MixScript(overlap: 3).samples() // B alone from 8 s
        for i in samples.indices where samples[i].time >= 8.5 {
            samples[i].a.isPlaying = true
            samples[i].b.isPlaying = false
        }
        var recorder = TransitionRecorder()
        XCTAssertTrue(samples.compactMap { recorder.add($0) }.isEmpty)
    }

    func testBothDecksStartedTogetherIsNotATransition() {
        let samples = MixScript().samples().filter { $0.time >= 5 }
        var recorder = TransitionRecorder()
        XCTAssertTrue(samples.compactMap { recorder.add($0) }.isEmpty)
    }

    func testAScratchDoesNotSplitTheMix() throws {
        let found = MixScript(during: { mix, progress in
            if (0.4..<0.5).contains(progress) { mix.b.isPlaying = false }
        }).transitions()
        XCTAssertEqual(found.count, 1)
        XCTAssertEqual(try XCTUnwrap(found.first).duration, 16, accuracy: 0.11)
    }

    func testLoadingTheNextTrackCompletesTheTransitionButReplacingALiveOneDoesNot() {
        func transitions(reloadAt time: Double) -> [Transition] {
            var samples = MixScript().samples()
            for i in samples.indices where samples[i].time >= time { samples[i].a.loadID = 2 }
            var recorder = TransitionRecorder()
            return samples.compactMap { recorder.add($0) }
        }
        XCTAssertEqual(transitions(reloadAt: 23).count, 1)
        XCTAssertEqual(transitions(reloadAt: 12).count, 0)
    }

    func testRetryPointGivesALeadInWithTheIncomingTrackAtItsCue() throws {
        let transition = try XCTUnwrap(MixScript().transitions().first)
        let point = transition.retryPoint
        XCTAssertFalse(point.b.isPlaying)
        XCTAssertEqual(point.b.position, 10, accuracy: 1e-6)
        XCTAssertTrue(point.a.isPlaying)
        XCTAssertEqual(point.a.position, 61, accuracy: 0.11) // 4 s before the mix at 65
    }

    func testRetryPointRewindsATrackThatWasAlreadyRunningSilently() throws {
        var samples = MixScript().samples()
        for i in samples.indices where samples[i].time < 5 {
            samples[i].b.isPlaying = true
            samples[i].b.gain = 0
            samples[i].b.position = 5 + samples[i].time
        }
        var recorder = TransitionRecorder()
        let transition = try XCTUnwrap(samples.compactMap { recorder.add($0) }.first)
        let point = transition.retryPoint
        XCTAssertTrue(point.b.isPlaying)
        // The two tracks keep the same distance they had going into the mix.
        XCTAssertEqual(point.a.position - point.b.position, 55, accuracy: 0.06)
        XCTAssertEqual(point.b.position, 6, accuracy: 0.11)
    }
}

final class TransitionScorerTests: XCTestCase {
    private let bassy = BassMap(flags: Array(repeating: true, count: 3000))
    private let bassless = BassMap(flags: Array(repeating: false, count: 3000))

    private func review(_ script: MixScript, outgoing: TrackFacts? = nil,
                        incoming: TrackFacts? = nil) throws -> TransitionReview? {
        let transition = try XCTUnwrap(script.transitions().first)
        return TransitionScorer(transition: transition,
                                outgoing: outgoing ?? TrackFacts(bassMap: bassy),
                                incoming: incoming ?? TrackFacts(bassMap: bassy)).review()
    }

    func testCleanMixGetsPraiseAndNothingToFix() throws {
        let review = try XCTUnwrap(self.review(MixScript(during: cleanMix)))
        XCTAssertEqual(review.praise, "You kept the two basslines apart.")
        XCTAssertNil(review.fix)
    }

    func testBothBasslinesUpIsTheThingToFix() throws {
        let review = try XCTUnwrap(self.review(MixScript(during: { mix, progress in
            cleanMix(&mix, progress)
            mix.a.eqLow = 0; mix.b.eqLow = 0; mix.a.gain = 0.7; mix.b.gain = 0.7
        })))
        XCTAssertEqual(review.fix?.problem, "Both basslines were up for 16 seconds.")
        XCTAssertEqual(review.praise, "The volume stayed even all the way through.")
    }

    func testRaisedKnobsOverABasslessIntroAreNotAClash() throws {
        let review = try self.review(MixScript(during: { mix, _ in mix.a.gain = 0.7; mix.b.gain = 0.7 }),
                                incoming: TrackFacts(bassMap: bassless))
        XCTAssertNil(review?.fix)
        XCTAssertNotEqual(review?.praise, "You kept the two basslines apart.")
    }

    func testHighPassFilterCountsAsTakingTheBassOut() throws {
        let review = try self.review(MixScript(during: { mix, _ in
            mix.a.gain = 0.7; mix.b.gain = 0.7; mix.b.filter = 0.7
        }))
        XCTAssertNil(review?.fix)
    }

    func testVolumeProblemsAreNamed() throws {
        let louder = try review(MixScript(during: { mix, _ in
            mix.b.eqLow = -24; mix.a.rms = 0.4
        }))
        XCTAssertEqual(louder?.fix?.problem, "The mix got 7 dB louder while both tracks were up.")

        let dip = try review(MixScript(during: { mix, progress in
            mix.b.eqLow = -24
            let gain = (0.3..<0.7).contains(progress) ? 0.2 : 0.7
            mix.a.gain = gain; mix.b.gain = gain
        }))
        XCTAssertEqual(dip?.fix?.problem, "The sound dropped by 11 dB during the mix.")

        let step = try review(MixScript(during: cleanMix, after: { $0.b.rms = 0.4 }))
        XCTAssertEqual(step?.fix?.problem, "The new track ended up 6 dB louder than the old one.")
    }

    func testNothingIsSaidWithoutData() throws {
        var script = MixScript()
        script.a.rms = 0; script.b.rms = 0
        XCTAssertNil(try review(script, outgoing: TrackFacts(), incoming: TrackFacts()))
    }

    // MARK: - Beats

    /// Both tracks at 120 BPM; the incoming one is `offset` seconds ahead of the beat.
    private func beatReview(offset: Double, tempoPercent: Double = 0, incomingBPM: Double = 120) throws -> TransitionReview? {
        var script = MixScript(during: cleanMix)
        script.b.position += offset
        script.b.tempoPercent = tempoPercent
        return try review(script,
                          outgoing: TrackFacts(beatgrid: Beatgrid(bpm: 120, firstBeatOffset: 0)),
                          incoming: TrackFacts(beatgrid: Beatgrid(bpm: incomingBPM, firstBeatOffset: 0)))
    }

    func testTightBeatsArePraised() throws {
        let review = try beatReview(offset: 0.005)
        XCTAssertEqual(review?.praise, "Your beats stayed tight together.")
        XCTAssertNil(review?.fix)
    }

    func testOffsetBeatsSayWhichWayToPush() throws {
        let ahead = try XCTUnwrap(beatReview(offset: 0.060)?.fix)
        XCTAssertEqual(ahead.problem, "Your beats were about 60 ms apart.")
        XCTAssertTrue(ahead.advice.hasPrefix("Deck B ran ahead."))
        let behind = try XCTUnwrap(beatReview(offset: -0.060)?.fix)
        XCTAssertTrue(behind.advice.hasPrefix("Deck B ran behind."))
    }

    func testMismatchedTempoIsReportedAsDrift() throws {
        // 0.4% fast for 16 s ends about 64 ms ahead; the last window's median is about 60.
        let fix = try XCTUnwrap(beatReview(offset: 0, tempoPercent: 0.4)?.fix)
        XCTAssertTrue(fix.problem.hasPrefix("Your beats drifted"), fix.problem)
    }

    /// At 120 BPM with beats aligned; the incoming track is `beats` beats ahead in its bar.
    private func barReview(beats: Double, confirmed: Bool = true) throws -> TransitionReview? {
        var script = MixScript(during: cleanMix)
        script.a.position = 59 // on a bar line when the mix starts 5 s later
        script.b.position = 10 + beats * 0.5
        let grid = Beatgrid(bpm: 120, firstBeatOffset: 0)
        return try review(script, outgoing: TrackFacts(beatgrid: grid, barStartConfirmed: true),
                          incoming: TrackFacts(beatgrid: grid, barStartConfirmed: confirmed))
    }

    func testComingInOnTheBarIsPraised() throws {
        let review = try barReview(beats: 0)
        XCTAssertEqual(review?.praise, "You brought deck B in right on the bar.")
        XCTAssertNil(review?.fix)
    }

    func testComingInOffTheBarSaysByHowMuch() throws {
        XCTAssertEqual(try barReview(beats: 1)?.fix?.problem, "Deck B came in a beat early.")
        XCTAssertEqual(try barReview(beats: -1)?.fix?.problem, "Deck B came in a beat late.")
        XCTAssertEqual(try barReview(beats: 2)?.fix?.problem, "Deck B came in two beats off the bar.")
    }

    func testBarsAreNotJudgedUntilBothAreMarked() throws {
        let review = try barReview(beats: 1, confirmed: false)
        XCTAssertNil(review?.fix)
        XCTAssertEqual(review?.praise, "Your beats stayed tight together.")
    }

    func testUnmatchedTemposAreNamed() throws {
        let fix = try XCTUnwrap(beatReview(offset: 0, incomingBPM: 126)?.fix)
        XCTAssertEqual(fix.problem, "The tracks were at different speeds: 120.0 and 126.0 BPM.")
    }

    func testHalfTimeTracksStillLineUp() throws {
        XCTAssertNil(try beatReview(offset: 0, incomingBPM: 60)?.fix)
    }
}

final class BassMapTests: XCTestCase {
    func testFindsTheBassAndIgnoresHighSounds() {
        // 4 s of a 5 kHz tone, then 4 s of a 60 Hz one.
        let rate = 44_100.0
        let samples = (0..<Int(8 * rate)).map { i -> Float in
            let t = Double(i) / rate
            return Float(0.5 * sin(2 * .pi * (t < 4 ? 5_000 : 60) * t))
        }
        let buffer = TrackBuffer(channelCount: 1, frameCount: samples.count, sampleRate: rate)
        buffer.copyChannel(0, from: samples)
        let map = BassMap(buffer: buffer)
        XCTAssertFalse(map.hasBass(at: 2))
        XCTAssertTrue(map.hasBass(at: 6))
        XCTAssertFalse(map.hasBass(at: 100))
    }

    func testStaysInTimeOverALongTrack() {
        // Bass starts at exactly 600 s.
        let rate = 44_100.0
        let samples = (0..<Int(610 * rate)).map { i -> Float in
            i < Int(600 * rate) ? 0 : Float(0.5 * sin(2 * .pi * 60 * Double(i) / rate))
        }
        let buffer = TrackBuffer(channelCount: 1, frameCount: samples.count, sampleRate: rate)
        buffer.copyChannel(0, from: samples)
        let map = BassMap(buffer: buffer)
        XCTAssertFalse(map.hasBass(at: 599))
        XCTAssertTrue(map.hasBass(at: 601))
    }

    func testSilentAndEmptyTracksHaveNoBass() {
        XCTAssertFalse(BassMap(buffer: TrackBuffer(channelCount: 2, frameCount: 44_100, sampleRate: 44_100)).hasBass(at: 0.5))
        XCTAssertTrue(BassMap(buffer: TrackBuffer(channelCount: 2, frameCount: 0, sampleRate: 44_100)).flags.isEmpty)
    }
}

/// Real decks and coach, driven by a pretend clock with no audio running.
@MainActor
final class CoachModelTests: XCTestCase {
    private var deckA: DeckViewModel!
    private var deckB: DeckViewModel!
    private var mixer: MixerViewModel!
    private var coach: CoachModel!
    private var defaults: UserDefaults!
    private var clock = 0.0
    private var track: URL!
    private let suite = "coach-tests"

    override func setUp() async throws {
        track = FileManager.default.temporaryDirectory.appendingPathComponent("coach_\(UUID().uuidString).wav")
        try DemoLoopGenerator.writeFourOnFloor(to: track, bpm: 124, bars: 32)
        defaults = UserDefaults(suiteName: suite)
        defaults.removePersistentDomain(forName: suite)
        deckA = DeckViewModel(id: "A", deck: Deck())
        deckB = DeckViewModel(id: "B", deck: Deck())
        mixer = MixerViewModel(deckA: deckA, deckB: deckB)
        coach = CoachModel(deckA: deckA, deckB: deckB, mixer: mixer, defaults: defaults,
                           trustedBeatgrid: { _ in nil })
        clock = 0
        for deck in [deckA!, deckB!] {
            deck.load(url: track)
            let deadline = Date().addingTimeInterval(20)
            while deck.bassMap == nil {
                guard Date() < deadline else { return XCTFail("load timed out") }
                try await Task.sleep(for: .milliseconds(20))
            }
        }
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: track)
        defaults.removePersistentDomain(forName: suite)
    }

    private func run(seconds: Double) {
        for _ in 0..<Int(seconds / 0.05) {
            clock += 0.05
            for deck in [deckA!, deckB!] where deck.isPlaying {
                deck.seek(toSeconds: deck.playheadSeconds + 0.05 * rate(forTempoPercent: deck.tempoPercent))
            }
            coach.tick(time: clock)
        }
    }

    /// Both basslines up for 12 s.
    private func mixBadly() {
        deckB.seek(toSeconds: 2)
        deckA.togglePlay()
        run(seconds: 6)
        deckA.eqHigh = -3
        deckB.togglePlay()
        run(seconds: 12)
        deckA.pause()
        run(seconds: 5)
    }

    func testABadMixShowsACardAndTryAgainPutsEverythingBack() throws {
        mixBadly()
        XCTAssertEqual(coach.card?.review.fix?.problem, "Both basslines were up for 12 seconds.")
        XCTAssertTrue(coach.canRetry)

        mixer.crossfader = 1
        coach.retry()
        XCTAssertNil(coach.card)
        XCTAssertEqual(mixer.crossfader, 0.5)
        XCTAssertEqual(deckA.playheadSeconds, 2, accuracy: 0.11)
        XCTAssertEqual(deckB.playheadSeconds, 2, accuracy: 0.001)
        XCTAssertTrue(deckA.isPlaying)
        XCTAssertFalse(deckB.isPlaying)
        XCTAssertEqual(deckA.eqHigh, 0)
    }

    /// Mixes a 128 BPM track into a 124 BPM one with its kicks `offset` seconds ahead,
    /// placed by where the kicks really are, then judged through real beat detection.
    private func reviewOfDetectedBeats(offset: Double) async throws -> TransitionReview? {
        let faster = FileManager.default.temporaryDirectory.appendingPathComponent("coach_\(UUID().uuidString).wav")
        try DemoLoopGenerator.writeFourOnFloor(to: faster, bpm: 128, bars: 32)
        defer { try? FileManager.default.removeItem(at: faster) }
        deckB.load(url: faster)
        let deadline = Date().addingTimeInterval(30)
        while deckB.loadState != .loaded || deckB.bassMap == nil || !deckA.beatgridDetected || !deckB.beatgridDetected {
            guard Date() < deadline else { XCTFail("analysis timed out"); return nil }
            try await Task.sleep(for: .milliseconds(20))
        }
        coach = CoachModel(deckA: deckA, deckB: deckB, mixer: mixer, defaults: defaults)
        deckB.tempoPercent = (124.0 / 128 - 1) * 100
        deckB.eqLow = -24
        deckA.togglePlay()
        run(seconds: 6)
        let beatsPlayed = deckA.playheadSeconds * 124 / 60
        deckB.seek(toSeconds: (beatsPlayed + offset * 124 / 60) * 60 / 128)
        deckB.togglePlay()
        run(seconds: 12)
        deckA.pause()
        run(seconds: 5)
        return coach.card?.review
    }

    func testDetectedBeatsThatLineUpArePraised() async throws {
        let review = try await reviewOfDetectedBeats(offset: 0)
        XCTAssertEqual(review?.praise, "Your beats stayed tight together.")
        XCTAssertNil(review?.fix)
    }

    func testDetectedBeatsThatClashAreTheThingToFix() async throws {
        let fix = try await reviewOfDetectedBeats(offset: 0.08)?.fix
        XCTAssertEqual(fix?.advice, "Deck B ran ahead. Hold its − button until the kicks land together.")
    }

    func testCardGoesAwayWhenTheNextMixStarts() {
        mixBadly()
        XCTAssertNotNil(coach.card)
        deckA.togglePlay()
        run(seconds: 0.5)
        XCTAssertNil(coach.card)
    }

    func testLoadingANewTrackWithdrawsTryAgainButKeepsTheFeedback() {
        mixBadly()
        deckA.load(url: track)
        run(seconds: 0.2)
        XCTAssertNotNil(coach.card)
        XCTAssertFalse(coach.canRetry)
    }

    func testTurnedOffItStaysSilentAndRemembersThat() {
        coach.isEnabled = false
        mixBadly()
        XCTAssertNil(coach.card)
        XCTAssertFalse(CoachModel(deckA: deckA, deckB: deckB, mixer: mixer, defaults: defaults).isEnabled)
    }
}
