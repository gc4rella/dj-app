import AVFAudio
import Foundation

/// Synthesizes royalty-free loops so the app is mixable with no copyrighted audio.
enum DemoLoopGenerator {
    enum ClubStyle: String, CaseIterable {
        case midnightHouse
        case warehouseTechno
        case neonGarage
        case acidRush

        var bpm: Double {
            switch self {
            case .midnightHouse: 124
            case .warehouseTechno: 132
            case .neonGarage: 130
            case .acidRush: 128
            }
        }

        var fileName: String {
            switch self {
            case .midnightHouse: "midnight_house_124"
            case .warehouseTechno: "warehouse_techno_132"
            case .neonGarage: "neon_garage_130"
            case .acidRush: "acid_rush_128"
            }
        }
    }

    /// Creates a deterministic, mix-ready club loop with a style-specific drum pattern,
    /// bass line and synth voice. The fixed noise seed keeps bundled assets reproducible.
    static func writeClubLoop(to url: URL, style: ClubStyle, bars: Int = 8) throws {
        let sr = 44_100.0
        let spb = 60.0 / style.bpm
        let stepsPerBar = 16
        let totalSteps = bars * stepsPerBar
        let stepSeconds = spb / 4
        let totalFrames = Int(Double(totalSteps) * stepSeconds * sr)
        var left = [Float](repeating: 0, count: totalFrames)
        var right = left
        var noiseState: UInt64 = 0xD1CE_B00B_5EED

        func noise() -> Double {
            noiseState = noiseState &* 6_364_136_223_846_793_005 &+ 1
            return Double(Int64(bitPattern: noiseState) >> 33) / Double(Int32.max)
        }
        func midiHz(_ note: Int) -> Double {
            440 * pow(2, (Double(note) - 69) / 12)
        }
        func add(_ start: Int, duration: Double, pan: Double = 0,
                 sample: (_ time: Double) -> Double) {
            let length = min(Int(duration * sr), totalFrames - start)
            guard start >= 0, length > 0 else { return }
            let leftGain = sqrt((1 - pan) / 2)
            let rightGain = sqrt((1 + pan) / 2)
            for i in 0..<length {
                let value = sample(Double(i) / sr)
                left[start + i] += Float(value * leftGain)
                right[start + i] += Float(value * rightGain)
            }
        }

        let kickSteps: Set<Int>
        let clapSteps: Set<Int>
        let bassPattern: [Int?]
        let root: Int
        switch style {
        case .midnightHouse:
            kickSteps = [0, 4, 8, 12]; clapSteps = [4, 12]
            bassPattern = [36, nil, 36, 39, nil, 43, 39, nil, 36, nil, 46, 43, nil, 39, 43, nil]
            root = 48
        case .warehouseTechno:
            kickSteps = [0, 4, 8, 12]; clapSteps = [4, 12]
            bassPattern = [33, nil, nil, 33, 33, nil, 36, nil, 33, nil, nil, 40, 36, nil, 33, nil]
            root = 45
        case .neonGarage:
            kickSteps = [0, 3, 7, 10, 14]; clapSteps = [4, 12]
            bassPattern = [38, nil, 38, nil, nil, 41, nil, 45, 38, nil, nil, 48, nil, 45, 41, nil]
            root = 50
        case .acidRush:
            kickSteps = [0, 4, 8, 12]; clapSteps = [4, 12]
            bassPattern = [36, 36, nil, 48, 39, nil, 43, 46, 36, nil, 48, 46, 43, 39, nil, 34]
            root = 48
        }

        for step in 0..<totalSteps {
            let local = step % stepsPerBar
            let start = Int(Double(step) * stepSeconds * sr)

            if kickSteps.contains(local) {
                add(start, duration: 0.28) { t in
                    let pitch = 48 + 105 * exp(-t * 28)
                    return sin(2 * .pi * pitch * t) * exp(-t * 18) * 0.92
                }
            }
            if clapSteps.contains(local) {
                add(start, duration: 0.16, pan: local == 4 ? -0.08 : 0.08) { t in
                    let body = sin(2 * .pi * 185 * t) * exp(-t * 24)
                    return (noise() * exp(-t * 32) * 0.34) + body * 0.18
                }
            }

            // Tight closed hats plus a longer offbeat hat create useful phrasing for mixing.
            if step % 2 == 1 || step % 4 == 2 {
                add(start, duration: step % 4 == 2 ? 0.14 : 0.045,
                    pan: step % 4 == 1 ? -0.35 : 0.35) { t in
                    noise() * exp(-t * (step % 4 == 2 ? 24 : 85)) * 0.19
                }
            }

            if let note = bassPattern[local] {
                let frequency = midiHz(note)
                add(start, duration: stepSeconds * 0.92) { t in
                    let envelope = (1 - exp(-t * 80)) * exp(-t * 5.5)
                    let sub = sin(2 * .pi * frequency * t)
                    let edge = sin(2 * .pi * frequency * 2 * t) * 0.28
                    return (sub + edge) * envelope * 0.42
                }
            }

            // House/garage chords and techno/acid pulses give each track its own identity.
            let chordStep = style == .neonGarage ? [2, 6, 11, 15].contains(local) : [2, 6, 10, 14].contains(local)
            if chordStep {
                let intervals = style == .warehouseTechno ? [0, 7] : [0, 3, 7]
                for (index, interval) in intervals.enumerated() {
                    let frequency = midiHz(root + interval + (style == .acidRush ? 12 : 0))
                    add(start, duration: style == .acidRush ? 0.11 : 0.24,
                        pan: Double(index - 1) * 0.28) { t in
                        let wave = sin(2 * .pi * frequency * t)
                            + sin(2 * .pi * frequency * 2 * t) * 0.32
                        return wave * exp(-t * (style == .acidRush ? 19 : 9)) * 0.13
                    }
                }
            }
        }

        try writeWAV(left: left, right: right, sampleRate: sr, to: url)
    }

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
        try writeWAV(left: mono, right: mono, sampleRate: sr, to: url)
    }

    private static func writeWAV(left: [Float], right: [Float], sampleRate sr: Double,
                                 to url: URL) throws {
        var channels = [left, right]
        let peak = channels.flatMap { $0 }.map { abs($0) }.max() ?? 1
        if peak > 0 {
            for channel in channels.indices {
                for sample in channels[channel].indices { channels[channel][sample] /= peak }
            }
        }

        let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: sr,
                                   channels: 2, interleaved: false)!
        let file = try AVAudioFile(forWriting: url,
                                   settings: [AVFormatIDKey: kAudioFormatLinearPCM,
                                              AVSampleRateKey: sr,
                                              AVNumberOfChannelsKey: 2,
                                              AVLinearPCMBitDepthKey: 16,
                                              AVLinearPCMIsFloatKey: false])
        let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(left.count))!
        buf.frameLength = AVAudioFrameCount(left.count)
        for ch in 0..<2 {
            let dst = buf.floatChannelData![ch]
            channels[ch].withUnsafeBufferPointer { dst.update(from: $0.baseAddress!, count: left.count) }
        }
        try file.write(from: buf)
    }
}
