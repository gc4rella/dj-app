import Foundation

/// The part of the spectrum that stands out in a slice of audio, which sets its color.
enum WaveformBand: UInt8, CaseIterable, Sendable {
    case low, mid, high
}

/// Min/max amplitude of one slice of audio, used to draw a waveform column.
struct WaveformBin: Equatable, Sendable {
    var min: Float
    var max: Float
    var band: WaveformBand = .low
}
