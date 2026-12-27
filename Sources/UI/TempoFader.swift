import SwiftUI

/// Vertical tempo fader, up for faster. Drags are relative and geared down, so a
/// touch never jumps the pitch of a playing deck. Double-tap returns to 0%.
struct TempoFader: View {
    @Binding var percent: Double
    var accent: Color

    @State private var dragStart: Double?

    private let limit = 8.0
    private let capHeight: CGFloat = 18

    var body: some View {
        GeometryReader { geo in
            let travel = max(1, geo.size.height - capHeight)
            ZStack {
                Capsule().fill(DJ.inset).frame(width: 6)
                    .overlay(Capsule().stroke(DJ.edge, lineWidth: 1))
                Rectangle().fill(.white.opacity(0.4)).frame(width: 22, height: 1)
                RoundedRectangle(cornerRadius: 3)
                    .fill(DJ.panelRaised)
                    .overlay(RoundedRectangle(cornerRadius: 3).stroke(.white.opacity(0.25), lineWidth: 1))
                    .overlay(Rectangle().fill(accent).frame(height: 2))
                    .frame(width: 34, height: capHeight)
                    .offset(y: -CGFloat(percent / (2 * limit)) * travel)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 1)
                .onChanged { drag in
                    let start = dragStart ?? percent
                    dragStart = start
                    let change = -Double(drag.translation.height / travel) * limit
                    percent = min(max(start + change, -limit), limit)
                }
                .onEnded { _ in dragStart = nil })
            .onTapGesture(count: 2) { percent = 0; Haptics.detent() }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Tempo")
        .accessibilityValue(String(format: "%+.1f percent", percent))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: percent = min(percent + 0.1, limit)
            case .decrement: percent = max(percent - 0.1, -limit)
            @unknown default: break
            }
        }
    }
}
