import SwiftUI

/// Spinning turntable platter. Angle derives from playback position (33⅓-ish look).
struct PlatterView: View {
    var positionSeconds: Double
    var isPlaying: Bool
    var artwork: Image?

    private var angle: Angle { .degrees(positionSeconds * 200) } // visual spin rate

    var body: some View {
        ZStack {
            Circle().fill(.black.gradient)
                .overlay(Circle().stroke(.gray.opacity(0.4), lineWidth: 2))
            ForEach(0..<24, id: \.self) { i in
                Capsule().fill(.gray.opacity(0.25))
                    .frame(width: 2, height: 8)
                    .offset(y: -110)
                    .rotationEffect(.degrees(Double(i) / 24 * 360))
            }
            (artwork ?? Image(systemName: "opticaldisc"))
                .resizable().scaledToFill()
                .frame(width: 120, height: 120)
                .clipShape(Circle())
            Circle().fill(.white).frame(width: 10, height: 10)
        }
        .rotationEffect(angle)
        .frame(width: 240, height: 240)
    }
}

#Preview { PlatterView(positionSeconds: 1, isPlaying: true, artwork: nil).padding().background(.black) }
