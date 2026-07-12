import SwiftUI

/// Spinning turntable platter. Angle derives from playback position (33⅓-ish look).
/// `size` scales the whole platter so it can be small (compact deck) or large.
/// Dragging scratches: rotation of the finger around the center maps to seek,
/// playback pauses while touched and resumes on release (vinyl behavior).
struct PlatterView: View {
    var positionSeconds: Double
    var isPlaying: Bool
    var artwork: Image?
    var size: CGFloat = 240
    var accent: Color = DJ.accentA
    /// 0…1 track progress shown on the static outer ring.
    var progress: Double = 0
    var onScratchBegan: (() -> Void)?
    /// Delta in seconds for this drag increment.
    var onScratch: ((Double) -> Void)?
    var onScratchEnded: (() -> Void)?

    @State private var lastDragAngle: Double?

    private let visualDegreesPerSecond = 200.0
    private var angle: Angle { .degrees(positionSeconds * visualDegreesPerSecond) }

    var body: some View {
        ZStack {
            // Static outer ring with progress arc.
            Circle().stroke(Color.white.opacity(0.08), lineWidth: 3)
            Circle().trim(from: 0, to: max(0.001, progress))
                .stroke(accent, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .shadow(color: accent.opacity(0.7), radius: 3)

            // Rotating vinyl.
            ZStack {
                Circle()
                    .fill(RadialGradient(colors: [Color(white: 0.16), Color(white: 0.03)],
                                         center: .center, startRadius: size * 0.1, endRadius: size * 0.48))
                // Grooves.
                ForEach(1..<5) { i in
                    Circle().stroke(Color.white.opacity(0.05), lineWidth: 1)
                        .padding(size * 0.06 * CGFloat(i) + size * 0.04)
                }
                // Strobe dots on the rim.
                ForEach(0..<24, id: \.self) { i in
                    Capsule().fill(Color.white.opacity(0.22))
                        .frame(width: 2, height: size * 0.033)
                        .offset(y: -size * 0.43)
                        .rotationEffect(.degrees(Double(i) / 24 * 360))
                }
                (artwork ?? Image(systemName: "opticaldisc"))
                    .resizable().scaledToFill()
                    .frame(width: size * 0.46, height: size * 0.46)
                    .clipShape(Circle())
                    .foregroundStyle(accent.opacity(0.85))
                // Position marker so the spin (and scratching) reads clearly.
                Capsule().fill(accent)
                    .frame(width: 3, height: size * 0.09)
                    .offset(y: -size * 0.38)
                    .shadow(color: accent.opacity(0.9), radius: 2)
                Circle().fill(Color(white: 0.85)).frame(width: size * 0.042, height: size * 0.042)
            }
            .padding(6)
            .rotationEffect(angle)
        }
        .frame(width: size, height: size)
        .contentShape(Circle())
        .gesture(scratchGesture)
    }

    /// Finger rotation around the platter center → seconds, matching the visual spin
    /// rate so the vinyl tracks the finger 1:1.
    private var scratchGesture: some Gesture {
        DragGesture(minimumDistance: 2)
            .onChanged { g in
                let center = size / 2
                let a = Angle(radians: atan2(g.location.y - center, g.location.x - center)).degrees
                if let last = lastDragAngle {
                    var delta = a - last
                    if delta > 180 { delta -= 360 } else if delta < -180 { delta += 360 }
                    onScratch?(delta / visualDegreesPerSecond)
                } else {
                    onScratchBegan?()
                }
                lastDragAngle = a
            }
            .onEnded { _ in
                lastDragAngle = nil
                onScratchEnded?()
            }
    }
}

#Preview { PlatterView(positionSeconds: 1, isPlaying: true, artwork: nil, progress: 0.4).padding().background(DJ.background) }
