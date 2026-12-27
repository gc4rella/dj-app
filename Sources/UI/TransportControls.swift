import SwiftUI

struct TransportControls: View {
    @ObservedObject var deck: DeckViewModel
    /// The opposite deck, for one-tap tempo SYNC.
    var syncWith: DeckViewModel?
    var accent: Color = DJ.accentA
    var compact: Bool = false

    @State private var cueLongPressHandled = false

    private var loaded: Bool { deck.loadState == .loaded }
    private var padW: CGFloat { compact ? 36 : 46 }
    private var playD: CGFloat { compact ? 44 : 52 }

    var body: some View {
        HStack(spacing: compact ? 6 : 10) {
            // CUE: tap returns to the cue point, hold sets it here.
            cueButton

            Button {
                deck.togglePlay(); Haptics.tap()
            } label: {
                Image(systemName: deck.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: compact ? 15 : 18, weight: .bold))
                    .foregroundStyle(deck.isPlaying ? Color.black : accent)
                    .frame(width: playD, height: playD)
                    .background(Circle().fill(deck.isPlaying ? AnyShapeStyle(accent) : AnyShapeStyle(DJ.panelRaised)))
                    .overlay(Circle().stroke(deck.isPlaying ? accent : DJ.edge, lineWidth: 1.5))
                    .shadow(color: deck.isPlaying ? accent.opacity(0.6) : .clear, radius: 8)
            }
            .buttonStyle(.plain)
            .disabled(!loaded)
            .opacity(loaded ? 1 : 0.35)
            .accessibilityLabel(deck.isPlaying ? "Pause deck \(deck.id)" : "Play deck \(deck.id)")

            // Repeats the whole track; BeatLoopControl handles musical loops.
            Button {
                deck.toggleLoop(); Haptics.tap()
            } label: {
                padLabel(Image(systemName: "repeat"), lit: deck.isLooping)
            }
            .buttonStyle(.plain)
            .disabled(!loaded)
            .opacity(loaded ? 1 : 0.35)
            .accessibilityLabel("Repeat track")
            .accessibilityValue(deck.isLooping ? "On" : "Off")

            // SYNC: match tempo to the other deck.
            if let other = syncWith {
                padButton(label: "SYNC", lit: false, enabled: deck.canSync(to: other)) {
                        deck.sync(to: other); Haptics.success()
                }
            }
        }
    }

    private var cueButton: some View {
        Button {
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(1))
                if cueLongPressHandled {
                    cueLongPressHandled = false
                } else {
                    deck.cue()
                    Haptics.tap()
                }
            }
        } label: {
            padLabel(Text("CUE"), lit: false)
        }
        .buttonStyle(.plain)
        .disabled(!loaded)
        .opacity(loaded ? 1 : 0.35)
        .onLongPressGesture(minimumDuration: 0.4, maximumDistance: 20) {
            guard loaded else { return }
            cueLongPressHandled = true
            deck.setCuePoint()
            Haptics.success()
        } onPressingChanged: { pressing in
            guard !pressing else { return }
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(100))
                cueLongPressHandled = false
            }
        }
        .accessibilityLabel("Cue deck \(deck.id)")
        .accessibilityAction(named: "Set cue point") {
            deck.setCuePoint()
        }
    }

    private func padButton(label: String, lit: Bool, enabled: Bool,
                           action: @escaping () -> Void) -> some View {
        Button(action: action) {
            padLabel(Text(label), lit: lit)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.35)
        .accessibilityLabel(label.capitalized)
    }

    private func padLabel(_ content: some View, lit: Bool) -> some View {
        content
            .font(.caption2.weight(.bold))
            .foregroundStyle(lit ? accent : Color(white: 0.8))
            .frame(width: padW, height: 44)
            .background(RoundedRectangle(cornerRadius: 6).fill(DJ.panelRaised))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(DJ.edge, lineWidth: 1))
            .contentShape(RoundedRectangle(cornerRadius: 6))
    }
}
