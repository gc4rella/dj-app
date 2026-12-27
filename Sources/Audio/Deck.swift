import AVFAudio
import Accelerate
import AudioToolbox
import CoreAudio
import Darwin
import Synchronization

/// Immutable snapshot of the current track's raw pointers + length, published as one unit.
private struct PlaybackSnapshot {
    var left: UnsafePointer<Float>?
    var right: UnsafePointer<Float>?
    var frameCount: Int
}

/// What the audio thread remembers between callbacks. Touched only inside the render
/// callback; a class so the callback can keep it without capturing the deck.
private final class RenderMemory: @unchecked Sendable {
    struct State {
        var snapshot: PlaybackSnapshot?
        /// Where the next frame would have come from had nothing changed, and how fast.
        var position = 0.0
        var velocity = 0.0
        /// Gain of the last frame: below 1 while a scratch comes to rest or a fade-in is unfinished.
        var level: Float = 1
        /// Frames of fade-in still to apply.
        var fadeIn = 0
        var wasSounding = false
        var wasScratching = false
        var controlEpoch = 0
    }
    var state = State()
}

/// Length of the fades that hide play, pause and seek edges: 5 ms.
private let declickFrames = Int(EngineFormat.sampleRate * 0.005)

/// Continue the previous audio for a few milliseconds, fading out, on top of whatever is
/// already in the output. Always finishes within this callback, because a replaced track's
/// memory may be reclaimed after it.
private func mixFadeOut(of state: RenderMemory.State, into out0: UnsafeMutablePointer<Float>,
                        _ out1: UnsafeMutablePointer<Float>, frames: Int) {
    guard let snap = state.snapshot, let left = snap.left else { return }
    let right = snap.right ?? left
    let length = min(frames, declickFrames)
    var pos = state.position
    for i in 0..<length {
        let gain = state.level * (1 - Float(i + 1) / Float(length))
        out0[i] += gain * interpolatedSample(left, frameCount: snap.frameCount, at: pos)
        if out1 != out0 { out1[i] += gain * interpolatedSample(right, frameCount: snap.frameCount, at: pos) }
        pos += state.velocity
    }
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
    func increment() { value.wrappingAdd(1, ordering: .acquiringAndReleasing) }
    func decrement() { value.wrappingAdd(-1, ordering: .acquiringAndReleasing) }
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
    private let controlledPlayhead = AtomicDouble(0) // last main-thread playhead target
    private let rateValue = AtomicDouble(1)
    private let playing = AtomicFlag(false)
    private let looping = AtomicFlag(false)
    private let loopRegion = AtomicBits(0)          // packed LoopRegion, 0 = no beat loop
    private let peak = AtomicDouble(0)              // latest post-EQ peak, written by the meter tap
    private let rms = AtomicDouble(0)               // latest post-EQ RMS, written by the meter tap
    private let scratching = AtomicFlag(false)
    private let scratchMoved = AtomicFlag(false)
    private let scratchHandoffTarget = AtomicDouble(0)
    private let scratchHandoffWriters = AtomicCount(0)
    /// Invalidates in-flight render writes whenever main-thread control moves the playhead.
    private let controlEpoch = AtomicCount(0)
    private let frameCount = AtomicCount(0)         // UI-only: set on main thread, read by UI props
    private let snapshotBits = AtomicBits(0)        // bit pattern of UnsafeMutablePointer<PlaybackSnapshot>, 0 = none
    private let renderEpoch = AtomicCount(0)        // incremented once per render callback (audio thread is sole writer)

    // Main-thread-only bookkeeping for storage lifetime + reclamation.
    private struct Live { let buffer: TrackBuffer; let snapshot: UnsafeMutablePointer<PlaybackSnapshot> }
    private var live: [UInt: Live] = [:]            // keyed by published bits
    private var retired: [(bits: UInt, epoch: Int)] = []

    init() {
        let eqUnit = AVAudioUnitEQ(numberOfBands: 5)
        eqUnit.bands[0].filterType = .lowShelf
        eqUnit.bands[0].frequency = 120;  eqUnit.bands[0].bypass = false
        eqUnit.bands[1].filterType = .parametric
        eqUnit.bands[1].frequency = 1_000; eqUnit.bands[1].bandwidth = 1.0; eqUnit.bands[1].bypass = false
        eqUnit.bands[2].filterType = .highShelf
        eqUnit.bands[2].frequency = 5_000; eqUnit.bands[2].bypass = false
        // Bands 3 and 4 are the two halves of the FILTER knob, bypassed at its center.
        eqUnit.bands[3].filterType = .resonantLowPass
        eqUnit.bands[3].frequency = Float(FilterSetting.lowPassRange.upperBound)
        eqUnit.bands[3].bandwidth = 1.4; eqUnit.bands[3].bypass = true
        eqUnit.bands[4].filterType = .resonantHighPass
        eqUnit.bands[4].frequency = Float(FilterSetting.highPassRange.lowerBound)
        eqUnit.bands[4].bandwidth = 1.4; eqUnit.bands[4].bypass = true
        self.eq = eqUnit
        self.gain = AVAudioMixerNode()

        let format = AVAudioFormat(commonFormat: .pcmFormatFloat32,
                                   sampleRate: EngineFormat.sampleRate,
                                   channels: AVAudioChannelCount(EngineFormat.channelCount),
                                   interleaved: false)!

        // Capture only Atomics (classes) — no per-call ARC of `self`'s buffers.
        let playhead = self.playhead
        let controlledPlayhead = self.controlledPlayhead
        let rateValue = self.rateValue
        let playing = self.playing
        let looping = self.looping
        let loopRegion = self.loopRegion
        let scratching = self.scratching
        let scratchMoved = self.scratchMoved
        let scratchHandoffTarget = self.scratchHandoffTarget
        let scratchHandoffWriters = self.scratchHandoffWriters
        let controlEpoch = self.controlEpoch
        let renderEpoch = self.renderEpoch
        let snapshotBits = self.snapshotBits
        let memory = RenderMemory()

        self.sourceNode = AVAudioSourceNode(format: format) { _, _, frames, abl in
            let ablPtr = UnsafeMutableAudioBufferListPointer(abl)
            let n = Int(frames)

            // Advance render epoch (audio thread is the sole writer) — used for safe reclamation.
            renderEpoch.store(renderEpoch.load() &+ 1)

            var state = memory.state
            defer { memory.state = state }
            for b in ablPtr { memset(b.mData, 0, Int(b.mDataByteSize)) }
            guard n > 0, let data0 = ablPtr[0].mData else { return noErr }
            let out0 = data0.assumingMemoryBound(to: Float.self)
            let out1 = ablPtr.count > 1 ? ablPtr[1].mData!.assumingMemoryBound(to: Float.self) : out0

            let controlEpochAtStart = controlEpoch.load()
            let isPlaying = playing.load()
            let isScratching = scratching.load()
            // POD copy: tear-free (single atomic pointer publication).
            let snap = UnsafePointer<PlaybackSnapshot>(bitPattern: snapshotBits.load())?.pointee
            guard controlEpochAtStart % 2 == 0, isPlaying || isScratching,
                  let snap, snap.frameCount > 0, let left = snap.left else {
                if state.wasSounding { mixFadeOut(of: state, into: out0, out1, frames: n) }
                state.wasSounding = false
                state.wasScratching = false
                return noErr
            }
            let count = snap.frameCount
            let right = snap.right ?? left
            let rate = rateValue.load()
            let shouldLoop = looping.load()
            let region = LoopRegion(bits: loopRegion.load())
            var pos = playhead.load()

            // The main thread moved the playhead: fade the old spot out under the new one.
            let jumped = state.wasSounding && state.controlEpoch != controlEpochAtStart
            let previous = state
            if jumped || !state.wasSounding { state.fadeIn = declickFrames }
            if isScratching, !state.wasScratching {
                // The record keeps its speed until the hand takes over.
                state.velocity = state.wasSounding ? state.velocity : 0
            }
            var velocity = state.velocity
            var level: Float = 1

            for i in 0..<n {
                if isScratching {
                    let target = min(max(0, scratchHandoffTarget.load()), Double(count - 1))
                    velocity = scratchVelocity(velocity, distanceFrames: target - pos)
                    // A record held still is silent, and it gets quiet as it slows down.
                    level = min(1, Float(abs(velocity)) * 8)
                } else {
                    velocity = rate
                    if let region { pos = region.wrap(pos) }
                }
                if shouldLoop, pos >= Double(count) {
                    pos.formTruncatingRemainder(dividingBy: Double(count))
                }
                var gain = level
                if state.fadeIn > 0 {
                    gain *= 1 - Float(state.fadeIn) / Float(declickFrames)
                    state.fadeIn -= 1
                }
                if pos > Double(count - 1) {
                    if shouldLoop {
                        let i0 = count - 1
                        let fraction = Float(pos - Double(i0))
                        out0[i] = gain * (left[i0] + (left[0] - left[i0]) * fraction)
                        out1[i] = gain * (right[i0] + (right[0] - right[i0]) * fraction)
                    }
                    pos += velocity
                    continue
                }
                out0[i] = gain * interpolatedSample(left, frameCount: count, at: pos)
                out1[i] = gain * interpolatedSample(right, frameCount: count, at: pos)
                pos += velocity
                if isScratching {
                    pos = min(max(0, pos), Double(count - 1))
                }
            }
            if jumped { mixFadeOut(of: previous, into: out0, out1, frames: n) }
            state.snapshot = snap
            state.position = pos
            state.velocity = velocity
            state.level = level * (1 - Float(state.fadeIn) / Float(declickFrames))
            state.wasSounding = true
            state.wasScratching = isScratching
            state.controlEpoch = controlEpochAtStart
            if controlEpoch.load() == controlEpochAtStart {
                playhead.store(pos)
                if !isScratching, scratching.load() {
                    scratchHandoffWriters.increment()
                    if scratching.load(), !scratchMoved.load() {
                        scratchHandoffTarget.store(pos)
                    }
                    scratchHandoffWriters.decrement()
                }
                if controlEpoch.load() != controlEpochAtStart {
                    playhead.store(controlledPlayhead.load())
                } else if !isScratching, !shouldLoop, region == nil,
                          pos > Double(count - 1) {
                    playing.store(false)
                }
            }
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
        beginControlUpdate()
        let snap = UnsafeMutablePointer<PlaybackSnapshot>.allocate(capacity: 1)
        snap.initialize(to: PlaybackSnapshot(
            left: buffer.channelPointer(0),
            right: buffer.channelPointer(min(1, buffer.channelCount - 1)),
            frameCount: buffer.frameCount))
        let bits = UInt(bitPattern: Int(bitPattern: snap))

        playing.store(false)
        scratching.store(false)
        loopRegion.store(0)
        controlledPlayhead.store(0)
        playhead.store(0)
        scratchMoved.store(false)
        scratchHandoffTarget.store(0)
        frameCount.store(buffer.frameCount)              // UI-only

        let old = snapshotBits.load()                    // main thread is the sole writer of snapshotBits
        snapshotBits.store(bits)                          // publish (release ordering in wrapper)
        live[bits] = Live(buffer: buffer, snapshot: snap)
        if old != 0 { retired.append((bits: old, epoch: renderEpoch.load())) }
        drainRetired()
        endControlUpdate()
    }

    /// Number of tracks held in memory: the current one and any that can't be freed yet.
    var tracksInMemory: Int { live.count }

    /// Free replaced tracks as soon as that is safe. Cheap enough to call on every screen refresh.
    func reclaimMemory() { if !retired.isEmpty { drainRetired() } }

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
    func cueToStart() {
        beginControlUpdate()
        controlledPlayhead.store(0)
        playhead.store(0)
        endControlUpdate()
    }
    func setLooping(_ enabled: Bool) { looping.store(enabled) }

    /// Repeat the given span until cleared with nil. The playhead is caught when it
    /// reaches the end, so a loop can be armed slightly ahead of its first beat.
    /// Published as one atomic word: the render thread never sees half an update,
    /// and engaging or resizing a loop doesn't disturb the buffer being rendered.
    func setLoop(seconds span: Range<Double>?) {
        guard let span else { loopRegion.store(0); return }
        let lastFrame = max(0, frameCount.load() - 1)
        let start = min(max(0, Int((span.lowerBound * EngineFormat.sampleRate).rounded())), lastFrame)
        let end = min(max(0, Int((span.upperBound * EngineFormat.sampleRate).rounded())), lastFrame)
        loopRegion.store(LoopRegion(start: start, end: end)?.bits ?? 0)
    }

    func beginScratch() {
        let start = playhead.load()
        scratchMoved.store(false)
        scratchHandoffTarget.store(start)
        scratching.store(true)
        // Covers a callback that published before observing scratching. A callback
        // that finishes later may still hand off its newer position until the first move.
        scratchHandoffTarget.store(playhead.load())
    }

    @discardableResult
    func scratch(bySeconds deltaSeconds: Double) -> Double {
        if !scratchMoved.load() {
            // Close the handoff before applying the first gesture delta. A callback
            // already publishing its final normal-playback position finishes first;
            // callbacks arriving later see scratchMoved and leave the target alone.
            scratchMoved.store(true)
            while scratchHandoffWriters.load() != 0 { sched_yield() }
        }
        let maxFrame = Double(max(0, frameCount.load() - 1))
        let target = min(max(0, scratchHandoffTarget.load()
                             + deltaSeconds * EngineFormat.sampleRate), maxFrame)
        scratchHandoffTarget.store(target)
        return target / EngineFormat.sampleRate
    }

    func endScratch() {
        guard scratchMoved.load() else {
            scratching.store(false)
            return
        }
        scratching.store(false)
        while scratchHandoffWriters.load() != 0 { sched_yield() }
        let target = min(max(0, scratchHandoffTarget.load()),
                         Double(max(0, frameCount.load() - 1)))
        beginControlUpdate()
        controlledPlayhead.store(target)
        playhead.store(target)
        endControlUpdate()
    }

    /// Jump the playhead (scrub/seek), invalidating any in-flight render write.
    func seek(toSeconds seconds: Double) {
        let maxFrame = Double(max(0, frameCount.load() - 1))
        let target = min(max(0, seconds * EngineFormat.sampleRate), maxFrame)
        beginControlUpdate()
        controlledPlayhead.store(target)
        playhead.store(target)
        endControlUpdate()
    }

    func setRate(_ r: Double) { rateValue.store(r) }
    func setEQ(low: Float, mid: Float, high: Float) {
        eq.bands[0].gain = low; eq.bands[1].gain = mid; eq.bands[2].gain = high
    }
    func setGain(_ g: Float) { gain.outputVolume = g }

    /// One-knob filter: -1 closes the low-pass, +1 closes the high-pass, 0 is off.
    func setFilter(_ position: Double) {
        let setting = FilterSetting(position: position)
        if let hz = setting.lowPassHz { eq.bands[3].frequency = Float(hz) }
        if let hz = setting.highPassHz { eq.bands[4].frequency = Float(hz) }
        eq.bands[3].bypass = setting.lowPassHz == nil
        eq.bands[4].bypass = setting.highPassHz == nil
    }

    /// Measure the level after EQ and filter. Call once the EQ is attached and connected.
    func installMeter() {
        let peak = self.peak
        let rms = self.rms
        eq.installTap(onBus: 0, bufferSize: 1024, format: nil) { buffer, _ in
            guard let channels = buffer.floatChannelData else { return }
            var highest: Float = 0
            var power: Float = 0
            for c in 0..<Int(buffer.format.channelCount) {
                var channelPeak: Float = 0
                vDSP_maxmgv(channels[c], 1, &channelPeak, vDSP_Length(buffer.frameLength))
                highest = max(highest, channelPeak)
                var channelPower: Float = 0
                vDSP_measqv(channels[c], 1, &channelPower, vDSP_Length(buffer.frameLength))
                power += channelPower / Float(buffer.format.channelCount)
            }
            peak.store(Double(highest))
            rms.store(Double(power).squareRoot())
        }
    }

    /// Latest linear peak after EQ and filter, before the volume fader.
    var peakLevel: Double { peak.load() }

    /// Latest linear RMS after EQ and filter, before the volume fader.
    var rmsLevel: Double { rms.load() }

    /// Odd epochs mark a main-thread control transaction; the render thread never
    /// publishes a playhead calculated across one of these transactions.
    private func beginControlUpdate() { controlEpoch.store(controlEpoch.load() &+ 1) }
    private func endControlUpdate() { controlEpoch.store(controlEpoch.load() &+ 1) }

    var isPlaying: Bool { playing.load() }
    var isLooping: Bool { looping.load() }
    var isScratching: Bool { scratching.load() }
    var currentFrame: Double { playhead.load() }
    var totalFrames: Int { frameCount.load() }
    var positionSeconds: Double { currentFrame / EngineFormat.sampleRate }
    var durationSeconds: Double { Double(totalFrames) / EngineFormat.sampleRate }
}
