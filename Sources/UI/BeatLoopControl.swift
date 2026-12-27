import SwiftUI

/// Halve, engage/release, double: the beat-loop cluster for one deck.
struct BeatLoopControl: View {
    @ObservedObject var deck: DeckViewModel
    var accent: Color

    private var active: Bool { deck.beatLoop != nil }

    var body: some View {
        HStack(spacing: 2) {
            stepButton("chevron.left", step: -1, label: "Halve loop",
                       enabled: deck.loopBeats != DeckViewModel.loopSizes.first)
            Button {
                deck.toggleBeatLoop(); Haptics.tap()
            } label: {
                Text(Self.sizeLabel(deck.loopBeats))
                    .font(.caption.monospaced().weight(.bold))
                    .foregroundStyle(active ? .black : .white)
                    .frame(minWidth: 30, maxWidth: .infinity, minHeight: 34, maxHeight: .infinity)
                    .background(active ? accent : DJ.panelRaised, in: RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(accent.opacity(0.6), lineWidth: 1))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(Self.sizeLabel(deck.loopBeats)) beat loop, deck \(deck.id)")
            .accessibilityValue(active ? "On" : "Off")
            stepButton("chevron.right", step: 1, label: "Double loop",
                       enabled: deck.loopBeats != DeckViewModel.loopSizes.last)
        }
        .disabled(!deck.canBeatLoop)
        .opacity(deck.canBeatLoop ? 1 : 0.35)
    }

    private func stepButton(_ symbol: String, step: Int, label: String, enabled: Bool) -> some View {
        Button {
            deck.resizeLoop(by: step); Haptics.detent()
        } label: {
            Image(systemName: symbol)
                .font(.caption.weight(.bold))
                .foregroundStyle(.white.opacity(enabled ? 0.9 : 0.25))
                .frame(minWidth: 28, maxWidth: .infinity, minHeight: 34, maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel("\(label), deck \(deck.id)")
    }

    static func sizeLabel(_ beats: Double) -> String {
        beats < 1 ? "1/\(Int(1 / beats))" : "\(Int(beats))"
    }
}
