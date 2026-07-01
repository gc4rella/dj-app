import AVFAudio
import Synchronization

/// Lock-free, allocation-free Bool with acquire/release ordering.
/// Safe to read/write from the real-time audio render thread.
/// (A wrapper class, mirroring `AtomicDouble`, is required because `Atomic<T>` is a
/// noncopyable struct and cannot be moved out of `self` inside `init` while `self`
/// is still needed to build an escaping closure in the same initializer.)
private final class AtomicFlag: Sendable {
    private let value: Atomic<Bool>
    init(_ value: Bool) { self.value = Atomic(value) }
    func load() -> Bool { value.load(ordering: .acquiring) }
    func store(_ newValue: Bool) { value.store(newValue, ordering: .releasing) }
}

/// Lock-free, allocation-free Int with acquire/release ordering. See `AtomicFlag`.
private final class AtomicCount: Sendable {
    private let value: Atomic<Int>
    init(_ value: Int) { self.value = Atomic(value) }
    func load() -> Int { value.load(ordering: .acquiring) }
    func store(_ newValue: Int) { value.store(newValue, ordering: .releasing) }
}

/// Lock-free, allocation-free UInt (used to smuggle raw pointer bit patterns) with
/// acquire/release ordering. See `AtomicFlag`.
private final class AtomicBits: Sendable {
    private let value: Atomic<UInt>
    init(_ value: UInt) { self.value = Atomic(value) }
    func load() -> UInt { value.load(ordering: .acquiring) }
    func store(_ newValue: UInt) { value.store(newValue, ordering: .releasing) }
}

/// One playback deck: a source node feeding a 3-band EQ and a gain (mixer) node.
final class Deck: @unchecked Sendable {
    let sourceNode: AVAudioSourceNode
    let eq: AVAudioUnitEQ
    let gain: AVAudioMixerNode

    // Real-time state (read on the audio thread).
    private let playhead = AtomicDouble(0)         // current frame index
    private let rateValue = AtomicDouble(1)
    private let playing = AtomicFlag(false)
    private let frameCount = AtomicCount(0)
    private let bufLBits = AtomicBits(0)           // UnsafePointer<Float> bit pattern, channel 0
    private let bufRBits = AtomicBits(0)           // channel 1

    // Keep storage alive past the render thread (current + previous load).
    private var currentBuffer: TrackBuffer?
    private var previousBuffer: TrackBuffer?

    init() {
        let eqUnit = AVAudioUnitEQ(numberOfBands: 3)
        eqUnit.bands[0].filterType = .lowShelf
        eqUnit.bands[0].frequency = 120;  eqUnit.bands[0].bypass = false
        eqUnit.bands[1].filterType = .parametric
        eqUnit.bands[1].frequency = 1_000; eqUnit.bands[1].bandwidth = 1.0; eqUnit.bands[1].bypass = false
        eqUnit.bands[2].filterType = .highShelf
        eqUnit.bands[2].frequency = 5_000; eqUnit.bands[2].bypass = false
        self.eq = eqUnit
        self.gain = AVAudioMixerNode()

        let format = AVAudioFormat(commonFormat: .pcmFormatFloat32,
                                   sampleRate: EngineFormat.sampleRate,
                                   channels: AVAudioChannelCount(EngineFormat.channelCount),
                                   interleaved: false)!

        // Capture only Atomics (classes / Sendable structs) — no per-call ARC of `self`'s buffers.
        let playhead = self.playhead
        let rateValue = self.rateValue
        let playing = self.playing
        let frameCount = self.frameCount
        let bufLBits = self.bufLBits
        let bufRBits = self.bufRBits

        self.sourceNode = AVAudioSourceNode(format: format) { _, _, frames, abl in
            let ablPtr = UnsafeMutableAudioBufferListPointer(abl)
            let n = Int(frames)
            let isPlaying = playing.load()
            let count = frameCount.load()
            let lRaw = UInt(bitPattern: 0) == bufLBits.load() ? nil
                : UnsafePointer<Float>(bitPattern: bufLBits.load())
            let rRaw = UnsafePointer<Float>(bitPattern: bufRBits.load())

            if !isPlaying || count == 0 || lRaw == nil {
                for b in ablPtr { memset(b.mData, 0, Int(b.mDataByteSize)) }
                return noErr
            }
            let left = lRaw!
            let right = rRaw ?? lRaw!
            let rate = rateValue.load()
            var pos = playhead.load()

            let out0 = ablPtr[0].mData!.assumingMemoryBound(to: Float.self)
            let out1 = ablPtr.count > 1 ? ablPtr[1].mData!.assumingMemoryBound(to: Float.self) : out0

            for i in 0..<n {
                if pos > Double(count - 1) {
                    out0[i] = 0; out1[i] = 0
                    continue
                }
                out0[i] = interpolatedSample(left, frameCount: count, at: pos)
                out1[i] = interpolatedSample(right, frameCount: count, at: pos)
                pos += rate
            }
            playhead.store(pos)
            if pos > Double(count - 1) { playing.store(false) }
            return noErr
        }
    }

    // MARK: - Main-thread control

    /// Replace the deck's audio. Stops playback first so the render thread sees silence during the swap.
    func load(_ buffer: TrackBuffer) {
        playing.store(false)
        frameCount.store(0)   // render now outputs silence
        previousBuffer = currentBuffer            // keep prior storage alive one load deep
        currentBuffer = buffer
        bufLBits.store(UInt(bitPattern: Int(bitPattern: buffer.channelPointer(0))))
        bufRBits.store(UInt(bitPattern: Int(bitPattern: buffer.channelPointer(min(1, buffer.channelCount - 1)))))
        playhead.store(0)
        frameCount.store(buffer.frameCount)
    }

    func play()  { if currentBuffer != nil { playing.store(true) } }
    func pause() { playing.store(false) }
    func cueToStart() { playhead.store(0) }

    func setRate(_ r: Double) { rateValue.store(r) }
    func setEQ(low: Float, mid: Float, high: Float) {
        eq.bands[0].gain = low; eq.bands[1].gain = mid; eq.bands[2].gain = high
    }
    func setGain(_ g: Float) { gain.outputVolume = g }

    var isPlaying: Bool { playing.load() }
    var currentFrame: Double { playhead.load() }
    var totalFrames: Int { frameCount.load() }
    var positionSeconds: Double { currentFrame / EngineFormat.sampleRate }
    var durationSeconds: Double { Double(totalFrames) / EngineFormat.sampleRate }
}
