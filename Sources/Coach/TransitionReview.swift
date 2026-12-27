import Foundation

/// The coach's verdict: at most one thing done well and at most one thing to change.
struct TransitionReview: Equatable, Sendable {
    struct Fix: Equatable, Sendable {
        var problem: String
        var advice: String
    }

    var praise: String?
    var fix: Fix?
}

/// What the coach knows about a track. Nil means unknown, and the checks that need it are skipped.
struct TrackFacts: Sendable {
    var beatgrid: Beatgrid?
    /// The DJ marked where this track's bars start; otherwise the grid's bars are a guess.
    var barStartConfirmed = false
    var bassMap: BassMap?
}

/// Scores a transition. Every sentence states something that was measured; a check
/// that lacks the data for that stays quiet.
struct TransitionScorer {
    /// Bass from both tracks for longer than this is a clash rather than a swap.
    static let bassClashSeconds = 4.0
    static let loudnessChange = 4.0
    static let loudnessDip = 6.0
    /// Beats within `tightBeats` sound like one; from `looseBeats` they gallop. The gap
    /// between allows for detected beatgrids being several milliseconds out themselves.
    static let tightBeats = 0.020
    static let looseBeats = 0.040
    /// Tempos further apart than this (1%) can't stay together for more than a few beats.
    static let tempoMismatch = 0.01
    private static let window = 2.0

    let transition: Transition
    let outgoing: TrackFacts
    let incoming: TrackFacts

    private enum Result {
        case good(String)
        /// Severity runs from 0 to 1 and is comparable between checks.
        case bad(severity: Double, TransitionReview.Fix)
    }

    /// Nil when no check had anything to go on.
    func review() -> TransitionReview? {
        // The first good result is the praise, so the hardest things to get right come first.
        let results = [bars(), beats(), bass(), volume()].compactMap { $0 }
        guard !results.isEmpty else { return nil }
        var review = TransitionReview()
        var worst = -1.0
        for result in results {
            switch result {
            case .good(let text):
                if review.praise == nil { review.praise = text }
            case .bad(let severity, let fix):
                if severity > worst { worst = severity; review.fix = fix }
            }
        }
        return review
    }

    private var overlap: ArraySlice<MixSample> { transition.samples[transition.overlap] }
    private var newDeck: String { transition.incoming.name }
    private var oldDeck: String { transition.outgoing.name }

    // MARK: - Bass

    private func bass() -> Result? {
        guard let oldMap = outgoing.bassMap, let newMap = incoming.bassMap else { return nil }
        var clash = 0.0
        var couldClash = 0.0
        for (now, next) in zip(overlap, overlap.dropFirst()) {
            let old = now[transition.outgoing], new = now[transition.incoming]
            guard old.isAudible, new.isAudible,
                  oldMap.hasBass(at: old.position), newMap.hasBass(at: new.position) else { continue }
            couldClash += next.time - now.time
            if old.isBassUp, new.isBassUp { clash += next.time - now.time }
        }
        if clash > Self.bassClashSeconds {
            return .bad(severity: min(1, 0.3 + clash / 24), .init(
                problem: "Both basslines were up for \(length(clash)).",
                advice: "Bring \(newDeck) in with its LOW knob down, then turn \(oldDeck)'s LOW down as you turn \(newDeck)'s up."))
        }
        // No credit when the tracks never had bass at the same time.
        guard couldClash > Self.bassClashSeconds else { return nil }
        return .good("You kept the two basslines apart.")
    }

    // MARK: - Volume

    private func volume() -> Result? {
        let samples = transition.samples
        let range = transition.overlap
        guard let before = decibels(samples[..<range.lowerBound]),
              let after = decibels(samples[(range.upperBound + 1)...]) else { return nil }
        let during = windows().compactMap { decibels($0) }
        guard let loudest = during.max(), let quietest = during.min() else { return nil }

        let rise = loudest - max(before, after)
        let dip = min(before, after) - quietest
        let step = after - before
        var problems: [(severity: Double, fix: TransitionReview.Fix)] = []
        if rise > Self.loudnessChange {
            problems.append((0.3 + rise / 20, .init(
                problem: "The mix got \(whole(rise)) dB louder while both tracks were up.",
                advice: "Ease \(oldDeck) down as you bring \(newDeck) up.")))
        }
        if dip > Self.loudnessDip {
            problems.append((0.2 + dip / 30, .init(
                problem: "The sound dropped by \(whole(dip)) dB during the mix.",
                advice: "Bring \(newDeck) up a little earlier, before you take \(oldDeck) down.")))
        }
        if abs(step) > Self.loudnessChange {
            problems.append((0.1 + abs(step) / 20, .init(
                problem: "The new track ended up \(whole(abs(step))) dB \(step > 0 ? "louder" : "quieter") than the old one.",
                advice: "Match the two level meters before you mix, using \(newDeck)'s volume fader.")))
        }
        if let worst = problems.max(by: { $0.severity < $1.severity }) {
            return .bad(severity: min(1, worst.severity), worst.fix)
        }
        return .good("The volume stayed even all the way through.")
    }

    /// Average output level, or nil for too little sound to judge.
    private func decibels(_ samples: ArraySlice<MixSample>) -> Double? {
        guard let first = samples.first, let last = samples.last, last.time - first.time >= 1 else { return nil }
        let power = samples.reduce(0) { $0 + $1.outputPower } / Double(samples.count)
        return power > 1e-7 ? 10 * log10(power) : nil
    }

    // MARK: - Beats and bars

    /// Both grids counted at the same speed, with the tempos the DJ started the mix at.
    private var matchedGrids: (old: Beatgrid, new: Beatgrid, oldTempo: Double, newTempo: Double)? {
        guard var oldGrid = outgoing.beatgrid, var newGrid = incoming.beatgrid else { return nil }
        let start = overlap.first!
        func tempo(_ grid: Beatgrid, _ side: DeckSide) -> Double {
            grid.bpm * rate(forTempoPercent: start[side].tempoPercent)
        }
        // A track mixed at half or double time still has beats to line up.
        let ratio = tempo(newGrid, transition.incoming) / tempo(oldGrid, transition.outgoing)
        if ratio < 0.7 { newGrid.bpm *= 2 } else if ratio > 1.4 { oldGrid.bpm *= 2 }
        return (oldGrid, newGrid, tempo(oldGrid, transition.outgoing), tempo(newGrid, transition.incoming))
    }

    private func beats() -> Result? {
        guard let grids = matchedGrids else { return nil }
        if abs(grids.newTempo / grids.oldTempo - 1) > Self.tempoMismatch {
            return .bad(severity: 1, .init(
                problem: String(format: "The tracks were at different speeds: %.1f and %.1f BPM.",
                                grids.oldTempo, grids.newTempo),
                advice: "Match \(newDeck) to \(oldDeck) with SYNC or the tempo fader before you bring it in."))
        }

        let offsets = windows().compactMap { beatOffset(in: $0, old: grids.old, new: grids.new) }
        guard let first = offsets.first, let worst = offsets.max(by: { abs($0) < abs($1) }) else { return nil }
        let milliseconds = "about \(Int((abs(worst) * 1000).rounded())) ms"
        if abs(worst) <= Self.tightBeats {
            return .good("Your beats stayed tight together.")
        }
        guard abs(worst) >= Self.looseBeats else { return nil }
        let severity = min(1, 0.4 + abs(worst) / 0.2)
        if abs(first) <= Self.tightBeats {
            return .bad(severity: severity, .init(
                problem: "Your beats drifted \(milliseconds) apart.",
                advice: "The tempos didn't quite match. Set them with SYNC or the tempo fader, then correct small drifts with + and −."))
        }
        return .bad(severity: severity, .init(
            problem: "Your beats were \(milliseconds) apart.",
            advice: worst > 0
                ? "\(newDeck.capitalizedFirst) ran ahead. Hold its − button until the kicks land together."
                : "\(newDeck.capitalizedFirst) ran behind. Hold its + button until the kicks land together."))
    }

    /// Whether the two tracks' bars start together. Needs both bar starts from the DJ.
    private func bars() -> Result? {
        guard outgoing.barStartConfirmed, incoming.barStartConfirmed, let grids = matchedGrids,
              abs(grids.newTempo / grids.oldTempo - 1) <= Self.tempoMismatch else { return nil }
        let offsets = windows().compactMap { barOffset(in: $0, old: grids.old, new: grids.new) }
        // Beats too far apart to count, or a jump partway through: no single answer to give.
        guard let offset = offsets.first, offsets.count == windows().count,
              offsets.allSatisfy({ $0 == offset }) else { return nil }
        let problem: String
        switch offset {
        case 0: return .good("You brought \(newDeck) in right on the bar.")
        case 1: problem = "\(newDeck.capitalizedFirst) came in a beat early."
        case 3: problem = "\(newDeck.capitalizedFirst) came in a beat late."
        default: problem = "\(newDeck.capitalizedFirst) came in two beats off the bar."
        }
        return .bad(severity: 0.6, .init(
            problem: problem,
            advice: "Count \(oldDeck)'s bar, 1 to 4, and start \(newDeck) from its own first beat on the 1."))
    }

    /// Whole beats (0 to 3) the incoming track's bar is ahead, or nil if the beats don't line up.
    private func barOffset(in samples: ArraySlice<MixSample>, old: Beatgrid, new: Beatgrid) -> Int? {
        func beat(_ grid: Beatgrid, _ seconds: Double) -> Double {
            (seconds - grid.firstBeatOffset) / grid.secondsPerBeat
        }
        let differences = samples.filter { $0.audible == .both }.map {
            beat(new, $0[transition.incoming].position) - beat(old, $0[transition.outgoing].position)
        }.sorted()
        guard differences.count >= 5 else { return nil }
        let median = differences[differences.count / 2]
        guard abs(wrapped(median)) < 0.25 else { return nil }
        return ((Int(median.rounded()) % 4) + 4) % 4
    }

    /// Seconds the incoming beat lands ahead (+) or behind (−) the outgoing one. The median
    /// evens out reading the two playheads a moment apart.
    private func beatOffset(in samples: ArraySlice<MixSample>, old: Beatgrid, new: Beatgrid) -> Double? {
        let together = samples.filter { $0.audible == .both }
        guard together.count >= 5 else { return nil }
        let phases = together.map {
            new.beatPhase(at: $0[transition.incoming].position) - old.beatPhase(at: $0[transition.outgoing].position)
        }
        // Measure around the first reading, so values either side of half a beat don't cancel out.
        let reference = phases[0]
        let deviations = phases.map { wrapped($0 - reference) }.sorted()
        let beat = old.secondsPerBeat / rate(forTempoPercent: together[0][transition.outgoing].tempoPercent)
        return wrapped(reference + deviations[deviations.count / 2]) * beat
    }

    private func wrapped(_ beats: Double) -> Double { beats - beats.rounded() }

    // MARK: - Helpers

    /// The overlap cut into consecutive two-second pieces; a short remainder is dropped.
    private func windows() -> [ArraySlice<MixSample>] {
        var result: [ArraySlice<MixSample>] = []
        var start = overlap.startIndex
        for i in overlap.indices where overlap[i].time - overlap[start].time >= Self.window - 1e-6 {
            result.append(overlap[start...i])
            start = i
        }
        return result
    }

    /// In bars when the tempo is known, otherwise in seconds.
    private func length(_ seconds: Double) -> String {
        if let grid = outgoing.beatgrid {
            let tempo = overlap.first![transition.outgoing].tempoPercent
            let bars = Int((seconds * rate(forTempoPercent: tempo) / (4 * grid.secondsPerBeat)).rounded())
            if bars >= 2 { return "\(bars) bars" }
        }
        return "\(whole(seconds)) seconds"
    }

    private func whole(_ value: Double) -> String { String(Int(value.rounded())) }
}

private extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
