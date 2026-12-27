import SwiftUI

/// How a compact deck gives up height on short phones, so that CUE and PLAY stay
/// on screen without scrolling.
struct CompactDeckLayout: Equatable {
    var platterSize: CGFloat = 148
    /// The deck selector above already names the track, so short screens drop the header.
    var showsHeader = true
    var waveformHeight: CGFloat = 88

    /// Screen height at which a compact deck fits with everything at full size.
    private static let fullHeight: CGFloat = 754

    init() {}

    init(screenHeight: CGFloat) {
        var missing = max(0, Self.fullHeight - screenHeight)
        if missing > 50 {
            showsHeader = false
            waveformHeight = 78
            missing -= 60
        }
        platterSize = min(148, max(96, 148 - missing))
    }
}

struct DeckView: View {
    @ObservedObject var deck: DeckViewModel
    /// Opposite deck, enables the SYNC pad.
    var syncWith: DeckViewModel?
    var compact: Bool = false
    var compactLayout = CompactDeckLayout()
    var onBrowse: () -> Void

    @State private var showElapsed = false
    @State private var nudgePressActive = false

    private var accent: Color { DJ.accent(forDeckID: deck.id) }
    private var loaded: Bool { deck.loadState == .loaded }
    private var showsHeader: Bool { !compact || compactLayout.showsHeader }

    var body: some View {
        VStack(spacing: compact ? 6 : 10) {
            if showsHeader { header }
            readouts
            loadStatus
            platter
            tempo
            eq
            controls
        }
        .padding(compact ? 6 : 12)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(LinearGradient(colors: [DJ.panel, DJ.background],
                                     startPoint: .top, endPoint: .bottom))
        )
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(DJ.edge, lineWidth: 1))
        // LED strip along the top: the deck's identity, brighter while playing.
        .overlay(alignment: .top) {
            if showsHeader {   // otherwise the loop button sits right there
                Capsule().fill(accent.opacity(deck.isPlaying ? 1 : 0.35))
                    .frame(width: 56, height: 3)
                    .shadow(color: accent.opacity(deck.isPlaying ? 0.9 : 0), radius: 4)
                    .offset(y: 5)
                    .animation(.easeOut(duration: 0.25), value: deck.isPlaying)
            }
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text(deck.id)
                .font(.system(size: compact ? 11 : 13, weight: .black, design: .monospaced))
                .foregroundStyle(accent)
                .frame(width: compact ? 18 : 22, height: compact ? 18 : 22)
                .background(RoundedRectangle(cornerRadius: 5).stroke(accent.opacity(0.7), lineWidth: 1))
            VStack(alignment: .leading, spacing: 1) {
                Text(deck.metadata.title)
                    .font(compact ? .caption.weight(.semibold) : .headline)
                    .foregroundStyle(.white).lineLimit(1)
                if !compact {
                    Text(deck.metadata.artist).font(.caption).foregroundStyle(DJ.textDim).lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            browseButton
        }
    }

    private var browseButton: some View {
        Button(action: onBrowse) {
            Image(systemName: "music.note.list")
                .font(.system(size: compact ? 13 : 15, weight: .medium))
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .background(RoundedRectangle(cornerRadius: 6).fill(DJ.panelRaised))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(DJ.edge, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Load a track into deck \(deck.id)")
    }

    /// BPM + time as LED windows. Tapping the time flips elapsed/remaining.
    private var readouts: some View {
        HStack(spacing: 6) {
            // `~` marks a filename estimate; drops once audio analysis confirms.
            LEDReadout(text: bpmString, color: accent)
                .opacity(deck.effectiveBPM == nil ? 0.45 : deck.beatgridDetected ? 1 : 0.65)
            Spacer(minLength: 0)
            BeatLoopControl(deck: deck, accent: accent).frame(maxWidth: 150, maxHeight: 36)
            Spacer(minLength: 0)
            Button {
                showElapsed.toggle()
                Haptics.detent()
            } label: {
                LEDReadout(text: loaded ? timeString : "--:--", color: .green)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(showElapsed ? "Elapsed time" : "Remaining time")
            .accessibilityValue(loaded ? timeString : "No track loaded")
        }
    }

    private var platter: some View {
        ZStack {
            PlatterView(positionSeconds: deck.positionSeconds,
                        isPlaying: deck.isPlaying, artwork: nil,
                        size: compact ? compactLayout.platterSize : 220,
                        accent: accent,
                        progress: deck.durationSeconds > 0 ? deck.positionSeconds / deck.durationSeconds : 0,
                        onScratchBegan: { deck.beginScratch() },
                        onScratch: { deck.scratch(bySeconds: $0) },
                        onScratchEnded: { deck.endScratch() })
                .opacity(loaded ? 1 : 0.42)
            if showsLoadButton {
                Button(action: onBrowse) {
                    Label("Load track", systemImage: "plus")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 44)
                        .background(DJ.panelRaised.opacity(0.96), in: RoundedRectangle(cornerRadius: 6))
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(accent.opacity(0.7), lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity)
        .overlay(alignment: .topTrailing) {
            if !showsHeader { browseButton }
        }
    }

    /// Tempo fader with pitch-bend buttons: hold − / + to nudge beats into phase.
    private var tempo: some View {
        HStack(spacing: compact ? 4 : 6) {
            nudgeButton(direction: -1, symbol: "minus")
            Slider(value: $deck.tempoPercent, in: -8...8)
                .tint(accent.opacity(0.8))
            nudgeButton(direction: 1, symbol: "plus")
            if !compact {
                Text(String(format: "%+.1f", deck.tempoPercent))
                    .font(.system(.caption2, design: .monospaced)).foregroundStyle(.white)
                    .frame(width: 34)
                    .onTapGesture(count: 2) { deck.tempoPercent = 0; Haptics.detent() }
            }
        }
    }

    private func nudgeButton(direction: Double, symbol: String) -> some View {
        Button {
            guard !nudgePressActive else {
                nudgePressActive = false
                return
            }
            pulseNudge(direction: direction)
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .background(RoundedRectangle(cornerRadius: 5).fill(DJ.panelRaised))
                .overlay(RoundedRectangle(cornerRadius: 5).stroke(DJ.edge, lineWidth: 1))
        }
            .buttonStyle(.plain)
            .disabled(!loaded)
            .opacity(loaded ? 1 : 0.35)
            .onLongPressGesture(minimumDuration: .infinity) {} onPressingChanged: { pressing in
                if pressing { nudgePressActive = true }
                deck.nudge(active: pressing, direction: direction)
                if pressing { Haptics.detent() }
            }
            .accessibilityLabel(direction < 0 ? "Slow deck temporarily" : "Speed deck temporarily")
    }

    private var eq: some View {
        HStack(spacing: compact ? 6 : 18) {
            KnobView(value: $deck.eqHigh, label: "HIGH", accent: accent)
            KnobView(value: $deck.eqMid, label: "MID", accent: accent)
            KnobView(value: $deck.eqLow, label: "LOW", accent: accent)
            KnobView(value: $deck.filter, range: -1...1, label: "FILTER", accent: accent)
        }
    }

    private var controls: some View {
        HStack(spacing: compact ? 6 : 14) {
            TransportControls(deck: deck, syncWith: syncWith, accent: accent, compact: compact)
            FaderView(value: $deck.volume, label: "VOL", accent: accent)
                .frame(width: compact ? 28 : 44)
            LevelMeter(level: deck.level).frame(width: 6)
        }
        .frame(height: compact ? 74 : 96)
    }

    private var loadStatus: some View {
        Group {
            switch deck.loadState {
            case .loading:
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small).tint(.white)
                    TechLabel(text: "ANALYZING")
                }
            case .failed(let message):
                Text(message).font(.caption2).foregroundStyle(.red).lineLimit(1)
            case .loaded:
                TrackOverview(deck: deck)
            case .empty:
                Color.clear
            }
        }
        .frame(height: 18)
    }

    private var timeString: String {
        let t = showElapsed ? deck.positionSeconds : max(0, deck.durationSeconds - deck.positionSeconds)
        return String(format: "%@%01d:%02d", showElapsed ? "" : "-", Int(t) / 60, Int(t) % 60)
    }

    private var bpmString: String {
        guard let bpm = deck.effectiveBPM else { return "---.- BPM" }
        return String(format: "%@%.1f BPM", deck.beatgridDetected ? "" : "~", bpm)
    }

    private var showsLoadButton: Bool {
        switch deck.loadState {
        case .empty, .failed: true
        case .loading, .loaded: false
        }
    }

    private func pulseNudge(direction: Double) {
        deck.nudge(active: true, direction: direction)
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(140))
            deck.nudge(active: false, direction: direction)
        }
    }
}
