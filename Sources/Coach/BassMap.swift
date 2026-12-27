import Accelerate
import Foundation

/// Where in a track there is a kick or bassline, so that two raised LOW knobs over a
/// bass-free intro aren't called a clash.
struct BassMap: Equatable, Sendable {
    static let step = 0.1

    /// One flag per `step` seconds.
    var flags: [Bool]

    init(flags: [Bool]) { self.flags = flags }

    func hasBass(at seconds: Double) -> Bool {
        let index = Int(seconds / Self.step)
        return seconds >= 0 && index < flags.count && flags[index]
    }

    /// Reads the whole track; call off the main thread.
    init(buffer: TrackBuffer) {
        // A 128-tap average keeps roughly what is below 150 Hz at 44.1 kHz.
        let taps = max(1, Int(buffer.sampleRate / 344))
        let decimation = max(1, taps / 2)
        let lowCount = (buffer.frameCount - taps) / decimation
        guard buffer.sampleRate > 0, lowCount > 0 else { flags = []; return }
        let window = [Float](repeating: 1 / Float(taps), count: taps)
        var low = [Float](repeating: 0, count: lowCount)
        vDSP_desamp(buffer.channelPointer(0), vDSP_Stride(decimation), window, &low,
                    vDSP_Length(lowCount), vDSP_Length(taps))

        // Each boundary comes from its own time: a step isn't a whole number of values, and
        // rounding it once would put the flags seconds out by the end of a track.
        let perStep = Self.step * buffer.sampleRate / Double(decimation)
        let levels: [Float] = (0..<max(1, Int(Double(lowCount) / perStep))).map { index in
            let start = Int(Double(index) * perStep)
            let end = min(lowCount, max(start + 1, Int(Double(index + 1) * perStep)))
            var rms: Float = 0
            low.withUnsafeBufferPointer {
                vDSP_rmsqv($0.baseAddress! + start, 1, &rms, vDSP_Length(end - start))
            }
            return rms
        }
        // Judge against the track's own loud bass, with a floor for tracks that have none.
        let loud = levels.sorted()[levels.count * 9 / 10]
        let threshold = max(loud * 0.25, 0.01)
        // Bass between two kicks counts as present, so look a little to each side.
        let reach = 3
        flags = levels.indices.map { i in
            levels[max(0, i - reach)...min(levels.count - 1, i + reach)].contains { $0 > threshold }
        }
    }
}
