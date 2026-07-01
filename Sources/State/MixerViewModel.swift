import SwiftUI

@MainActor
final class MixerViewModel: ObservableObject {
    @Published var crossfader: Double = 0.5 { didSet { applyGains() } }

    private let deckA: DeckViewModel
    private let deckB: DeckViewModel

    init(deckA: DeckViewModel, deckB: DeckViewModel) {
        self.deckA = deckA
        self.deckB = deckB
        deckA.onVolumeChange = { [weak self] _ in self?.applyGains() }
        deckB.onVolumeChange = { [weak self] _ in self?.applyGains() }
        applyGains()
    }

    /// Combine equal-power crossfade with each deck's own volume and push to the audio gains.
    func applyGains() {
        let g = crossfadeGains(crossfader)
        deckA.applyGain(g.a * Float(deckA.volume))
        deckB.applyGain(g.b * Float(deckB.volume))
    }
}
