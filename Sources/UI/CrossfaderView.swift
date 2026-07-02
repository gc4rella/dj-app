import SwiftUI

struct CrossfaderView: View {
    @Binding var value: Double // 0 = A, 1 = B

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(.gray.opacity(0.3)).frame(height: 6)
                RoundedRectangle(cornerRadius: 4).fill(.white)
                    .frame(width: 18, height: 30)
                    .offset(x: CGFloat(value) * (w - 18))
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { g in
                guard w > 0 else { return }
                value = min(max(g.location.x / w, 0), 1)
            })
        }
    }
}

#Preview { CrossfaderView(value: .constant(0.5)).frame(height: 40).padding().background(.black) }
