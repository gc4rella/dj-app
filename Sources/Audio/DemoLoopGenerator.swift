import AVFAudio
import Foundation

/// Synthesizes simple royalty-free loops so the app is mixable with no copyrighted audio.
enum DemoLoopGenerator {
    /// A four-on-the-floor kick + offbeat hat loop, written as a 44.1k/16-bit stereo WAV.
    static func writeFourOnFloor(to url: URL, bpm: Double, bars: Int) throws {
        let sr = 44_100.0
        let beats = bars * 4
        let secondsPerBeat = 60.0 / bpm
        let totalFrames = Int(secondsPerBeat * Double(beats) * sr)
        var mono = [Float](repeating: 0, count: totalFrames)

        // Kick on every beat: short pitch-dropping sine with fast decay.
        for b in 0..<beats {
            let start = Int(Double(b) * secondsPerBeat * sr)
            let len = Int(0.18 * sr)
            for i in 0..<len where start + i < totalFrames {
                let t = Double(i) / sr
                let env = exp(-t * 30)
                let freq = 120.0 * exp(-t * 12) + 45
                mono[start + i] += Float(sin(2 * .pi * freq * t) * env * 0.9)
            }
        }
        // Hats on offbeats: short noise burst.
        var rng = SystemRandomNumberGenerator()
        for b in 0..<beats {
            let start = Int((Double(b) + 0.5) * secondsPerBeat * sr)
            let len = Int(0.04 * sr)
            for i in 0..<len where start + i < totalFrames {
                let t = Double(i) / sr
                let env = exp(-t * 80)
                let noise = Float.random(in: -1...1, using: &rng)
                mono[start + i] += noise * Float(env) * 0.25
            }
        }
        // Normalize to avoid clipping.
        let peak = mono.map { abs($0) }.max() ?? 1
        if peak > 0 { for i in mono.indices { mono[i] /= peak } }

        let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: sr,
                                   channels: 2, interleaved: false)!
        let file = try AVAudioFile(forWriting: url,
                                   settings: [AVFormatIDKey: kAudioFormatLinearPCM,
                                              AVSampleRateKey: sr,
                                              AVNumberOfChannelsKey: 2,
                                              AVLinearPCMBitDepthKey: 16,
                                              AVLinearPCMIsFloatKey: false])
        let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(totalFrames))!
        buf.frameLength = AVAudioFrameCount(totalFrames)
        for ch in 0..<2 {
            let dst = buf.floatChannelData![ch]
            mono.withUnsafeBufferPointer { dst.update(from: $0.baseAddress!, count: totalFrames) }
        }
        try file.write(from: buf)
    }
}
