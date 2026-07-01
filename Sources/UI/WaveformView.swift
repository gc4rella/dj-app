import SwiftUI

/// Scrolling waveform: bins drawn as min/max columns, scrolled so the current
/// playback position sits under a fixed center playhead line.
struct WaveformView: View {
    var bins: [WaveformBin]
    var positionSeconds: Double
    var durationSeconds: Double
    var binsPerSecond: Double = 200
    var pixelsPerBin: CGFloat = 2
    var color: Color = .cyan

    var body: some View {
        Canvas { ctx, size in
            let midY = size.height / 2
            let centerX = size.width / 2
            let currentBin = positionSeconds * binsPerSecond
            // First visible bin so that `currentBin` maps to centerX.
            let firstVisible = currentBin - Double(centerX / pixelsPerBin)
            let visibleCount = Int(size.width / pixelsPerBin) + 2

            var path = Path()
            for k in 0..<visibleCount {
                let binIndex = Int(firstVisible) + k
                guard binIndex >= 0, binIndex < bins.count else { continue }
                let bin = bins[binIndex]
                let x = centerX + (CGFloat(binIndex) - CGFloat(currentBin)) * pixelsPerBin
                let top = midY - CGFloat(bin.max) * midY
                let bottom = midY - CGFloat(bin.min) * midY
                path.move(to: CGPoint(x: x, y: top))
                path.addLine(to: CGPoint(x: x, y: max(bottom, top + 1)))
            }
            ctx.stroke(path, with: .color(color), lineWidth: pixelsPerBin)

            // Center playhead line.
            var ph = Path()
            ph.move(to: CGPoint(x: centerX, y: 0))
            ph.addLine(to: CGPoint(x: centerX, y: size.height))
            ctx.stroke(ph, with: .color(.white.opacity(0.8)), lineWidth: 1)
        }
        .background(.black)
    }
}
