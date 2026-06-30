import Foundation

/// Decoded audio held as raw per-channel float buffers. Read-only on the audio thread.
final class TrackBuffer: @unchecked Sendable {
    let channelCount: Int
    let frameCount: Int
    let sampleRate: Double
    private let channels: [UnsafeMutablePointer<Float>]

    init(channelCount: Int, frameCount: Int, sampleRate: Double) {
        self.channelCount = channelCount
        self.frameCount = frameCount
        self.sampleRate = sampleRate
        self.channels = (0..<channelCount).map { _ in
            let p = UnsafeMutablePointer<Float>.allocate(capacity: max(1, frameCount))
            p.initialize(repeating: 0, count: max(1, frameCount))
            return p
        }
    }

    deinit { for p in channels { p.deinitialize(count: max(1, frameCount)); p.deallocate() } }

    func copyChannel(_ index: Int, from samples: [Float]) {
        precondition(samples.count <= frameCount)
        channels[index].update(from: samples, count: samples.count)
    }

    func channelPointer(_ index: Int) -> UnsafePointer<Float> {
        UnsafePointer(channels[min(index, channelCount - 1)])
    }

    var durationSeconds: Double { Double(frameCount) / sampleRate }

    /// Average of all channels (used for waveform binning).
    func monoMix() -> [Float] {
        var out = [Float](repeating: 0, count: frameCount)
        for c in 0..<channelCount {
            let p = channels[c]
            for i in 0..<frameCount { out[i] += p[i] }
        }
        let inv = Float(1) / Float(channelCount)
        for i in 0..<frameCount { out[i] *= inv }
        return out
    }
}
