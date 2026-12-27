import Foundation

/// A repeating span in frames, packed into one word so it can be published to the
/// audio thread atomically. 32 bits per edge covers more than 24 hours at 44.1 kHz.
struct LoopRegion: Equatable, Sendable {
    let start: Int
    let end: Int

    init?(start: Int, end: Int) {
        guard start >= 0, end > start, end <= Int(UInt32.max) else { return nil }
        self.start = start
        self.end = end
    }

    /// Nil for 0, the "no loop" value.
    @inline(__always)
    init?(bits: UInt) {
        self.init(start: Int(bits >> 32), end: Int(bits & 0xFFFF_FFFF))
    }

    var bits: UInt { UInt(start) << 32 | UInt(end) }

    /// Fold a playhead that reached the end back into the loop. Positions before
    /// the loop are left alone, so playback can run into it.
    @inline(__always)
    func wrap(_ position: Double) -> Double {
        guard position >= Double(end) else { return position }
        let length = Double(end - start)
        return Double(start) + (position - Double(start)).truncatingRemainder(dividingBy: length)
    }
}

extension Beatgrid {
    /// A loop of `beats` beats starting on the grid line nearest `seconds`. Loops
    /// shorter than a beat snap to their own length. Never starts before the track.
    func loop(beats: Double, near seconds: Double) -> Range<Double> {
        let step = min(beats, 1) * secondsPerBeat
        var line = ((seconds - firstBeatOffset) / step).rounded()
        if firstBeatOffset + line * step < 0 { line = (-firstBeatOffset / step).rounded(.up) }
        let start = max(0, firstBeatOffset + line * step)
        return start..<(start + beats * secondsPerBeat)
    }
}
