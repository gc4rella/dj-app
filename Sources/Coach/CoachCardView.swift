import SwiftUI

/// Turns the coach on or off, for when a set isn't practice.
struct CoachButton: View {
    @ObservedObject var coach: CoachModel
    var height: CGFloat = 44

    var body: some View {
        Button {
            coach.isEnabled.toggle()
            Haptics.detent()
        } label: {
            Image(systemName: coach.isEnabled ? "graduationcap.fill" : "graduationcap")
                .foregroundStyle(coach.isEnabled ? .white : DJ.textDim)
                .frame(width: 44, height: height)
                .background(DJ.panelRaised, in: RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Mixing coach")
        .accessibilityValue(coach.isEnabled ? "On" : "Off")
        .help(coach.isEnabled ? "Turn the mixing coach off" : "Turn the mixing coach on")
    }
}

/// Shows the latest feedback, and nothing at all between transitions.
struct CoachOverlay: View {
    @ObservedObject var coach: CoachModel

    var body: some View {
        ZStack(alignment: .top) {
            if let card = coach.card {
                CoachCard(review: card.review, canRetry: coach.canRetry,
                          onRetry: { coach.retry(); Haptics.tap() },
                          onDismiss: { coach.dismiss() })
                    .id(card.id)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.easeOut(duration: 0.25), value: coach.card?.id)
    }
}

private struct CoachCard: View {
    var review: TransitionReview
    var canRetry: Bool
    var onRetry: () -> Void
    var onDismiss: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 8) {
                if let praise = review.praise {
                    row(symbol: "checkmark.circle.fill", color: .green, title: praise)
                }
                if let fix = review.fix {
                    row(symbol: "arrow.up.circle.fill", color: DJ.accentB, title: fix.problem, detail: fix.advice)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .trailing, spacing: 6) {
                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(DJ.textDim)
                        .frame(width: 44, height: 32)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Dismiss feedback")
                if canRetry {
                    Button(action: onRetry) {
                        Text("Try again")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 12)
                            .frame(minHeight: 44)
                            .background(DJ.accentA, in: RoundedRectangle(cornerRadius: 6))
                    }
                    .accessibilityHint("Puts both decks back to just before this mix and plays")
                }
            }
            .buttonStyle(.plain)
            .fixedSize()
        }
        .padding(.leading, 14)
        .padding([.vertical, .trailing], 10)
        .frame(maxWidth: 520)
        .background(DJ.panel, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.white.opacity(0.16), lineWidth: 1))
        .shadow(color: .black.opacity(0.6), radius: 14, y: 6)
        .padding(8)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Mixing coach")
    }

    private func row(symbol: String, color: Color, title: String, detail: String? = nil) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: symbol).foregroundStyle(color).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                if let detail {
                    Text(detail).font(.caption).foregroundStyle(Color(white: 0.75))
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}
