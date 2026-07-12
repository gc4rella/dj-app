import SwiftUI

struct CrossfaderView: View {
    @Binding var value: Double // 0 = A, 1 = B
    @State private var lastTapEnd: Date = .distantPast
    @State private var inDetent = false

    private let capW: CGFloat = 30

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            ZStack(alignment: .leading) {
                // Groove.
                Capsule().fill(DJ.inset).frame(height: 8)
                    .overlay(Capsule().stroke(DJ.edge, lineWidth: 1))
                // End glows: each side lights up as the mix leans toward it.
                Capsule().fill(DJ.accentA.opacity(0.7 * (1 - value)))
                    .frame(width: 6, height: 16)
                    .shadow(color: DJ.accentA.opacity(0.8 * (1 - value)), radius: 4)
                Capsule().fill(DJ.accentB.opacity(0.7 * value))
                    .frame(width: 6, height: 16)
                    .shadow(color: DJ.accentB.opacity(0.8 * value), radius: 4)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                // Center detent + quarter ticks.
                ForEach([0.25, 0.5, 0.75], id: \.self) { t in
                    Rectangle().fill(Color.white.opacity(t == 0.5 ? 0.4 : 0.15))
                        .frame(width: t == 0.5 ? 2 : 1, height: t == 0.5 ? 18 : 12)
                        .position(x: capW / 2 + (w - capW) * t, y: geo.size.height / 2)
                }
                // Ridged cap.
                RoundedRectangle(cornerRadius: 4)
                    .fill(LinearGradient(colors: [DJ.panelRaised, Color(white: 0.06)],
                                         startPoint: .top, endPoint: .bottom))
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(DJ.edge, lineWidth: 1))
                    .overlay(Rectangle().fill(Color.white.opacity(0.85)).frame(width: 2))
                    .frame(width: capW, height: 34)
                    .offset(x: CGFloat(value) * (w - capW))
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { g in
                    guard w > capW else { return }
                    let raw = min(max((g.location.x - capW / 2) / (w - capW), 0), 1)
                    // Magnetic center: snap within ±2%, click once on entry.
                    if abs(raw - 0.5) < 0.02 {
                        if !inDetent { Haptics.detent(); inDetent = true }
                        value = 0.5
                    } else {
                        inDetent = false
                        value = raw
                    }
                }
                .onEnded { g in
                    // Two quick stationary taps snap to center (djay convention).
                    // Detected manually because the min-distance-0 drag eats TapGesture.
                    guard abs(g.translation.width) < 4, abs(g.translation.height) < 4 else { return }
                    if Date().timeIntervalSince(lastTapEnd) < 0.3 { value = 0.5; Haptics.detent() }
                    lastTapEnd = Date()
                })
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Crossfader")
        .accessibilityValue("\(Int(value * 100)) percent toward deck B")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: value = min(value + 0.05, 1)
            case .decrement: value = max(value - 0.05, 0)
            @unknown default: break
            }
        }
    }
}

#Preview { CrossfaderView(value: .constant(0.5)).frame(height: 40).padding().background(DJ.background) }
