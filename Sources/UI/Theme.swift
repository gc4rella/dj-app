import SwiftUI
#if os(iOS)
import UIKit
#endif

/// Design tokens for the hardware-style skin: near-black machined surfaces,
/// one LED accent per deck (A cyan / B amber), technical caps labels.
enum DJ {
    static let background = Color(red: 0.043, green: 0.047, blue: 0.06)
    static let panel = Color(red: 0.09, green: 0.095, blue: 0.115)
    static let panelRaised = Color(red: 0.13, green: 0.135, blue: 0.16)
    static let inset = Color(red: 0.025, green: 0.028, blue: 0.038)
    static let edge = Color.white.opacity(0.07)
    static let textDim = Color(white: 0.52)

    static let accentA = Color(red: 0.15, green: 0.85, blue: 1.0)
    static let accentB = Color(red: 1.0, green: 0.65, blue: 0.15)

    /// Waveform colors: bass in the deck's own accent, mids and highs shared by both decks.
    static func waveform(_ band: WaveformBand, accent: Color) -> Color {
        switch band {
        case .low: accent
        case .mid: Color(red: 0.93, green: 0.36, blue: 0.72)
        case .high: Color(white: 0.92)
        }
    }

    static func accent(forDeckID id: String) -> Color { id == "B" ? accentB : accentA }
}

/// Small uppercase technical label (panel silkscreen style).
struct TechLabel: View {
    var text: String
    var color: Color = DJ.textDim

    var body: some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(color)
            .textCase(.uppercase)
    }
}

/// LED-style numeric readout on an inset dark window.
struct LEDReadout: View {
    var text: String
    var color: Color

    var body: some View {
        Text(text)
            .font(.caption.monospaced().weight(.medium))
            .foregroundStyle(color)
            .shadow(color: color.opacity(0.8), radius: 3)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(DJ.inset, in: RoundedRectangle(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(DJ.edge, lineWidth: 1))
    }
}

/// Centralized haptics; no-ops off iOS so macOS test builds compile.
@MainActor
enum Haptics {
    static func detent() {
        #if os(iOS)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        #endif
    }
    static func tap() {
        #if os(iOS)
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        #endif
    }
    static func success() {
        #if os(iOS)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        #endif
    }
}
