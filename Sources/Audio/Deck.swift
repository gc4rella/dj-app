import AVFAudio
import AudioToolbox
import CoreAudio
import Synchronization

/// Immutable snapshot of the current track's raw pointers + length, published as one unit.
private struct PlaybackSnapshot {
    var left: UnsafePointer<Float>?
    var right: UnsafePointer<Float>?
    var frameCount: Int
}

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
    private let frameCount = AtomicCount(0)         // UI-only: set on main thread, read by UI props
    private let snapshotBits = AtomicBits(0)        // bit pattern of UnsafeMutablePointer<PlaybackSnapshot>, 0 = none
    private let renderEpoch = AtomicCount(0)        // incremented once per render callback (audio thread is sole writer)

    // Main-thread-only bookkeeping for storage lifetime + reclamation.
    private struct Live { let buffer: TrackBuffer; let snapshot: UnsafeMutablePointer<PlaybackSnapshot> }
    private var live: [UInt: Live] = [:]            // keyed by published bits
    private var retired: [(bits: UInt, epoch: Int)] = []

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

        // Capture only Atomics (classes) — no per-call ARC of `self`'s buffers.
        let playhead = self.playhead
        let rateValue = self.rateValue
        let playing = self.playing
        let renderEpoch = self.renderEpoch
        let snapshotBits = self.snapshotBits

        self.sourceNode = AVAudioSourceNode(format: format) { _, _, frames, abl in
            let ablPtr = UnsafeMutableAudioBufferListPointer(abl)
            let n = Int(frames)

            // Advance render epoch (audio thread is the sole writer) — used for safe reclamation.
            renderEpoch.store(renderEpoch.load() &+ 1)

            let isPlaying = playing.load()
            let sBits = snapshotBits.load()
            guard isPlaying, sBits != 0,
                  let snapPtr = UnsafePointer<PlaybackSnapshot>(bitPattern: sBits) else {
                for b in ablPtr { memset(b.mData, 0, Int(b.mDataByteSize)) }
                return noErr
            }
            let snap = snapPtr.pointee          // POD copy: tear-free (single atomic pointer publication)
            let count = snap.frameCount
            guard count > 0, let left = snap.left else {
                for b in ablPtr { memset(b.mData, 0, Int(b.mDataByteSize)) }
                return noErr
            }
            let right = snap.right ?? left
            let rate = rateValue.load()
            var pos = playhead.load()

            let out0 = ablPtr[0].mData!.assumingMemoryBound(to: Float.self)
            let out1 = ablPtr.count > 1 ? ablPtr[1].mData!.assumingMemoryBound(to: Float.self) : out0

            for i in 0..<n {
                if pos > Double(count - 1) { out0[i] = 0; out1[i] = 0; continue }
                out0[i] = interpolatedSample(left, frameCount: count, at: pos)
                out1[i] = interpolatedSample(right, frameCount: count, at: pos)
                pos += rate
            }
            playhead.store(pos)
            if pos > Double(count - 1) { playing.store(false) }
            return noErr
        }
    }

    deinit {
        for (_, l) in live {
            l.snapshot.deinitialize(count: 1)
            l.snapshot.deallocate()
        }
    }

    // MARK: - Main-thread control

    /// Replace the deck's audio. Publishes an immutable snapshot atomically; reclaims old
    /// storage only after the render thread has cycled past it (epoch-gated), so there is no
    /// tearing and no use-after-free even on rapid successive loads.
    func load(_ buffer: TrackBuffer) {
        let snap = UnsafeMutablePointer<PlaybackSnapshot>.allocate(capacity: 1)
        snap.initialize(to: PlaybackSnapshot(
            left: buffer.channelPointer(0),
            right: buffer.channelPointer(min(1, buffer.channelCount - 1)),
            frameCount: buffer.frameCount))
        let bits = UInt(bitPattern: Int(bitPattern: snap))

        playing.store(false)
        playhead.store(0)
        frameCount.store(buffer.frameCount)              // UI-only

        let old = snapshotBits.load()                    // main thread is the sole writer of snapshotBits
        snapshotBits.store(bits)                          // publish (release ordering in wrapper)
        live[bits] = Live(buffer: buffer, snapshot: snap)
        if old != 0 { retired.append((bits: old, epoch: renderEpoch.load())) }
        drainRetired()
    }

    /// Free retired snapshots/buffers once the render thread has advanced ≥2 epochs past
    /// the swap (a conservative grace period guaranteeing no in-flight render still holds them).
    private func drainRetired() {
        let now = renderEpoch.load()
        retired.removeAll { entry in
            guard now >= entry.epoch + 2 else { return false }
            if let l = live.removeValue(forKey: entry.bits) {
                l.snapshot.deinitialize(count: 1)
                l.snapshot.deallocate()
            }
            return true
        }
    }

    func play()  { if snapshotBits.load() != 0 { playing.store(true) } }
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
