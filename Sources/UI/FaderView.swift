import SwiftUI

/// Vertical channel fader bound to a value in `range`. Hardware look: dark
/// groove, lit level trail, ridged cap. Whole column is draggable.
struct FaderView: View {
    @Binding var value: Double
    var range: ClosedRange<Double> = 0...1
    var label: String = ""
    var accent: Color = DJ.accentA

    var body: some View {
        VStack(spacing: 4) {
            GeometryReader { geo in
                let h = geo.size.height
                let capH: CGFloat = 20
                let frac = (value - range.lowerBound) / (range.upperBound - range.lowerBound)
                ZStack(alignment: .bottom) {
                    // Groove with side tick marks.
                    Capsule().fill(DJ.inset).frame(width: 8)
                        .overlay(Capsule().stroke(DJ.edge, lineWidth: 1))
                    VStack(spacing: 0) {
                        ForEach(0..<5) { _ in
                            Rectangle().fill(Color.white.opacity(0.15)).frame(width: 16, height: 1)
                            Spacer()
                        }
                        Rectangle().fill(Color.white.opacity(0.15)).frame(width: 16, height: 1)
                    }
                    .padding(.vertical, capH / 2)
                    // Lit trail up to the cap.
                    Capsule().fill(accent.opacity(0.55))
                        .frame(width: 4, height: max(2, CGFloat(frac) * (h - capH) + capH / 2))
                        .shadow(color: accent.opacity(0.6), radius: 3)
                    // Ridged cap.
                    RoundedRectangle(cornerRadius: 3)
                        .fill(LinearGradient(colors: [DJ.panelRaised, Color(white: 0.06)],
                                             startPoint: .top, endPoint: .bottom))
                        .overlay(RoundedRectangle(cornerRadius: 3).stroke(DJ.edge, lineWidth: 1))
                        .overlay(Rectangle().fill(accent).frame(height: 2))
                        .frame(width: 32, height: capH)
                        .offset(y: -CGFloat(frac) * (h - capH))
                }
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { g in
                    guard h > capH else { return }
                    let frac = 1 - min(max((g.location.y - capH / 2) / (h - capH), 0), 1)
                    value = range.lowerBound + Double(frac) * (range.upperBound - range.lowerBound)
                })
            }
            if !label.isEmpty { TechLabel(text: label) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label.isEmpty ? "Fader" : label)
        .accessibilityValue("\(Int(value * 100)) percent")
        .accessibilityAdjustableAction { direction in
            let step = (range.upperBound - range.lowerBound) / 20
            switch direction {
            case .increment: value = min(value + step, range.upperBound)
            case .decrement: value = max(value - step, range.lowerBound)
            @unknown default: break
            }
        }
    }
}

#Preview { FaderView(value: .constant(0.7), label: "VOL").frame(width: 50, height: 200).padding().background(DJ.background) }
