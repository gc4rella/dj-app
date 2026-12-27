import AVFAudio
import Foundation

/// Owns the engine, audio session, and the two decks; wires each deck -> EQ -> gain -> main mixer.
final class AudioGraph: @unchecked Sendable {
    let engine = AVAudioEngine()
    let deckA = Deck()
    let deckB = Deck()

    init() {
        configureSession()
        attachAndConnect(deckA)
        attachAndConnect(deckB)
        observeNotifications()
    }

    private func attachAndConnect(_ deck: Deck) {
        let format = AVAudioFormat(commonFormat: .pcmFormatFloat32,
                                   sampleRate: EngineFormat.sampleRate,
                                   channels: AVAudioChannelCount(EngineFormat.channelCount),
                                   interleaved: false)!
        engine.attach(deck.sourceNode)
        engine.attach(deck.eq)
        engine.attach(deck.gain)
        engine.connect(deck.sourceNode, to: deck.eq, format: format)
        engine.connect(deck.eq, to: deck.gain, format: format)
        engine.connect(deck.gain, to: engine.mainMixerNode, format: format)
        deck.installMeter()
    }

    private func configureSession() {
        #if !targetEnvironment(macCatalyst) && os(iOS)
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: [])
        try? session.setActive(true)
        #endif
    }

    func start() throws {
        engine.prepare()
        try engine.start()
    }

    func stop() { engine.stop() }

    deinit { NotificationCenter.default.removeObserver(self) }

    private func observeNotifications() {
        #if !targetEnvironment(macCatalyst) && os(iOS)
        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(handleInterruption(_:)),
                       name: AVAudioSession.interruptionNotification, object: nil)
        nc.addObserver(self, selector: #selector(handleRouteChange(_:)),
                       name: AVAudioSession.routeChangeNotification, object: nil)
        #endif
    }

    @objc private func handleInterruption(_ note: Notification) {
        deckA.pause(); deckB.pause()
    }

    @objc private func handleRouteChange(_ note: Notification) {
        #if !targetEnvironment(macCatalyst) && os(iOS)
        guard let info = note.userInfo,
              let raw = info[AVAudioSessionRouteChangeReasonKey] as? UInt,
              let reason = AVAudioSession.RouteChangeReason(rawValue: raw) else { return }
        if reason == .oldDeviceUnavailable { deckA.pause(); deckB.pause() }
        #endif
    }
}
