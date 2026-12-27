import SwiftUI

/// Phone-landscape performance view: both decks and the full mixer on one screen,
/// so nothing needed mid-mix is behind a deck switch or a scroll.
struct LandscapeConsole: View {
    let deckA: DeckViewModel
    let deckB: DeckViewModel
    @ObservedObject var mixer: MixerViewModel
    let coach: CoachModel
    var size: CGSize
    var onBrowse: (DeckViewModel) -> Void
    var onListen: () -> Void

    private let mixerWidth: CGFloat = 196
    /// Gives way on the narrowest phones so both transport rows keep full-size buttons.
    private var crossfaderWidth: CGFloat { min(mixerWidth, size.width - 500) }

    static func fits(_ size: CGSize) -> Bool {
        size.width >= 600 && size.height < 500
    }

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 8) {
                ConsoleHeader(deck: deckA, mirrored: false) { onBrowse(deckA) }
                Button(action: onListen) {
                    Image(systemName: "play.rectangle.fill")
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 36)
                        .background(Color.red.opacity(0.86), in: RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Open the YouTube player")
                CoachButton(coach: coach, height: 36)
                ConsoleHeader(deck: deckB, mirrored: true) { onBrowse(deckB) }
            }
            .frame(height: 36)

            HStack(spacing: 8) {
                TrackOverview(deck: deckA)
                TrackOverview(deck: deckB)
            }
            .frame(height: 16)

            VStack(spacing: 2) {
                DeckWaveform(deck: deckA, color: DJ.accentA)
                DeckWaveform(deck: deckB, color: DJ.accentB)
            }
            .frame(height: size.height >= 370 ? 64 : 52)
            .clipShape(RoundedRectangle(cornerRadius: 6))

            HStack(spacing: 8) {
                TempoColumn(deck: deckA, other: deckB)
                JogDisplay(deck: deckA)
                HStack(spacing: 4) {
                    ChannelKnobs(deck: deckA)
                    ChannelFader(deck: deckA, mirrored: false)
                    ChannelFader(deck: deckB, mirrored: true)
                    ChannelKnobs(deck: deckB)
                }
                .frame(width: mixerWidth)
                JogDisplay(deck: deckB)
                TempoColumn(deck: deckB, other: deckA)
            }
            .frame(maxHeight: .infinity)

            HStack(spacing: 8) {
                HStack(spacing: 8) {
                    TransportControls(deck: deckA, accent: DJ.accentA, compact: true)
                    BeatLoopControl(deck: deckA, accent: DJ.accentA)
                }
                .frame(maxWidth: .infinity)
                CrossfaderView(value: $mixer.crossfader).frame(width: crossfaderWidth)
                HStack(spacing: 8) {
                    BeatLoopControl(deck: deckB, accent: DJ.accentB)
                    TransportControls(deck: deckB, accent: DJ.accentB, compact: true)
                }
                .frame(maxWidth: .infinity)
            }
            .frame(height: 46)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        #if os(iOS)
        // The crossfader sits by the home indicator: ask for a second swipe before leaving.
        .defersSystemGestures(on: .bottom)
        #endif
    }
}

private struct ConsoleHeader: View {
    @ObservedObject var deck: DeckViewModel
    var mirrored: Bool
    var onBrowse: () -> Void

    var body: some View {
        Button(action: onBrowse) {
            HStack(spacing: 8) {
                if !mirrored { badge }
                VStack(alignment: mirrored ? .trailing : .leading, spacing: 0) {
                    Text(deck.metadata.title)
                        .font(.caption.weight(.semibold)).foregroundStyle(.white)
                    Text(subtitle)
                        .font(.caption2).foregroundStyle(failed ? .red : DJ.textDim)
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: mirrored ? .trailing : .leading)
                if mirrored { badge }
            }
            .padding(.horizontal, 6)
            .frame(maxHeight: .infinity)
            .background(DJ.panel, in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Load a track into deck \(deck.id)")
        .accessibilityValue(deck.metadata.title)
    }

    private var badge: some View {
        Image(systemName: "music.note.list")
            .font(.caption.weight(.bold))
            .foregroundStyle(DJ.accent(forDeckID: deck.id))
            .frame(width: 28)
    }

    private var failed: Bool {
        if case .failed = deck.loadState { true } else { deck.loadError != nil }
    }

    private var subtitle: String {
        switch deck.loadState {
        case .empty: "Tap to load"
        case .loading: "Loading…"
        case .failed(let message): message
        case .loaded: deck.loadError ?? deck.metadata.artist
        }
    }
}

private struct TempoColumn: View {
    @ObservedObject var deck: DeckViewModel
    @ObservedObject var other: DeckViewModel

    private var accent: Color { DJ.accent(forDeckID: deck.id) }

    var body: some View {
        let canSync = deck.canSync(to: other)
        VStack(spacing: 3) {
            Button {
                deck.sync(to: other); Haptics.success()
            } label: {
                Text("SYNC")
                    .font(.caption2.weight(.bold)).foregroundStyle(accent)
                    .frame(width: 46, height: 34)
                    .background(DJ.panelRaised, in: RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(accent.opacity(0.6), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .disabled(!canSync)
            .opacity(canSync ? 1 : 0.35)
            .accessibilityLabel("Sync deck \(deck.id)")
            BendButton(deck: deck, direction: 1)
            TempoFader(percent: $deck.tempoPercent, accent: accent)
            BendButton(deck: deck, direction: -1)
        }
        .frame(width: 46)
    }
}

/// Hold to push or drag the beat into line; the tempo returns on release.
private struct BendButton: View {
    let deck: DeckViewModel
    var direction: Double

    @GestureState private var held = false

    var body: some View {
        Image(systemName: direction > 0 ? "plus" : "minus")
            .font(.caption.weight(.bold))
            .foregroundStyle(.white)
            .frame(width: 46, height: 30)
            .background(held ? DJ.accent(forDeckID: deck.id).opacity(0.5) : DJ.panelRaised,
                        in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).updating($held) { _, state, _ in state = true })
            // GestureState also resets when the system cancels the touch, so a bend can't stick.
            .onChange(of: held) { _, pressing in
                deck.nudge(active: pressing, direction: direction)
                if pressing { Haptics.detent() }
            }
            .onDisappear { deck.nudge(active: false, direction: direction) }
            .accessibilityElement()
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel(direction > 0 ? "Speed deck \(deck.id) temporarily"
                                              : "Slow deck \(deck.id) temporarily")
            .accessibilityAction {
                deck.nudge(active: true, direction: direction)
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(140))
                    deck.nudge(active: false, direction: direction)
                }
            }
    }
}

/// Jog wheel with the numbers a DJ watches in its hub.
private struct JogDisplay: View {
    @ObservedObject var deck: DeckViewModel

    private var accent: Color { DJ.accent(forDeckID: deck.id) }
    private var loaded: Bool { deck.loadState == .loaded }

    var body: some View {
        GeometryReader { geo in
            let diameter = min(geo.size.width, geo.size.height)
            PlatterView(positionSeconds: deck.positionSeconds,
                        isPlaying: deck.isPlaying, artwork: nil,
                        size: diameter, accent: accent,
                        progress: deck.durationSeconds > 0 ? deck.positionSeconds / deck.durationSeconds : 0,
                        onScratchBegan: { deck.beginScratch() },
                        onScratch: { deck.scratch(bySeconds: $0) },
                        onScratchEnded: { deck.endScratch() })
                .overlay { hub(diameter: diameter * 0.62).allowsHitTesting(false) }
                .opacity(loaded ? 1 : 0.42)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Deck \(deck.id) jog wheel")
        .accessibilityValue("\(bpm) BPM, \(remaining) remaining")
    }

    private func hub(diameter: CGFloat) -> some View {
        VStack(spacing: 0) {
            Text(String(format: "%+.1f%%", deck.tempoPercent))
                .font(.system(size: diameter * 0.11, design: .monospaced))
                .foregroundStyle(DJ.textDim)
            Text(bpm)
                .font(.system(size: diameter * 0.24, weight: .bold, design: .monospaced))
                .foregroundStyle(accent)
            Text(clock(deck.positionSeconds))
                .font(.system(size: diameter * 0.13, design: .monospaced))
                .foregroundStyle(.white.opacity(0.7))
            Text(remaining)
                .font(.system(size: diameter * 0.13, weight: .semibold, design: .monospaced))
                .foregroundStyle(.white)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .frame(width: diameter, height: diameter)
        .background(DJ.inset, in: Circle())
        .overlay(Circle().stroke(DJ.edge, lineWidth: 1))
    }

    /// `~` marks a filename estimate, as on the portrait deck.
    private var bpm: String {
        guard let bpm = deck.effectiveBPM else { return "---.-" }
        return String(format: "%@%.1f", deck.beatgridDetected ? "" : "~", bpm)
    }

    private var remaining: String {
        "-" + clock(max(0, deck.durationSeconds - deck.positionSeconds))
    }

    private func clock(_ seconds: Double) -> String {
        String(format: "%d:%02d", Int(seconds) / 60, Int(seconds) % 60)
    }
}

private struct ChannelKnobs: View {
    @ObservedObject var deck: DeckViewModel

    var body: some View {
        let accent = DJ.accent(forDeckID: deck.id)
        VStack(spacing: 0) {
            KnobView(value: $deck.filter, range: -1...1, label: "FILTER", accent: accent, size: 28, spacing: 0)
            Spacer(minLength: 0)
            KnobView(value: $deck.eqHigh, label: "HIGH", accent: accent, size: 28, spacing: 0)
            Spacer(minLength: 0)
            KnobView(value: $deck.eqMid, label: "MID", accent: accent, size: 28, spacing: 0)
            Spacer(minLength: 0)
            KnobView(value: $deck.eqLow, label: "LOW", accent: accent, size: 28, spacing: 0)
        }
    }
}

private struct ChannelFader: View {
    @ObservedObject var deck: DeckViewModel
    var mirrored: Bool

    var body: some View {
        HStack(spacing: 3) {
            if mirrored { meter }
            FaderView(value: $deck.volume, accent: DJ.accent(forDeckID: deck.id))
                .accessibilityLabel("Deck \(deck.id) volume")
            if !mirrored { meter }
        }
    }

    private var meter: some View { LevelMeter(level: deck.level).frame(width: 7) }
}
