import Foundation

/// Listens to both decks and, after each transition, offers one short piece of feedback.
@MainActor
final class CoachModel: ObservableObject {
    struct Card: Identifiable, Equatable {
        let id = UUID()
        var review: TransitionReview
        var transition: Transition
    }

    @Published private(set) var card: Card?
    /// The tracks from the reviewed transition are still on the decks.
    @Published private(set) var canRetry = false
    @Published var isEnabled: Bool {
        didSet {
            defaults.set(isEnabled, forKey: Self.enabledKey)
            recorder.reset()
            card = nil
        }
    }

    private static let enabledKey = "coach.enabled"
    private static let sampleInterval = 0.05

    private let deckA: DeckViewModel
    private let deckB: DeckViewModel
    private let mixer: MixerViewModel
    private let defaults: UserDefaults
    private let trustedBeatgrid: @MainActor (DeckViewModel) -> Beatgrid?
    private var recorder = TransitionRecorder()
    private var lastSampleTime = -Double.infinity
    /// What was known about each deck's track at the last sample. Kept because the
    /// outgoing deck may already hold its next track when a transition is reviewed.
    private var facts: [DeckSide: (loadID: Int, track: TrackFacts)] = [:]

    /// Clear dance beats measure 0.5 to 0.9. Telling someone their good mix was off is
    /// worse than silence, so tracks with a vaguer beat get no beat feedback.
    static let minimumBeatConfidence = 0.4

    /// The deck's beatgrid, if it is reliable enough to judge a DJ by. A tempo read from
    /// a filename has no confidence, so it never qualifies.
    static func confidentBeatgrid(_ deck: DeckViewModel) -> Beatgrid? {
        deck.beatgrid.flatMap { $0.confidence >= minimumBeatConfidence ? $0 : nil }
    }

    init(deckA: DeckViewModel, deckB: DeckViewModel, mixer: MixerViewModel,
         defaults: UserDefaults = .standard,
         trustedBeatgrid: @escaping @MainActor (DeckViewModel) -> Beatgrid? = CoachModel.confidentBeatgrid) {
        self.deckA = deckA
        self.deckB = deckB
        self.mixer = mixer
        self.defaults = defaults
        self.trustedBeatgrid = trustedBeatgrid
        isEnabled = defaults.object(forKey: Self.enabledKey) as? Bool ?? true
    }

    /// Call from the display ticker; samples at 20 Hz however often that is.
    func tick(time: Double = ProcessInfo.processInfo.systemUptime) {
        guard isEnabled, time - lastSampleTime >= Self.sampleInterval - 0.002 else { return }
        lastSampleTime = time
        record(currentSample(time: time))
    }

    func dismiss() { card = nil }

    private func tracksAreStillLoaded() -> Bool {
        guard let last = card?.transition.samples.last else { return false }
        return last.a.loadID == deckA.trackGeneration && last.b.loadID == deckB.trackGeneration
            && deckA.loadState == .loaded && deckB.loadState == .loaded
    }

    /// Put both decks and the mixer back to just before the transition, and play.
    func retry() {
        guard tracksAreStillLoaded(), let point = card?.transition.retryPoint else { return }
        card = nil
        recorder.reset()
        deckA.restore(point.a)
        deckB.restore(point.b)
        mixer.crossfader = point.crossfader
        // Started together, so decks that were beatmatched stay that way.
        if point.a.isPlaying { deckA.togglePlay() }
        if point.b.isPlaying { deckB.togglePlay() }
    }

    private func currentSample(time: Double) -> MixSample {
        let gains = crossfadeGains(mixer.crossfader)
        return MixSample(time: time, crossfader: mixer.crossfader,
                         a: deckA.sample(crossfaderGain: Double(gains.a)),
                         b: deckB.sample(crossfaderGain: Double(gains.b)))
    }

    private func record(_ sample: MixSample) {
        let finished = recorder.add(sample)
        if let finished {
            let review = TransitionScorer(transition: finished,
                                          outgoing: facts(finished.outgoing, in: finished),
                                          incoming: facts(finished.incoming, in: finished)).review()
            card = review.map { Card(review: $0, transition: finished) }
        } else if card != nil, recorder.isMixing {
            card = nil   // never talk over a mix
        }
        let retryable = tracksAreStillLoaded()
        if canRetry != retryable { canRetry = retryable }

        for (side, deck) in [(DeckSide.a, deckA), (.b, deckB)] {
            facts[side] = (deck.trackGeneration, TrackFacts(
                beatgrid: trustedBeatgrid(deck), barStartConfirmed: deck.barStartConfirmed, bassMap: deck.bassMap))
        }
    }

    private func facts(_ side: DeckSide, in transition: Transition) -> TrackFacts {
        guard let known = facts[side], known.loadID == transition.samples.last?[side].loadID else {
            return TrackFacts()
        }
        return known.track
    }
}
