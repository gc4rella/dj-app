import Accelerate
import Foundation

/// Constant-tempo beat map for a track: BPM plus the time of beat 0 (a downbeat).
/// 4/4 assumed — downbeats are every 4th beat from beat 0.
struct Beatgrid: Equatable, Sendable {
    var bpm: Double
    /// Seconds from the start of the track to beat 0.
    var firstBeatOffset: Double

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
/// Method: per-hop energy → half-wave-rectified flux (onset envelope) →
/// autocorrelation over the 70–180 BPM lag range for a coarse tempo →
/// fine comb-filter scan for sub-BPM precision and the beat offset.
/// Tuned for the steady-tempo dance/pop material DJs mix; returns nil when
/// no clear periodicity exists (speech, ambient) so callers can fall back.
enum BeatAnalyzer {
    static let bpmRange = 70.0...180.0

    /// Analyze up to the first `maxSeconds` of the buffer. Pure and thread-safe
    /// (TrackBuffer is read-only after decode); call off the main thread.
    static func analyze(buffer: TrackBuffer, maxSeconds: Double = 60) -> Beatgrid? {
        let sr = buffer.sampleRate
        let frames = min(buffer.frameCount, Int(maxSeconds * sr))
        guard sr > 0, frames >= Int(4 * sr) else { return nil }   // need ≥ 4 s

        let hop = 256
        let hopRate = sr / Double(hop)
        let hopCount = frames / hop
        let samples = buffer.channelPointer(0)

        // Onset envelope: mean-square energy per hop, then rectified difference.
        var energy = [Float](repeating: 0, count: hopCount)
        for i in 0..<hopCount {
            vDSP_measqv(samples + i * hop, 1, &energy[i], vDSP_Length(hop))
        }
        var flux = [Float](repeating: 0, count: hopCount)
        for i in 1..<hopCount { flux[i] = max(0, energy[i] - energy[i - 1]) }

        // Coarse tempo: autocorrelation of the mean-centered envelope.
        var mean: Float = 0
        vDSP_meanv(flux, 1, &mean, vDSP_Length(hopCount))
        guard mean > 0 else { return nil }                        // silence
        var centered = [Float](repeating: 0, count: hopCount)
        var negMean = -mean
        vDSP_vsadd(flux, 1, &negMean, &centered, 1, vDSP_Length(hopCount))

        let minLag = Int((60 / bpmRange.upperBound) * hopRate)
        let maxLag = Int((60 / bpmRange.lowerBound) * hopRate)
        guard minLag >= 1, maxLag < hopCount / 2 else { return nil }
        var bestLag = 0
        var bestScore = -Float.infinity
        centered.withUnsafeBufferPointer { buf in
            let base = buf.baseAddress!
            for lag in minLag...maxLag {
                var s: Float = 0
                vDSP_dotpr(base, 1, base + lag, 1, &s, vDSP_Length(hopCount - lag))
                s /= Float(hopCount - lag)
                if s > bestScore { bestScore = s; bestLag = lag }
            }
        }
        guard bestLag > 0, bestScore > 0 else { return nil }
        let coarseBPM = 60 * hopRate / Double(bestLag)

        // Fine scan around the coarse tempo (and its octaves that land in range):
        // maximize the comb sum of the raw flux; the winning offset is the beat.
        var candidates = [coarseBPM]
        for octave in [coarseBPM / 2, coarseBPM * 2] where bpmRange.contains(octave) {
            candidates.append(octave)
        }
        var best: (bpm: Double, offsetHops: Int, score: Float)?
        for candidate in candidates {
            var bpm = max(bpmRange.lowerBound, candidate - 2)
            while bpm <= min(bpmRange.upperBound, candidate + 2) {
                let period = 60 * hopRate / bpm
                let (score, offset) = combScore(flux: flux, period: period)
                if best == nil || score > best!.score {
                    best = (bpm, offset, score)
                }
                bpm += 0.05
            }
        }
        guard let found = best, found.score > 0 else { return nil }
        return Beatgrid(bpm: found.bpm,
                        firstBeatOffset: Double(found.offsetHops) * Double(hop) / sr)
    }

    /// Mean flux sampled every `period` hops, maximized over the starting offset.
    private static func combScore(flux: [Float], period: Double) -> (score: Float, offsetHops: Int) {
        let offsets = max(1, Int(period))
        var bestScore: Float = -1
        var bestOffset = 0
        for offset in 0..<offsets {
            var sum: Float = 0
            var count = 0
            var pos = Double(offset)
            while true {
                let i = Int(pos.rounded())
                guard i < flux.count else { break }
                sum += flux[i]
                count += 1
                pos += period
            }
            guard count > 0 else { continue }
            let score = sum / Float(count)
            if score > bestScore { bestScore = score; bestOffset = offset }
        }
        return (bestScore, bestOffset)
    }
}
