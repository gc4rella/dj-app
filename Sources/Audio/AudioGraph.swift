import AVFAudio
import AudioToolbox
import Foundation

/// Owns the engine, audio session, and the two decks. Each deck runs EQ -> gain into a
/// master mixer, then a peak limiter, so two loud tracks can't clip the output.
final class AudioGraph: @unchecked Sendable {
    let engine: AVAudioEngine
    let deckA = Deck()
    let deckB = Deck()
    private let master = AVAudioMixerNode()
    private let limiter = AVAudioUnitEffect(audioComponentDescription: AudioComponentDescription(
        componentType: kAudioUnitType_Effect,
        componentSubType: kAudioUnitSubType_PeakLimiter,
        componentManufacturer: kAudioUnitManufacturer_Apple,
        componentFlags: 0, componentFlagsMask: 0))
    private let format = AVAudioFormat(commonFormat: .pcmFormatFloat32,
                                       sampleRate: EngineFormat.sampleRate,
                                       channels: AVAudioChannelCount(EngineFormat.channelCount),
                                       interleaved: false)!

    /// Called on the main actor when the engine could not be brought back after the
    /// system stopped it.
    var onRestartFailure: (@MainActor @Sendable (Error) -> Void)?
    /// False while the app has deliberately let the engine sleep. Main thread only.
    private var shouldRun = false

    /// Tests pass an engine already set to offline rendering: wiring reaches for the main
    /// mixer, which opens the sound hardware on an ordinary engine.
    init(engine: AVAudioEngine = AVAudioEngine()) {
        self.engine = engine
        configureSession()
        engine.attach(master)
        engine.attach(limiter)
        engine.connect(master, to: limiter, format: format)
        engine.connect(limiter, to: engine.mainMixerNode, format: format)
        // Fast enough to catch a kick drum, with a short release to avoid pumping.
        AudioUnitSetParameter(limiter.audioUnit, kLimiterParam_AttackTime, kAudioUnitScope_Global, 0, 0.002, 0)
        AudioUnitSetParameter(limiter.audioUnit, kLimiterParam_DecayTime, kAudioUnitScope_Global, 0, 0.05, 0)
        attachAndConnect(deckA)
        attachAndConnect(deckB)
        observeNotifications()
    }

    private func attachAndConnect(_ deck: Deck) {
        engine.attach(deck.sourceNode)
        engine.attach(deck.eq)
        engine.attach(deck.gain)
        engine.connect(deck.sourceNode, to: deck.eq, format: format)
        engine.connect(deck.eq, to: deck.gain, format: format)
        engine.connect(deck.gain, to: master, format: format)
        deck.installMeter()
    }

    private func configureSession() {
        #if !targetEnvironment(macCatalyst) && os(iOS)
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: [])
        try? session.setActive(true)
        #endif
    }

    /// Start the engine, or bring it back if the system stopped it. Safe to call when
    /// it is already running. Decks keep their positions, so playback carries on.
    func start() throws {
        shouldRun = true
        guard !engine.isRunning else { return }
        #if !targetEnvironment(macCatalyst) && os(iOS)
        try AVAudioSession.sharedInstance().setActive(true)
        #endif
        engine.prepare()
        try engine.start()
    }

    /// Let the engine sleep, for example in the background with nothing playing.
    func suspend() {
        shouldRun = false
        engine.pause()
    }

    /// Notifications arrive on arbitrary threads, some from inside the engine itself.
    private func restartIfNeeded() {
        Task { @MainActor [weak self] in
            guard let self, self.shouldRun else { return }
            do { try self.start() } catch { self.onRestartFailure?(error) }
        }
    }

    deinit { NotificationCenter.default.removeObserver(self) }

    private func observeNotifications() {
        // Posted when the output changes (headphones, speaker, sample rate); the engine
        // has already stopped itself by then.
        NotificationCenter.default.addObserver(self, selector: #selector(handleConfigurationChange(_:)),
                                               name: .AVAudioEngineConfigurationChange, object: engine)
        #if !targetEnvironment(macCatalyst) && os(iOS)
        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(handleInterruption(_:)),
                       name: AVAudioSession.interruptionNotification, object: nil)
        nc.addObserver(self, selector: #selector(handleRouteChange(_:)),
                       name: AVAudioSession.routeChangeNotification, object: nil)
        #endif
    }

    @objc private func handleInterruption(_ note: Notification) {
        #if !targetEnvironment(macCatalyst) && os(iOS)
        guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
        switch type {
        // The decks stay paused afterwards; restarting the music is the DJ's call.
        case .began: deckA.pause(); deckB.pause()
        case .ended: restartIfNeeded()
        @unknown default: break
        }
        #endif
    }

    @objc private func handleConfigurationChange(_ note: Notification) { restartIfNeeded() }

    @objc private func handleRouteChange(_ note: Notification) {
        #if !targetEnvironment(macCatalyst) && os(iOS)
        guard let info = note.userInfo,
              let raw = info[AVAudioSessionRouteChangeReasonKey] as? UInt,
              let reason = AVAudioSession.RouteChangeReason(rawValue: raw) else { return }
        if reason == .oldDeviceUnavailable { deckA.pause(); deckB.pause() }
        #endif
    }
}
