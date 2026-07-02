import Foundation

/// Min/max amplitude of one slice of audio, used to draw a waveform column.
struct WaveformBin: Equatable, Sendable {
    var min: Float
    var max: Float
}
