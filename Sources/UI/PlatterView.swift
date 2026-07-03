import SwiftUI

/// Spinning turntable platter. Angle derives from playback position (33⅓-ish look).
/// `size` scales the whole platter so it can be small (compact deck) or large.
struct PlatterView: View {
    var positionSeconds: Double
    var isPlaying: Bool
    var artwork: Image?
    var size: CGFloat = 240

    private var angle: Angle { .degrees(positionSeconds * 200) } // visual spin rate

    var body: some View {
        ZStack {
            Circle().fill(.black.gradient)
                .overlay(Circle().stroke(.gray.opacity(0.4), lineWidth: 2))
            ForEach(0..<24, id: \.self) { i in
                Capsule().fill(.gray.opacity(0.25))
                    .frame(width: 2, height: size * 0.033)
                    .offset(y: -size * 0.46)
                    .rotationEffect(.degrees(Double(i) / 24 * 360))
            }
            (artwork ?? Image(systemName: "opticaldisc"))
                .resizable().scaledToFill()
                .frame(width: size * 0.5, height: size * 0.5)
                .clipShape(Circle())
            Circle().fill(.white).frame(width: size * 0.042, height: size * 0.042)
        }
        .rotationEffect(angle)
        .frame(width: size, height: size)
    }
}

#Preview { PlatterView(positionSeconds: 1, isPlaying: true, artwork: nil).padding().background(.black) }
