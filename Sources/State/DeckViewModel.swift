import SwiftUI

@MainActor
final class DeckViewModel: ObservableObject, Identifiable {
    enum LoadState: Equatable { case empty, loading, loaded, failed(String) }

    let id: String
    private let deck: Deck

    @Published var metadata = TrackMetadata(title: "No Track", artist: "—")
    @Published var loadState: LoadState = .empty
    @Published private(set) var isPlaying = false
    @Published private(set) var positionSeconds: Double = 0
    @Published private(set) var durationSeconds: Double = 0
    @Published var bins: [WaveformBin] = []

    @Published var tempoPercent: Double = 0 { didSet { deck.setRate(rate(forTempoPercent: tempoPercent)) } }
    @Published var eqLow: Double = 0  { didSet { pushEQ() } }
    @Published var eqMid: Double = 0  { didSet { pushEQ() } }
    @Published var eqHigh: Double = 0 { didSet { pushEQ() } }
    /// Per-deck volume [0,1]; combined with the crossfader by MixerViewModel.
    @Published var volume: Double = 1 { didSet { onVolumeChange?(self) } }

    /// Set by MixerViewModel to recompute combined gain when volume changes.
    var onVolumeChange: ((DeckViewModel) -> Void)?

    init(id: String, deck: Deck) { self.id = id; self.deck = deck }

    func load(url: URL) {
        loadState = .loading
        Task {
            do {
                let loaded = try await TrackLoader.load(url: url, binsPerSecond: 200)
                deck.load(loaded.buffer)
                metadata = loaded.metadata
                bins = loaded.bins
                durationSeconds = loaded.durationSeconds
                positionSeconds = 0
                isPlaying = false
                loadState = .loaded
            } catch {
                loadState = .failed(String(describing: error))
            }
        }
    }

    func togglePlay() {
        guard loadState == .loaded else { return }
        if deck.isPlaying { deck.pause() } else { deck.play() }
        isPlaying = deck.isPlaying
    }

    func cue() { deck.cueToStart(); deck.pause(); isPlaying = false; positionSeconds = 0 }

    /// Called ~60Hz by the app to mirror the audio-thread playhead into published state.
    func refresh() {
        positionSeconds = deck.positionSeconds
        if isPlaying != deck.isPlaying { isPlaying = deck.isPlaying }
    }

    /// Combined gain set by the mixer (crossfader * volume).
    func applyGain(_ g: Float) { deck.setGain(g) }

    private func pushEQ() {
        deck.setEQ(low: Float(eqLow), mid: Float(eqMid), high: Float(eqHigh))
    }
}
