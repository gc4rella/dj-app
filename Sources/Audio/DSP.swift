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

/// Frames-per-bin for a target bins-per-second resolution.
func framesPerBin(binsPerSecond: Double, sampleRate: Double) -> Int {
    max(1, Int((sampleRate / binsPerSecond).rounded()))
}
