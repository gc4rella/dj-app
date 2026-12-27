import Foundation

/// One finished move from a deck to the other, with a little of what came before and after.
struct Transition: Equatable, Sendable {
    var samples: [MixSample]
    /// Indices of the first and last sample in which both decks were audible.
    var overlap: ClosedRange<Int>
    var incoming: DeckSide

    var outgoing: DeckSide { incoming.other }
    var duration: Double { samples[overlap.upperBound].time - samples[overlap.lowerBound].time }

    /// Where to put both decks to have another go: the outgoing track a few seconds
    /// before the mix, the incoming deck as the DJ had it ready at that moment.
    var retryPoint: MixSample {
        let ready = samples[max(0, overlap.lowerBound - 1)]
        var leadIn = ready.time - samples[0].time
        let incomingRate = rate(forTempoPercent: ready[incoming].tempoPercent)
        if ready[incoming].isPlaying {
            // Already running with its fader down: rewind it by the same amount, if it can.
            leadIn = min(leadIn, ready[incoming].position / incomingRate)
        }
        let startTime = ready.time - leadIn
        var point = ready
        point[outgoing] = (samples.first { $0.time >= startTime - 1e-6 } ?? ready)[outgoing]
        if ready[incoming].isPlaying { point[incoming].position -= leadIn * incomingRate }
        return point
    }
}

/// Watches the two decks and hands back each completed transition. It starts when the
/// second deck becomes audible and ends once only that deck has been heard for a while.
struct TransitionRecorder {
    /// Seconds kept from before the mix, and waited for after it.
    static let margin = 4.0
    /// Shorter overlaps are cuts, which this coach has nothing to say about.
    static let minimumOverlap = 2.0
    /// Both decks up for longer than this isn't a transition, and would grow without limit.
    static let maximumOverlap = 600.0
    /// A pause in sampling (app in the background) makes the recording meaningless.
    static let maximumGap = 1.0

    private var samples: [MixSample] = []
    /// The deck heard alone before the mix.
    private var solo: DeckSide?
    private var overlapStart: Int?
    private var overlapEnd = 0

    var isMixing: Bool { overlapStart != nil }

    mutating func reset() {
        samples = []
        solo = nil
        overlapStart = nil
        overlapEnd = 0
    }

    mutating func add(_ sample: MixSample) -> Transition? {
        if let last = samples.last {
            let gap = sample.time - last.time
            if gap <= 0 || gap > Self.maximumGap { reset() }
        }
        if let last = samples.last,
           last.a.loadID != sample.a.loadID || last.b.loadID != sample.b.loadID {
            // The outgoing deck is free once the new track plays alone, so loading the
            // next one there completes the transition early.
            let finished = finishedTransition()
            reset()
            if let finished { return finished }
        }
        return overlapStart == nil ? wait(sample) : follow(sample)
    }

    private mutating func wait(_ sample: MixSample) -> Transition? {
        switch sample.audible {
        case .none:
            reset()
        case .only(let side):
            if side != solo { samples = [] }
            solo = side
            samples.append(sample)
            samples.removeAll { $0.time < sample.time - Self.margin }
        case .both:
            // Without a deck that was playing first there is no telling who is coming in.
            guard solo != nil, !samples.isEmpty else { return nil }
            overlapStart = samples.count
            overlapEnd = samples.count
            samples.append(sample)
        }
        return nil
    }

    private mutating func follow(_ sample: MixSample) -> Transition? {
        samples.append(sample)
        if sample.audible == .both {
            overlapEnd = samples.count - 1
            if let start = overlapStart, sample.time - samples[start].time > Self.maximumOverlap { reset() }
            return nil
        }
        // Short gaps are part of the mix: a scratch, or a fader flicked down and up.
        guard sample.time - samples[overlapEnd].time >= Self.margin else { return nil }
        let finished = finishedTransition()
        reset()
        return finished
    }

    /// The recording so far as a transition, if the incoming deck took over from the outgoing one.
    private func finishedTransition() -> Transition? {
        guard let start = overlapStart, let solo, overlapEnd + 1 < samples.count,
              samples[overlapEnd + 1].audible == .only(solo.other),
              // Going back to the old track, even after a moment of the new one, isn't a handover.
              !samples[(overlapEnd + 1)...].contains(where: { $0.audible == .only(solo) }),
              samples[overlapEnd].time - samples[start].time >= Self.minimumOverlap else { return nil }
        return Transition(samples: samples, overlap: start...overlapEnd, incoming: solo.other)
    }
}
