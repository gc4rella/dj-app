import SwiftUI
import QuartzCore

@MainActor
final class AppModel: ObservableObject {
    let graph = AudioGraph()
    let deckA: DeckViewModel
    let deckB: DeckViewModel
    var mixer: MixerViewModel
    let library = LibraryViewModel()

    @Published var engineError: String?

    #if os(iOS)
    private var displayLink: CADisplayLink?
    #else
    // Plain macOS (non-Catalyst) has no CADisplayLink; used only by the macOS unit-test
    // destination. A Timer gives the same ~60Hz refresh() ticking for that build.
    private var displayLink: Timer?
    #endif

    init() {
        deckA = DeckViewModel(id: "A", deck: graph.deckA)
        deckB = DeckViewModel(id: "B", deck: graph.deckB)
        mixer = MixerViewModel(deckA: deckA, deckB: deckB)
    }

    func startAudioAndTicker() {
        guard displayLink == nil else { return }
        do { try graph.start() } catch { engineError = "Audio engine failed to start: \(error.localizedDescription)" }
        #if os(iOS)
        let link = CADisplayLink(target: self, selector: #selector(tick))
        link.add(to: .main, forMode: .common)
        displayLink = link
        #else
        let timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        displayLink = timer
        #endif
    }

    @objc private func tick() {
        deckA.refresh()
        deckB.refresh()
    }
}
