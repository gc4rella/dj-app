import Foundation
import Accelerate

/// Linear-interpolated read of a single channel buffer at a fractional frame index.
/// Returns 0 when the index is out of `[0, frameCount-1]`.
@inline(__always)
func interpolatedSample(_ ptr: UnsafePointer<Float>, frameCount: Int, at index: Double) -> Float {
    if index < 0 || index > Double(frameCount - 1) { return 0 }
    let i0 = Int(index)
    let frac = Float(index - Double(i0))
    let s0 = ptr[i0]
    let i1 = i0 + 1
    let s1 = i1 < frameCount ? ptr[i1] : s0
    return s0 + (s1 - s0) * frac
}

/// Equal-power crossfade. x in [0,1]: 0 = full deck A, 1 = full deck B.
func crossfadeGains(_ x: Double) -> (a: Float, b: Float) {
    let clamped = min(max(x, 0), 1)
    let angle = clamped * (.pi / 2)
    return (a: Float(cos(angle)), b: Float(sin(angle)))
}

/// Tempo percent (e.g. +8) -> playback rate multiplier (1.08). Vinyl-style: pitch and tempo move together.
func rate(forTempoPercent percent: Double) -> Double {
    1.0 + percent / 100.0
}

/// Speed of the audio head on the next frame while the platter is being dragged.
/// A critically damped follower: it glides to the finger's target without overshooting,
/// so touch updates that arrive only 60 to 120 times a second still give continuous sound.
/// The 12 ms response is short enough to feel attached to the finger.
@inline(__always)
func scratchVelocity(_ velocity: Double, distanceFrames: Double) -> Double {
    let stiffness = 1 / (0.012 * EngineFormat.sampleRate)
    let next = velocity + stiffness * (stiffness * distanceFrames - 2 * velocity)
    return min(max(next, -12), 12)
}

/// Reduce a mono float buffer into min/max bins for waveform drawing.
func computeWaveformBins(_ ptr: UnsafePointer<Float>, frameCount: Int, framesPerBin: Int) -> [WaveformBin] {
    guard frameCount > 0, framesPerBin > 0 else { return [] }
    let binCount = (frameCount + framesPerBin - 1) / framesPerBin
    var bins = [WaveformBin]()
    bins.reserveCapacity(binCount)
    var start = 0
    while start < frameCount {
        let len = vDSP_Length(Swift.min(framesPerBin, frameCount - start))
        var minV: Float = 0
        var maxV: Float = 0
        vDSP_minv(ptr + start, 1, &minV, len)
        vDSP_maxv(ptr + start, 1, &maxV, len)
        bins.append(WaveformBin(min: minV, max: maxV))
        start += framesPerBin
    }
    return bins
}

/// Finds the band that stands out in each bin: bass below about 200 Hz, highs above about
/// 3 kHz. Each band is judged against its own average over the track, because music carries
/// far more energy in the bass and everything would otherwise count as low.
/// The track can arrive in pieces, so it never needs a second copy in memory.
struct BandAnalyzer {
    private let framesPerBin: Int
    private let bass: Float
    private let treble: Float
    // Two one-pole stages per split, for a slope steep enough to tell a kick from a voice.
    private var low1: Float = 0, low2: Float = 0, body1: Float = 0, body2: Float = 0
    private var energies = [SIMD3<Float>]()

    init(framesPerBin: Int, sampleRate: Double) {
        precondition(framesPerBin > 0, "framesPerBin must be > 0")
        func coefficient(_ hz: Double) -> Float { Float(1 - exp(-2 * .pi * hz / sampleRate)) }
        self.framesPerBin = framesPerBin
        bass = coefficient(200)
        treble = coefficient(3_000)
    }

    /// Every piece but the last must be a whole number of bins long.
    mutating func add(_ samples: UnsafeBufferPointer<Float>) {
        var start = 0
        while start < samples.count {
            let end = Swift.min(start + framesPerBin, samples.count)
            var sum = SIMD3<Float>()
            for i in start..<end {
                let x = samples[i]
                low1 += bass * (x - low1)
                low2 += bass * (low1 - low2)
                body1 += treble * (x - body1)
                body2 += treble * (body1 - body2)
                let bands = SIMD3(low2, body2 - low2, x - body2)
                sum += bands * bands
            }
            energies.append(sum / Float(end - start))
            start = end
        }
    }

    /// One band per bin of everything added so far.
    func dominantBands() -> [WaveformBand] {
        guard !energies.isEmpty else { return [] }
        let average = energies.reduce(SIMD3<Float>(), +) / Float(energies.count)
        let scale = SIMD3<Float>(repeating: 1) / (average + SIMD3(repeating: 1e-9))
        return energies.map { energy in
            let relative = energy * scale
            if relative.x >= relative.y, relative.x >= relative.z { return .low }
            return relative.y >= relative.z ? .mid : .high
        }
    }
}

/// Shrink a whole track to at most `columns` bins for the overview strip.
func overviewBins(_ bins: [WaveformBin], columns: Int) -> [WaveformBin] {
    guard columns > 0, bins.count > columns else { return bins }
    return (0..<columns).map { column in
        let slice = bins[(column * bins.count / columns)..<((column + 1) * bins.count / columns)]
        var counts = [0, 0, 0]
        for bin in slice { counts[Int(bin.band.rawValue)] += 1 }
        let band = WaveformBand.allCases.max { counts[Int($0.rawValue)] < counts[Int($1.rawValue)] }!
        return WaveformBin(min: slice.map(\.min).min()!, max: slice.map(\.max).max()!, band: band)
    }
}

/// Frames-per-bin for a target bins-per-second resolution.
func framesPerBin(binsPerSecond: Double, sampleRate: Double) -> Int {
    max(1, Int((sampleRate / binsPerSecond).rounded()))
}
