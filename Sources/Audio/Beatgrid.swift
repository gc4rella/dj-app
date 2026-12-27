import Accelerate
import Foundation

/// Constant-tempo beat map for a track: BPM plus the time of beat 0 (a downbeat).
/// 4/4 assumed — downbeats are every 4th beat from beat 0.
struct Beatgrid: Equatable, Sendable {
    var bpm: Double
    /// Seconds from the start of the track to beat 0.
    var firstBeatOffset: Double
    /// How strongly the audio repeats at this tempo, in [0, 1]. 0 when not measured,
    /// such as a tempo read from a filename.
    var confidence: Double = 0

    var secondsPerBeat: Double { 60 / bpm }

    /// Fractional position within the current beat, in [0, 1).
    func beatPhase(at seconds: Double) -> Double {
        let beats = (seconds - firstBeatOffset) / secondsPerBeat
        return beats - beats.rounded(.down)
    }

    /// Time of the beat closest to `seconds` (may be before the track start
    /// for positions ahead of beat 0).
    func nearestBeat(to seconds: Double) -> Double {
        firstBeatOffset + ((seconds - firstBeatOffset) / secondsPerBeat).rounded() * secondsPerBeat
    }

    /// The same beats, with bars counted from the beat nearest `seconds`.
    func startingBar(near seconds: Double) -> Beatgrid {
        var grid = self
        let bar = 4 * secondsPerBeat
        let intoBar = nearestBeat(to: seconds).truncatingRemainder(dividingBy: bar)
        grid.firstBeatOffset = intoBar < 0 ? intoBar + bar : intoBar
        return grid
    }

    /// All beat times inside `range`, flagged as downbeat every 4th beat.
    func beats(in range: ClosedRange<Double>) -> [(seconds: Double, isDownbeat: Bool)] {
        guard bpm > 0, secondsPerBeat > 0 else { return [] }
        let first = Int(((range.lowerBound - firstBeatOffset) / secondsPerBeat).rounded(.up))
        let last = Int(((range.upperBound - firstBeatOffset) / secondsPerBeat).rounded(.down))
        guard first <= last else { return [] }
        var result: [(seconds: Double, isDownbeat: Bool)] = []
        result.reserveCapacity(last - first + 1)
        for i in first...last {
            let seconds = firstBeatOffset + Double(i) * secondsPerBeat
            let isDownbeat = ((i % 4) + 4) % 4 == 0
            result.append((seconds: seconds, isDownbeat: isDownbeat))
        }
        return result
    }
}

/// Offline BPM + beat-phase detection from decoded PCM.
///
/// Method: per-hop energy → rectified flux (onset envelope) → autocorrelation.
/// Each tempo is scored by how well the envelope repeats after 1, 2, 4 and 8 of its
/// beats, weighted gently toward common DJ tempos, which separates the real beat from
/// its half, double and syncopated relatives. A comb scan over progressively longer
/// stretches of the track then pins the BPM tightly enough to hold over a full song.
/// Tuned for the steady-tempo dance/pop material DJs mix; returns nil when no clear
/// periodicity exists (speech, ambient) so callers can fall back.
enum BeatAnalyzer {
    static let bpmRange = 70.0...180.0
    static let minimumConfidence = 0.1

    private static let hop = 256
    /// Stretches used to refine the tempo, each allowing a finer BPM step.
    private static let refinementSeconds = [30.0, 120.0, 480.0]

    /// Pure and thread-safe (TrackBuffer is read-only after decode); call off the main thread.
    static func analyze(buffer: TrackBuffer) -> Beatgrid? {
        let sr = buffer.sampleRate
        guard sr > 0, buffer.frameCount >= Int(4 * sr) else { return nil }   // need ≥ 4 s
        let hopRate = sr / Double(hop)
        let longest = Int(refinementSeconds.last! * sr)
        let envelope = onsetEnvelope(buffer.channelPointer(0), frames: min(buffer.frameCount, longest))

        guard let coarse = coarseTempo(Array(envelope.prefix(Int(60 * hopRate))), hopRate: hopRate),
              coarse.confidence >= minimumConfidence else { return nil }

        var bpm = coarse.bpm
        var offset = 0
        var span = 1.0
        var step = 0.05
        for seconds in refinementSeconds {
            let length = Int(seconds * hopRate)
            // The first, shortest stretch is the busiest one the coarse estimate saw, so a
            // silent or beatless intro can't throw it off. Longer ones start at the top.
            let start = seconds == refinementSeconds[0]
                ? busiestStart(in: envelope, length: length, step: Int(10 * hopRate)) : 0
            let window = envelope[start...].prefix(length)
            window.withUnsafeBufferPointer { flux in
                var bestScore = -Float.infinity
                let center = bpm
                for i in 0...Int((2 * span / step).rounded()) {
                    let candidate = center - span + Double(i) * step
                    let result = combScore(flux: flux, period: 60 * hopRate / candidate)
                    if result.score > bestScore {
                        (bestScore, bpm, offset) = (result.score, candidate, result.offsetHops)
                    }
                }
            }
            if window.count == envelope.count { break }
            span = step * 1.5
            step /= 5
        }
        return Beatgrid(bpm: bpm, firstBeatOffset: Double(offset * hop) / sr,
                        confidence: min(coarse.confidence, 1))
    }

    /// Where, within the first minute, a stretch of `length` hops holds the most onsets.
    private static func busiestStart(in envelope: [Float], length: Int, step: Int) -> Int {
        guard envelope.count > length else { return 0 }
        let latest = min(envelope.count - length, 3 * step)
        return stride(from: 0, through: latest, by: step).max {
            envelope[$0..<($0 + length)].reduce(0, +) < envelope[$1..<($1 + length)].reduce(0, +)
        } ?? 0
    }

    /// Rise in energy per hop. The square root keeps a few loud hits from
    /// outweighing the steady pulse.
    private static func onsetEnvelope(_ samples: UnsafePointer<Float>, frames: Int) -> [Float] {
        let count = frames / hop
        var energy = [Float](repeating: 0, count: count)
        for i in 0..<count {
            vDSP_measqv(samples + i * hop, 1, &energy[i], vDSP_Length(hop))
        }
        var flux = [Float](repeating: 0, count: count)
        for i in 1..<count { flux[i] = max(0, energy[i] - energy[i - 1]).squareRoot() }
        return flux
    }

    private static func coarseTempo(_ flux: [Float], hopRate: Double) -> (bpm: Double, confidence: Double)? {
        let mean = flux.reduce(0, +) / Float(flux.count)
        guard mean > 0 else { return nil }                        // silence
        // Smooth over neighbouring hops so beats that fall between hops still line up.
        let centered = flux.indices.map { i in
            0.25 * (flux[max(0, i - 1)] - mean) + 0.5 * (flux[i] - mean)
                + 0.25 * (flux[min(flux.count - 1, i + 1)] - mean)
        }
        // Comparing against half the envelope at most keeps every lag well supported.
        let slowestBeat = 60 / bpmRange.lowerBound * hopRate
        let maxLag = min(Int(8 * slowestBeat) + 2, flux.count / 2)
        guard Double(maxLag) > slowestBeat + 1 else { return nil }
        var correlation = [Double](repeating: 0, count: maxLag + 1)
        centered.withUnsafeBufferPointer { buf in
            let base = buf.baseAddress!
            for lag in 0...maxLag {
                var sum: Float = 0
                vDSP_dotpr(base, 1, base + lag, 1, &sum, vDSP_Length(buf.count - lag))
                correlation[lag] = Double(sum) / Double(buf.count - lag)
            }
        }
        guard correlation[0] > 0 else { return nil }

        var best: (bpm: Double, confidence: Double, weighted: Double)?
        for bpm in stride(from: bpmRange.lowerBound, through: bpmRange.upperBound, by: 0.25) {
            let beat = 60 / bpm * hopRate
            var sum = 0.0
            var weights = 0.0
            for (beats, weight) in [(1.0, 1.0), (2, 1), (4, 1), (8, 0.5)] {
                // Tested on the slowest tempo, so every tempo is scored on the same terms.
                guard beats * slowestBeat < Double(maxLag) else { continue }
                let lag = Int(beats * beat)
                let fraction = beats * beat - Double(lag)
                sum += weight * (correlation[lag] * (1 - fraction) + correlation[lag + 1] * fraction)
                weights += weight
            }
            let confidence = sum / weights / correlation[0]
            let octavesFromTypical = log2(bpm / 125) / 0.7
            let weighted = confidence * exp(-0.5 * octavesFromTypical * octavesFromTypical)
            if weighted > best?.weighted ?? 0 { best = (bpm, confidence, weighted) }
        }
        return best.map { ($0.bpm, $0.confidence) }
    }

    /// Mean flux sampled every `period` hops, maximized over the starting offset.
    private static func combScore(flux: UnsafeBufferPointer<Float>,
                                  period: Double) -> (score: Float, offsetHops: Int) {
        let offsets = max(1, Int(period))
        // The same number of beats for every offset, so scores are comparable.
        let beats = max(1, Int(Double(flux.count - offsets) / period))
        var bestScore: Float = -1
        var bestOffset = 0
        for offset in 0..<offsets {
            var sum: Float = 0
            for beat in 0..<beats {
                let i = Int((Double(offset) + Double(beat) * period).rounded())
                if i < flux.count { sum += flux[i] }
            }
            let score = sum / Float(beats)
            if score > bestScore { bestScore = score; bestOffset = offset }
        }
        return (bestScore, bestOffset)
    }
}
