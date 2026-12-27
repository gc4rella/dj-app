import SwiftUI

/// Rotary knob bound to a value in `range`. Drag vertically to change; the lit
/// arc grows from 12 o'clock like a hardware EQ. Double-tap snaps to `defaultValue`.
struct KnobView: View {
    @Binding var value: Double
    var range: ClosedRange<Double> = -24...24
    var label: String
    /// Double-tap snaps back here (flat EQ by default).
    var defaultValue: Double = 0
    var accent: Color = DJ.accentA
    var size: CGFloat = 44
    var spacing: CGFloat = 4

    @State private var lastDragY: CGFloat?

    private var fraction: Double { (value - range.lowerBound) / (range.upperBound - range.lowerBound) }
    private var angle: Angle { .degrees(-135 + 270 * fraction) }

    var body: some View {
        VStack(spacing: spacing) {
            ZStack {
                // 270° track arc, open at the bottom.
                Circle().trim(from: 0, to: 0.75)
                    .stroke(Color.white.opacity(0.12), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(135))
                // Lit arc from center (12 o'clock) out to the current value.
                Circle().trim(from: min(0.5, fraction) * 0.75, to: max(0.5, fraction) * 0.75)
                    .stroke(accent, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(135))
                    .shadow(color: accent.opacity(0.7), radius: 3)
                // Machined body.
                Circle()
                    .fill(RadialGradient(colors: [DJ.panelRaised, Color(white: 0.04)],
                                         center: .init(x: 0.35, y: 0.3),
                                         startRadius: 1, endRadius: size * 0.55))
                    .overlay(Circle().stroke(DJ.edge, lineWidth: 1))
                    .padding(5)
                // Pointer.
                Capsule().fill(accent)
                    .frame(width: 3, height: size * 0.24)
                    .shadow(color: accent.opacity(0.9), radius: 2)
                    .offset(y: -size * 0.21)
                    .rotationEffect(angle)
            }
            .frame(width: size, height: size)
            TechLabel(text: label)
        }
        // The label is part of the touch target, so small knobs stay easy to grab.
        .frame(minWidth: 44)
        .contentShape(Rectangle())
        .gesture(DragGesture()
            .onChanged { g in
                let delta = -(g.translation.height - (lastDragY ?? g.translation.height))
                lastDragY = g.translation.height
                let span = range.upperBound - range.lowerBound
                let old = value
                value = min(max(value + Double(delta) / 150 * span, range.lowerBound), range.upperBound)
                // Click when the pointer sweeps through the default position.
                if old != value, (old - defaultValue) * (value - defaultValue) <= 0 { Haptics.detent() }
            }
            .onEnded { _ in lastDragY = nil })
        .onTapGesture(count: 2) { value = defaultValue; Haptics.detent() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(String(format: "%.1f", value))
        .accessibilityAdjustableAction { direction in
            let step = (range.upperBound - range.lowerBound) / 24
            switch direction {
            case .increment: value = min(value + step, range.upperBound)
            case .decrement: value = max(value - step, range.lowerBound)
            @unknown default: break
            }
        }
    }
}

#Preview { KnobView(value: .constant(6), label: "LOW").padding().background(DJ.background) }
