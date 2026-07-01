import SwiftUI

/// Rotary knob bound to a value in `range`. Drag vertically to change.
struct KnobView: View {
    @Binding var value: Double
    var range: ClosedRange<Double> = -24...24
    var label: String

    private var fraction: Double { (value - range.lowerBound) / (range.upperBound - range.lowerBound) }
    private var angle: Angle { .degrees(-135 + 270 * fraction) }

    var body: some View {
        VStack(spacing: 4) {
            ZStack {
                Circle().fill(.black.gradient).overlay(Circle().stroke(.gray.opacity(0.5)))
                Capsule().fill(.white).frame(width: 3, height: 12)
                    .offset(y: -10).rotationEffect(angle)
            }
            .frame(width: 44, height: 44)
            .gesture(DragGesture().onChanged { g in
                let delta = -g.translation.height / 120 * (range.upperBound - range.lowerBound)
                value = min(max(value + delta * 0.05, range.lowerBound), range.upperBound)
            })
            Text(label).font(.caption2).foregroundStyle(.gray)
        }
    }
}

#Preview { KnobView(value: .constant(0), label: "LOW").padding().background(.black) }
