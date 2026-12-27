import SwiftUI

@MainActor
final class DeckViewModel: ObservableObject, Identifiable {
    enum LoadState: Equatable { case empty, loading, loaded, failed(String) }

    let id: String
    private let deck: Deck

    @Published var metadata = TrackMetadata(title: "No Track", artist: "—")
    @Published var loadState: LoadState = .empty
    /// Why the last track didn't load, while the deck carries on with the one it had.
    @Published private(set) var loadError: String?
    @Published private(set) var isPlaying = false
    @Published private(set) var isLooping = false
    /// Length the beat-loop button uses, in beats.
    @Published private(set) var loopBeats: Double = 4
    /// Span of the running beat loop, nil when none is engaged.
    @Published private(set) var beatLoop: Range<Double>?
    /// Channel level after EQ, filter and volume fader; linear, with meter fall-off.
    @Published private(set) var level: Double = 0
    @Published private(set) var positionSeconds: Double = 0
    @Published private(set) var durationSeconds: Double = 0
    @Published var bins: [WaveformBin] = []
    /// The whole track in a few hundred bins, for the overview strip.
    @Published private(set) var overview: [WaveformBin] = []
    /// Hot-cue position CUE returns to; set with a long-press on CUE.
    @Published private(set) var cuePointSeconds: Double = 0
    /// Beat map: seeded instantly from filename BPM when present, replaced by
    /// audio analysis once it lands. Nil when neither source knows the tempo.
    @Published private(set) var beatgrid: Beatgrid?
    /// True once `beatgrid` comes from audio analysis (vs. the filename estimate).
    @Published private(set) var beatgridDetected = false
    /// Where the track has bass, for the mixing coach. Nil until it has been worked out.
    private(set) var bassMap: BassMap?
    /// True once the DJ has marked where bars start on this track. Detection finds beats
    /// but not which one is the first of the bar, so until then bar lines are a guess.
    @Published private(set) var barStartConfirmed = false

    @Published var tempoPercent: Double = 0 { didSet { deck.setRate(rate(forTempoPercent: tempoPercent)) } }
    @Published var eqLow: Double = 0  { didSet { pushEQ() } }
    @Published var eqMid: Double = 0  { didSet { pushEQ() } }
    @Published var eqHigh: Double = 0 { didSet { pushEQ() } }
    /// One-knob filter in [-1, 1]: left cuts highs, right cuts lows, 0 is off.
    @Published var filter: Double = 0 { didSet { deck.setFilter(filter) } }
    /// Per-deck volume [0,1]; combined with the crossfader by MixerViewModel.
    @Published var volume: Double = 1 { didSet { onVolumeChange?(self) } }

    /// Set by MixerViewModel to recompute combined gain when volume changes.
    var onVolumeChange: ((DeckViewModel) -> Void)?

    init(id: String, deck: Deck, defaults: UserDefaults = .standard) {
        self.id = id
        self.deck = deck
        self.defaults = defaults
    }

    private let defaults: UserDefaults
    private static let barStartsKey = "barStartSecondsByTrack"
    /// Library id of the loaded track; nil for a bare file, whose bar start isn't remembered.
    private var trackID: String?

    /// Bumped per load; async work from a superseded load checks it and bails.
    private var loadGeneration = 0
    /// The load that put the current track on the deck; behind `loadGeneration` while
    /// another is loading, or when that one failed.
    private(set) var trackGeneration = 0
    private var loading: Task<Void, Never>?

    func load(track: TrackRef) {
        load(url: track.url, displayTitle: track.title, trackID: track.id)
    }

    func load(url: URL) {
        load(url: url, displayTitle: nil, trackID: nil)
    }

    private func load(url: URL, displayTitle: String?, trackID: String?) {
        loadState = .loading
        loadError = nil
        loadGeneration += 1
        let generation = loadGeneration
        loading?.cancel()   // don't keep decoding a track nobody wants any more
        loading = Task {
            do {
                let loaded = try await TrackLoader.load(url: url, binsPerSecond: 200)
                guard generation == loadGeneration else { return }
                deck.load(loaded.buffer)
                trackGeneration = generation
                bassMap = nil
                beatLoop = nil
                self.trackID = trackID
                metadata = loaded.metadata
                if let displayTitle { metadata.title = displayTitle }
                bins = loaded.bins
                overview = overviewBins(loaded.bins, columns: 300)
                durationSeconds = loaded.durationSeconds
                positionSeconds = 0
                cuePointSeconds = 0
                isPlaying = false
                showGrid(loaded.metadata.bpm.map { Beatgrid(bpm: $0, firstBeatOffset: 0) })
                beatgridDetected = false
                loadState = .loaded

                let buffer = loaded.buffer
                Task {
                    let map = await Task.detached(priority: .utility) { BassMap(buffer: buffer) }.value
                    if generation == trackGeneration { bassMap = map }
                }
                let detected = await Task.detached(priority: .utility) {
                    BeatAnalyzer.analyze(buffer: buffer)
                }.value
                guard generation == trackGeneration, let detected else { return }
                showGrid(detected)
                beatgridDetected = true
            } catch {
                guard generation == loadGeneration else { return }
                if durationSeconds > 0 {
                    // The previous track is still on the deck, maybe playing: keep it in hand.
                    loadError = error.localizedDescription
                    loadState = .loaded
                    try? await Task.sleep(for: .seconds(6))
                    if generation == loadGeneration { loadError = nil }
                } else {
                    loadState = .failed(error.localizedDescription)
                }
            }
        }
    }

    func togglePlay() {
        guard loadState == .loaded else { return }
        if deck.isPlaying { deck.pause() } else { deck.play() }
        isPlaying = deck.isPlaying
    }

    func pause() {
        deck.pause()
        isPlaying = false
    }

    func toggleLoop() {
        guard loadState == .loaded else { return }
        isLooping.toggle()
        deck.setLooping(isLooping)
    }

    // MARK: - Bar start

    /// Use a grid, counting bars from where the DJ marked them on this track, if they did.
    private func showGrid(_ grid: Beatgrid?) {
        let marked = trackID.flatMap { savedBarStarts[$0] }
        barStartConfirmed = grid != nil && marked != nil
        beatgrid = marked.flatMap { grid?.startingBar(near: $0) } ?? grid
    }

    /// Count bars from the beat nearest the playhead, and remember it for this track.
    func setBarStart() {
        guard loadState == .loaded, let grid = beatgrid else { return }
        let position = playheadSeconds
        beatgrid = grid.startingBar(near: position)
        barStartConfirmed = true
        if let trackID { savedBarStarts[trackID] = position }
    }

    private var savedBarStarts: [String: Double] {
        get { defaults.dictionary(forKey: Self.barStartsKey) as? [String: Double] ?? [:] }
        set { defaults.set(newValue, forKey: Self.barStartsKey) }
    }

    // MARK: - Beat loops

    static let loopSizes: [Double] = [0.25, 0.5, 1, 2, 4, 8, 16, 32]

    var canBeatLoop: Bool { loadState == .loaded && beatgrid != nil }

    /// Loop `loopBeats` beats from the beat nearest the playhead, or release the loop.
    func toggleBeatLoop() {
        if beatLoop != nil { releaseBeatLoop(); return }
        guard loadState == .loaded, let grid = beatgrid else { return }
        engageLoop(grid.loop(beats: loopBeats, near: playheadSeconds))
    }

    /// Halve (-1) or double (+1) the loop length. A running loop keeps its start.
    func resizeLoop(by step: Int) {
        guard let index = Self.loopSizes.firstIndex(of: loopBeats),
              Self.loopSizes.indices.contains(index + step) else { return }
        let beats = Self.loopSizes[index + step]
        if let running = beatLoop {
            guard let grid = beatgrid else { return }
            let resized = running.lowerBound..<(running.lowerBound + beats * grid.secondsPerBeat)
            guard engageLoop(resized) else { return }
        }
        loopBeats = beats
    }

    /// False, changing nothing, when the loop would run past the end of the track.
    @discardableResult
    private func engageLoop(_ span: Range<Double>) -> Bool {
        guard span.upperBound <= durationSeconds else { return false }
        deck.setLoop(seconds: span)
        beatLoop = span
        return true
    }

    private func releaseBeatLoop() {
        deck.setLoop(seconds: nil)
        beatLoop = nil
    }

    /// Moving the playhead past a running loop means leaving it; otherwise the
    /// audio thread would pull playback straight back.
    private func releaseLoopIfPassed() {
        if let running = beatLoop, positionSeconds >= running.upperBound { releaseBeatLoop() }
    }

    /// Jump back to the cue point and pause (CDJ-style CUE tap).
    func cue() {
        guard loadState == .loaded else { return }
        pause()
        seek(toSeconds: cuePointSeconds)
    }

    /// Set the cue point at the current playhead (CUE long-press).
    func setCuePoint() {
        guard loadState == .loaded else { return }
        cuePointSeconds = positionSeconds
    }

    // MARK: - Scratch (platter drag)

    private var wasPlayingBeforeScratch = false
    private var isScratching = false

    func beginScratch() {
        guard loadState == .loaded else { return }
        wasPlayingBeforeScratch = isPlaying
        deck.pause()
        isScratching = true
        deck.beginScratch()
        positionSeconds = deck.positionSeconds
        isPlaying = false
    }

    func scratch(bySeconds delta: Double) {
        guard loadState == .loaded else { return }
        positionSeconds = deck.scratch(bySeconds: delta)
    }

    func endScratch() {
        guard loadState == .loaded else { return }
        deck.endScratch()
        isScratching = false
        positionSeconds = deck.positionSeconds
        releaseLoopIfPassed()
        if wasPlayingBeforeScratch {
            deck.play()
            isPlaying = true
        }
        wasPlayingBeforeScratch = false
    }

    // MARK: - Beat matching

    /// Momentary pitch bend while held (aligning beats by ear). ±2% on top of tempo.
    func nudge(active: Bool, direction: Double) {
        let base = rate(forTempoPercent: tempoPercent)
        deck.setRate(active ? base * (1 + 0.02 * direction) : base)
    }

    /// How this deck would match another: the tempo fader position, and how many of
    /// each deck's grid beats make up the shared pulse (2 when one plays at half time).
    private struct SyncPlan {
        var tempoPercent: Double
        var myPulsesPerBeat: Double
        var otherPulsesPerBeat: Double
    }

    /// Considers the same tempo plus half and double time, so 87 and 174 BPM match.
    /// Nil when a BPM is unknown or even the closest match is outside the tempo range.
    private func syncPlan(to other: DeckViewModel) -> SyncPlan? {
        guard let mine = baseBPM, let target = other.effectiveBPM, mine > 0 else { return nil }
        func percent(_ bpm: Double) -> Double { (bpm / mine - 1) * 100 }
        return [
            SyncPlan(tempoPercent: percent(target), myPulsesPerBeat: 1, otherPulsesPerBeat: 1),
            SyncPlan(tempoPercent: percent(target / 2), myPulsesPerBeat: 2, otherPulsesPerBeat: 1),
            SyncPlan(tempoPercent: percent(target * 2), myPulsesPerBeat: 1, otherPulsesPerBeat: 2)
        ]
        .filter { abs($0.tempoPercent) <= 8 }
        .min { abs($0.tempoPercent) < abs($1.tempoPercent) }
    }

    /// One-tap SYNC: match tempo to the other deck, then align beat phase when both
    /// decks are playing. Does nothing when the tempos are too far apart to match.
    func sync(to other: DeckViewModel) {
        guard let plan = syncPlan(to: other) else { return }
        tempoPercent = plan.tempoPercent
        phaseAlign(to: other, plan: plan)
    }

    /// Shift the playhead by the wrapped phase difference (≤ half a pulse, nearest
    /// direction) so both decks' beats land together. Requires both grids and both
    /// decks audibly playing — aligning a paused deck is meaningless because its
    /// phase is fixed by when play is pressed.
    private func phaseAlign(to other: DeckViewModel, plan: SyncPlan) {
        guard isPlaying, other.isPlaying,
              let grid = beatgrid, let otherGrid = other.beatgrid else { return }
        let target = otherGrid.beatPhase(at: other.playheadSeconds) * plan.otherPulsesPerBeat
        let current = grid.beatPhase(at: playheadSeconds) * plan.myPulsesPerBeat
        let difference = target - current
        let deltaBeats = (difference - difference.rounded()) / plan.myPulsesPerBeat
        // Not `seek`: a small phase shift near the end of a beat loop must wrap, not release it.
        movePlayhead(toSeconds: playheadSeconds + deltaBeats * grid.secondsPerBeat)
    }

    /// SYNC is offered only when both BPMs are known and close enough to match.
    func canSync(to other: DeckViewModel) -> Bool {
        loadState == .loaded && syncPlan(to: other) != nil
    }

    /// Scrub to an absolute position (waveform drag). Updates published position
    /// immediately so the UI doesn't lag a display-link tick behind the finger.
    func seek(toSeconds seconds: Double) {
        guard loadState == .loaded else { return }
        movePlayhead(toSeconds: seconds)
        releaseLoopIfPassed()
    }

    private func movePlayhead(toSeconds seconds: Double) {
        let clamped = min(max(0, seconds), durationSeconds)
        deck.seek(toSeconds: clamped)
        positionSeconds = clamped
    }

    /// Track tempo before the fader: detected grid first, filename estimate second.
    var baseBPM: Double? { beatgrid?.bpm ?? metadata.bpm }

    /// Effective BPM after the tempo fader, when the track's base BPM is known.
    var effectiveBPM: Double? {
        baseBPM.map { $0 * rate(forTempoPercent: tempoPercent) }
    }

    /// Un-published playhead read straight from the audio thread — used for
    /// phase math so alignment isn't up to a display-link tick stale.
    var playheadSeconds: Double { deck.positionSeconds }

    /// Called ~60Hz by the app to mirror the audio-thread playhead into published state.
    func refresh() {
        deck.reclaimMemory()
        // Publishing redraws the whole deck, so stay quiet while nothing moves.
        let position = deck.positionSeconds
        if !isScratching, position != positionSeconds { positionSeconds = position }
        if isPlaying != deck.isPlaying { isPlaying = deck.isPlaying }
        // Without audio running the last measured peak is stale, so let the meter fall.
        let measured = isPlaying || isScratching ? deck.peakLevel * volume : 0
        let next = meterStep(from: level, measured: measured)
        if next != level { level = next }
    }

    // MARK: - Mixing coach

    /// This deck's state right now, for the coach's recording of a transition.
    func sample(crossfaderGain: Double) -> DeckSample {
        DeckSample(loadID: trackGeneration, isPlaying: deck.isPlaying, position: playheadSeconds,
                   tempoPercent: tempoPercent, volume: volume,
                   eqLow: eqLow, eqMid: eqMid, eqHigh: eqHigh, filter: filter,
                   isLooping: isLooping, beatLoop: beatLoop,
                   gain: crossfaderGain * volume, rms: deck.rmsLevel)
    }

    /// Return to a recorded state, paused. The caller starts the decks, so that two
    /// of them can be started together.
    func restore(_ sample: DeckSample) {
        guard loadState == .loaded else { return }
        pause()
        tempoPercent = sample.tempoPercent
        volume = sample.volume
        eqLow = sample.eqLow
        eqMid = sample.eqMid
        eqHigh = sample.eqHigh
        filter = sample.filter
        if isLooping != sample.isLooping { toggleLoop() }
        movePlayhead(toSeconds: sample.position)
        if let loop = sample.beatLoop { engageLoop(loop) } else { releaseBeatLoop() }
    }

    /// Combined gain set by the mixer (crossfader * volume).
    func applyGain(_ g: Float) { deck.setGain(g) }

    private func pushEQ() {
        deck.setEQ(low: Float(eqLow), mid: Float(eqMid), high: Float(eqHigh))
    }
}
