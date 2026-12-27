import SwiftUI
import QuartzCore

@MainActor
final class AppModel: ObservableObject {
    let graph = AudioGraph()
    let deckA: DeckViewModel
    let deckB: DeckViewModel
    var mixer: MixerViewModel
    let library = LibraryViewModel()
    let coach: CoachModel

    @Published var engineError: String?
    private var didLoadBundledDefaults = false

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
        let mixer = MixerViewModel(deckA: deckA, deckB: deckB)
        self.mixer = mixer
        coach = CoachModel(deckA: deckA, deckB: deckB, mixer: mixer)
    }

    func startAudioAndTicker() {
        guard displayLink == nil else { return }
        do { try graph.start() } catch { engineError = "Audio engine failed to start: \(error.localizedDescription)" }
        loadBundledDefaultsIfNeeded()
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

    /// Give a first launch two playable decks without starting audio unexpectedly.
    private func loadBundledDefaultsIfNeeded() {
        guard !didLoadBundledDefaults else { return }
        didLoadBundledDefaults = true
        let bundled = library.tracks.filter(\.isBundled)
        if let first = bundled.first { deckA.load(track: first) }
        if bundled.count > 1 { deckB.load(track: bundled[1]) }
    }

    func pauseAllDecks() {
        deckA.pause()
        deckB.pause()
    }

    @objc private func tick() {
        deckA.refresh()
        deckB.refresh()
        coach.tick()
    }

    #if DEBUG
    /// Test hook: `DJ_AUTOLOAD=1` loads the first two library tracks into the decks
    /// (`DJ_AUTOPLAY=1` also starts them), so automated runs can exercise the
    /// playback path without UI-driving the library sheet.
    func autoloadIfRequested() {
        let env = ProcessInfo.processInfo.environment
        guard env["DJ_AUTOLOAD"] == "1" else { return }
        let refs = library.tracks
        if let a = refs.first { deckA.load(track: a) }
        if refs.count > 1 { deckB.load(track: refs[1]) }
        guard env["DJ_AUTOPLAY"] == "1" else { return }
        Task { @MainActor in
            while deckA.loadState == .loading || deckB.loadState == .loading {
                try? await Task.sleep(for: .milliseconds(100))
            }
            deckA.togglePlay()
            deckB.togglePlay()
        }
    }
    #endif
}
