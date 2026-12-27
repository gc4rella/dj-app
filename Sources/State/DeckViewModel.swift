import SwiftUI

@MainActor
final class DeckViewModel: ObservableObject, Identifiable {
    enum LoadState: Equatable { case empty, loading, loaded, failed(String) }

    let id: String
    private let deck: Deck

    @Published var metadata = TrackMetadata(title: "No Track", artist: "—")
    @Published var loadState: LoadState = .empty
    @Published private(set) var isPlaying = false
    @Published private(set) var isLooping = false
    @Published private(set) var positionSeconds: Double = 0
    @Published private(set) var durationSeconds: Double = 0
    @Published var bins: [WaveformBin] = []
    /// Hot-cue position CUE returns to; set with a long-press on CUE.
    @Published private(set) var cuePointSeconds: Double = 0
    /// Beat map: seeded instantly from filename BPM when present, replaced by
    /// audio analysis once it lands. Nil when neither source knows the tempo.
    @Published private(set) var beatgrid: Beatgrid?
    /// True once `beatgrid` comes from audio analysis (vs. the filename estimate).
    @Published private(set) var beatgridDetected = false

    @Published var tempoPercent: Double = 0 { didSet { deck.setRate(rate(forTempoPercent: tempoPercent)) } }
    @Published var eqLow: Double = 0  { didSet { pushEQ() } }
    @Published var eqMid: Double = 0  { didSet { pushEQ() } }
    @Published var eqHigh: Double = 0 { didSet { pushEQ() } }
    /// Per-deck volume [0,1]; combined with the crossfader by MixerViewModel.
    @Published var volume: Double = 1 { didSet { onVolumeChange?(self) } }

    /// Set by MixerViewModel to recompute combined gain when volume changes.
    var onVolumeChange: ((DeckViewModel) -> Void)?

    init(id: String, deck: Deck) { self.id = id; self.deck = deck }

    /// Bumped per load; async work from a superseded load checks it and bails.
    private var loadGeneration = 0

    func load(track: TrackRef) {
        load(url: track.url, displayTitle: track.title, displayArtist: track.artist)
    }

    func load(url: URL) {
        load(url: url, displayTitle: nil, displayArtist: nil)
    }

    private func load(url: URL, displayTitle: String?, displayArtist: String?) {
        loadState = .loading
        loadGeneration += 1
        let generation = loadGeneration
        Task {
            do {
                let loaded = try await TrackLoader.load(url: url, binsPerSecond: 200)
                guard generation == loadGeneration else { return }
                deck.load(loaded.buffer)
                metadata = loaded.metadata
                if let displayTitle { metadata.title = displayTitle }
                if let displayArtist { metadata.artist = displayArtist }
                bins = loaded.bins
                durationSeconds = loaded.durationSeconds
                positionSeconds = 0
                cuePointSeconds = 0
                isPlaying = false
                beatgrid = loaded.metadata.bpm.map { Beatgrid(bpm: $0, firstBeatOffset: 0) }
                beatgridDetected = false
                loadState = .loaded

                let buffer = loaded.buffer
                let detected = await Task.detached(priority: .utility) {
                    BeatAnalyzer.analyze(buffer: buffer)
                }.value
                guard generation == loadGeneration, let detected else { return }
                beatgrid = detected
                beatgridDetected = true
            } catch {
                guard generation == loadGeneration else { return }
                loadState = .failed(error.localizedDescription)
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

    /// One-tap SYNC: match tempo to the other deck's effective BPM (clamped to
    /// fader range), then align beat phase when both decks are playing.
    func sync(to other: DeckViewModel) {
        guard let mine = baseBPM, let target = other.effectiveBPM, mine > 0 else { return }
        tempoPercent = min(max((target / mine - 1) * 100, -8), 8)
        phaseAlign(to: other)
    }

    /// Shift the playhead by the wrapped beat-phase difference (≤ half a beat,
    /// nearest direction) so both decks' beats land together. Requires both
    /// grids and both decks audibly playing — aligning a paused deck is
    /// meaningless because its phase is fixed by when play is pressed.
    private func phaseAlign(to other: DeckViewModel) {
        guard isPlaying, other.isPlaying,
              let grid = beatgrid, let otherGrid = other.beatgrid else { return }
        var deltaBeats = otherGrid.beatPhase(at: other.playheadSeconds)
                       - grid.beatPhase(at: playheadSeconds)
        if deltaBeats > 0.5 { deltaBeats -= 1 } else if deltaBeats < -0.5 { deltaBeats += 1 }
        seek(toSeconds: playheadSeconds + deltaBeats * grid.secondsPerBeat)
    }

    /// SYNC is meaningful only when both decks know their BPM.
    func canSync(to other: DeckViewModel) -> Bool {
        loadState == .loaded && baseBPM != nil && other.effectiveBPM != nil
    }

    /// Scrub to an absolute position (waveform drag). Updates published position
    /// immediately so the UI doesn't lag a display-link tick behind the finger.
    func seek(toSeconds seconds: Double) {
        guard loadState == .loaded else { return }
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
        if !isScratching { positionSeconds = deck.positionSeconds }
        if isPlaying != deck.isPlaying { isPlaying = deck.isPlaying }
    }

    /// Combined gain set by the mixer (crossfader * volume).
    func applyGain(_ g: Float) { deck.setGain(g) }

    private func pushEQ() {
        deck.setEQ(low: Float(eqLow), mid: Float(eqMid), high: Float(eqHigh))
    }
}
