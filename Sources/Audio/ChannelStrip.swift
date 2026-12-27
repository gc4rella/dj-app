import Foundation

/// Cutoffs for a one-knob DJ filter. Left of center sweeps a low-pass down, right
/// of center sweeps a high-pass up; a small dead zone at the center is fully off.
struct FilterSetting: Equatable, Sendable {
    static let lowPassRange = 120.0...20_000.0
    static let highPassRange = 20.0...8_000.0
    static let deadZone = 0.03

    var lowPassHz: Double?
    var highPassHz: Double?

    init(position: Double) {
        let amount = min(abs(position), 1)
        guard amount > Self.deadZone else { return }
        let sweep = (amount - Self.deadZone) / (1 - Self.deadZone)
        // Exponential, so equal knob travel covers equal musical intervals.
        if position < 0 {
            let range = Self.lowPassRange
            lowPassHz = range.upperBound * pow(range.lowerBound / range.upperBound, sweep)
        } else {
            let range = Self.highPassRange
            highPassHz = range.lowerBound * pow(range.upperBound / range.lowerBound, sweep)
        }
    }
}

/// Linear peak -> 0...1 meter height, over a 48 dB scale ending at full scale.
func meterFraction(_ peak: Double) -> Double {
    guard peak > 0 else { return 0 }
    return min(max(1 + 20 * log10(peak) / 48, 0), 1)
}

/// One 60 Hz meter tick: rise at once, fall gradually, and settle at exactly zero.
func meterStep(from level: Double, measured: Double) -> Double {
    let next = max(measured, level * 0.92)
    return next < 0.001 ? 0 : next
}
