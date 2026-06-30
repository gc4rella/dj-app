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
