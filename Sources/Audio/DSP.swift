import Foundation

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
