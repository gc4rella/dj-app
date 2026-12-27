import SwiftUI

/// Segmented vertical level meter: green, amber for the top 9 dB, red near clipping.
struct LevelMeter: View {
    /// Linear peak, 1 = full scale.
    var level: Double

    private let segments = 16

    var body: some View {
        Canvas { ctx, size in
            let lit = Int((meterFraction(level) * Double(segments)).rounded())
            let pitch = size.height / CGFloat(segments)
            for i in 0..<segments {
                let rect = CGRect(x: 0, y: size.height - CGFloat(i + 1) * pitch + 1,
                                  width: size.width, height: max(1, pitch - 2))
                let color: Color = i >= segments - 1 ? .red : i >= segments - 3 ? .orange : .green
                ctx.fill(Path(rect), with: .color(color.opacity(i < lit ? 1 : 0.14)))
            }
        }
        .accessibilityHidden(true)
    }
}
