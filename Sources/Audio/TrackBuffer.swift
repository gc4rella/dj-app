import Accelerate
import Foundation

/// Decoded audio held as raw per-channel float buffers.
/// Contract: fully written via `copyChannel`, `append` and `finishAppending` during
/// loading on one thread, then published to the audio thread and treated as read-only.
/// `@unchecked Sendable` relies on this write-once-then-read-only usage; do not write
/// after the buffer has been handed to a Deck. `monoMix` allocates and is NOT real-time
/// safe — call it off the audio thread (e.g. during waveform generation) only.
final class TrackBuffer: @unchecked Sendable {
    let channelCount: Int
    private(set) var frameCount: Int
    let sampleRate: Double
    private let channels: [UnsafeMutablePointer<Float>]
    private let capacity: Int
    private var appended = 0

    init(channelCount: Int, frameCount: Int, sampleRate: Double) {
        precondition(channelCount > 0, "channelCount must be > 0")
        precondition(frameCount >= 0, "frameCount must be >= 0")
        self.channelCount = channelCount
        self.frameCount = frameCount
        self.sampleRate = sampleRate
        let capacity = max(1, frameCount)
        self.capacity = capacity
        self.channels = (0..<channelCount).map { _ in
            let p = UnsafeMutablePointer<Float>.allocate(capacity: capacity)
            p.initialize(repeating: 0, count: capacity)
            return p
        }
    }

    deinit { for p in channels { p.deinitialize(count: capacity); p.deallocate() } }

    /// Add decoded audio after what is already there, one pointer per channel. Lets a
    /// file be decoded piece by piece. Frames beyond the buffer's size are dropped.
    func append(_ source: UnsafePointer<UnsafeMutablePointer<Float>>, frames: Int) {
        let count = min(frames, frameCount - appended)
        guard count > 0 else { return }
        for (c, p) in channels.enumerated() { (p + appended).update(from: source[c], count: count) }
        appended += count
    }

    /// Shorten the buffer to what was appended.
    func finishAppending() { frameCount = appended }

    func copyChannel(_ index: Int, from samples: [Float]) {
        precondition(index >= 0 && index < channelCount, "channel index out of range")
        precondition(samples.count <= frameCount)
        channels[index].update(from: samples, count: samples.count)
    }

    func channelPointer(_ index: Int) -> UnsafePointer<Float> {
        UnsafePointer(channels[max(0, min(index, channelCount - 1))])
    }

    var durationSeconds: Double { Double(frameCount) / sampleRate }

    /// Average of all channels over part of the track (used for waveform binning).
    func monoMix(_ range: Range<Int>) -> [Float] {
        precondition(range.lowerBound >= 0 && range.upperBound <= frameCount, "range out of bounds")
        var out = [Float](repeating: 0, count: range.count)
        var share = 1 / Float(channelCount)
        out.withUnsafeMutableBufferPointer { mix in
            guard let base = mix.baseAddress else { return }
            for p in channels {
                vDSP_vsma(p + range.lowerBound, 1, &share, base, 1, base, 1, vDSP_Length(range.count))
            }
        }
        return out
    }
}
