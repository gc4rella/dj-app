import AVFAudio
import Foundation

/// Synthesizes royalty-free loops so the app is mixable with no copyrighted audio.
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
        try writeWAV(mono: mono, sampleRate: sr, to: url)
    }

    /// A fuller, musical loop: four-on-the-floor kick + eighth-note bassline + offbeat
    /// minor-triad chord stabs + accented hats, over a per-bar chord-root progression
    /// (`rootMidis`, one MIDI root per bar). All synthesis is procedural and royalty-free.
    static func writeGrooveLoop(to url: URL, bpm: Double, rootMidis: [Int], bars: Int) throws {
        let sr = 44_100.0
        let beatsPerBar = 4
        let totalBeats = bars * beatsPerBar
        let spb = 60.0 / bpm            // seconds per beat
        let eighth = spb / 2
        let totalFrames = Int(spb * Double(totalBeats) * sr)
        var mono = [Float](repeating: 0, count: totalFrames)

        func midiHz(_ m: Int) -> Double { 440.0 * pow(2.0, (Double(m) - 69.0) / 12.0) }
        /// Band-limited-ish sawtooth from a few harmonics.
        func saw(_ f: Double, _ t: Double, harmonics: Int) -> Double {
            var s = 0.0
            for n in 1...harmonics { s += sin(2 * .pi * f * Double(n) * t) / Double(n) }
            return s
        }
        func addTone(start: Int, dur: Double, freq: Double, amp: Double, decay: Double, harmonics: Int) {
            let len = Int(dur * sr)
            for i in 0..<len where start + i >= 0 && start + i < totalFrames {
                let t = Double(i) / sr
                let env = exp(-t * decay)
                mono[start + i] += Float(saw(freq, t, harmonics: harmonics) * amp * env)
            }
        }

        // Kick: four on the floor.
        for b in 0..<totalBeats {
            let start = Int(Double(b) * spb * sr)
            let len = Int(0.18 * sr)
            for i in 0..<len where start + i < totalFrames {
                let t = Double(i) / sr
                let env = exp(-t * 30)
                let freq = 120.0 * exp(-t * 12) + 45
                mono[start + i] += Float(sin(2 * .pi * freq * t) * env * 0.9)
            }
        }

        // Bass: eighth-note root pulse per bar.
        for bar in 0..<bars {
            let root = rootMidis[bar % rootMidis.count]
            for e in 0..<(beatsPerBar * 2) {
                let start = Int((Double(bar * beatsPerBar) * spb + Double(e) * eighth) * sr)
                addTone(start: start, dur: eighth * 0.9, freq: midiHz(root), amp: 0.5, decay: 6, harmonics: 4)
            }
        }

        // Chord stabs: minor triad an octave up, on the offbeat of each beat.
        for bar in 0..<bars {
            let root = rootMidis[bar % rootMidis.count] + 12
            let triad = [root, root + 3, root + 7]   // root, minor third, fifth
            for beat in 0..<beatsPerBar {
                let start = Int((Double(bar * beatsPerBar + beat) * spb + eighth) * sr)
                for m in triad {
                    addTone(start: start, dur: 0.18, freq: midiHz(m), amp: 0.18, decay: 12, harmonics: 5)
                }
            }
        }

        // Hats: closed hat on every eighth, accented on the offbeats.
        var rng = SystemRandomNumberGenerator()
        for e in 0..<(totalBeats * 2) {
            let start = Int(Double(e) * eighth * sr)
            let len = Int(0.03 * sr)
            let accent = e % 2 == 1 ? 0.30 : 0.15
            for i in 0..<len where start + i < totalFrames {
                let t = Double(i) / sr
                let env = exp(-t * 90)
                mono[start + i] += Float.random(in: -1...1, using: &rng) * Float(env * accent)
            }
        }

        try writeWAV(mono: mono, sampleRate: sr, to: url)
    }

    /// Writes a mono float buffer as a 44.1k/16-bit stereo WAV (duplicated to both channels).
    /// Normalizes to peak 1.0 to avoid clipping.
    private static func writeWAV(mono: [Float], sampleRate sr: Double, to url: URL) throws {
        var samples = mono
        let peak = samples.map { abs($0) }.max() ?? 1
        if peak > 0 { for i in samples.indices { samples[i] /= peak } }

        let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: sr,
                                   channels: 2, interleaved: false)!
        let file = try AVAudioFile(forWriting: url,
                                   settings: [AVFormatIDKey: kAudioFormatLinearPCM,
                                              AVSampleRateKey: sr,
                                              AVNumberOfChannelsKey: 2,
                                              AVLinearPCMBitDepthKey: 16,
                                              AVLinearPCMIsFloatKey: false])
        let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count))!
        buf.frameLength = AVAudioFrameCount(samples.count)
        for ch in 0..<2 {
            let dst = buf.floatChannelData![ch]
            samples.withUnsafeBufferPointer { dst.update(from: $0.baseAddress!, count: samples.count) }
        }
        try file.write(from: buf)
    }
}
