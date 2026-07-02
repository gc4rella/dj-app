import SwiftUI

/// Vertical fader bound to a value in `range`.
struct FaderView: View {
    @Binding var value: Double
    var range: ClosedRange<Double> = 0...1
    var label: String = ""

    var body: some View {
        GeometryReader { geo in
            let h = geo.size.height
            let frac = (value - range.lowerBound) / (range.upperBound - range.lowerBound)
            ZStack(alignment: .bottom) {
                Capsule().fill(.gray.opacity(0.3)).frame(width: 6)
                RoundedRectangle(cornerRadius: 3).fill(.white)
                    .frame(width: 28, height: 14)
                    .offset(y: -CGFloat(frac) * (h - 14))
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { g in
                guard h > 0 else { return }
                let frac = 1 - min(max(g.location.y / h, 0), 1)
                value = range.lowerBound + Double(frac) * (range.upperBound - range.lowerBound)
            })
        }
    }
}

#Preview { FaderView(value: .constant(0.5)).frame(width: 50, height: 200).padding().background(.black) }
