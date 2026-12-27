import SwiftUI

/// Scrolling waveform: bins drawn as min/max columns, scrolled so the current
/// playback position sits under a fixed center playhead line.
struct WaveformView: View {
    var bins: [WaveformBin]
    var positionSeconds: Double
    var durationSeconds: Double
    var binsPerSecond: Double = 200
    var pixelsPerBin: CGFloat = 2
    var color: Color = DJ.accentA
    /// Cue point, drawn as an accent marker when visible.
    var cueSeconds: Double?
    /// Beat markers: ticks per beat, downbeats emphasized.
    var beatgrid: Beatgrid?

    var body: some View {
        Canvas { ctx, size in
            let midY = size.height / 2
            let centerX = size.width / 2
            let currentBin = positionSeconds * binsPerSecond
            // First visible bin so that `currentBin` maps to centerX.
            let firstVisible = currentBin - Double(centerX / pixelsPerBin)
            let visibleCount = Int(size.width / pixelsPerBin) + 2

            // Played audio (left of the playhead) drawn dimmer than what's coming,
            // so the upcoming material pops — matches the djay reference.
            // One path per band keeps this to six strokes however many columns there are.
            var played = [Path](repeating: Path(), count: WaveformBand.allCases.count)
            var upcoming = played
            for k in 0..<visibleCount {
                let binIndex = Int(firstVisible) + k
                guard binIndex >= 0, binIndex < bins.count else { continue }
                let bin = bins[binIndex]
                let x = centerX + (CGFloat(binIndex) - CGFloat(currentBin)) * pixelsPerBin
                let top = midY - CGFloat(bin.max) * midY
                let bottom = midY - CGFloat(bin.min) * midY
                let start = CGPoint(x: x, y: top)
                let end = CGPoint(x: x, y: max(bottom, top + 1))
                let band = Int(bin.band.rawValue)
                if Double(binIndex) < currentBin {
                    played[band].move(to: start); played[band].addLine(to: end)
                } else {
                    upcoming[band].move(to: start); upcoming[band].addLine(to: end)
                }
            }
            for band in WaveformBand.allCases {
                let bandColor = DJ.waveform(band, accent: color)
                ctx.stroke(played[Int(band.rawValue)], with: .color(bandColor.opacity(0.28)),
                           lineWidth: pixelsPerBin)
                ctx.stroke(upcoming[Int(band.rawValue)], with: .color(bandColor.opacity(0.9)),
                           lineWidth: pixelsPerBin)
            }

            // Beatgrid ticks: full-height lines on downbeats, short end-ticks on
            // other beats, so the bar structure reads at a glance without noise.
            if let grid = beatgrid {
                let leftSeconds = max(0, firstVisible / binsPerSecond)
                let rightSeconds = min(durationSeconds,
                                       (firstVisible + Double(visibleCount)) / binsPerSecond)
                if leftSeconds < rightSeconds {
                    var downbeats = Path()
                    var beats = Path()
                    for beat in grid.beats(in: leftSeconds...rightSeconds) {
                        let x = centerX + CGFloat(beat.seconds * binsPerSecond - currentBin) * pixelsPerBin
                        if beat.isDownbeat {
                            downbeats.move(to: CGPoint(x: x, y: 0))
                            downbeats.addLine(to: CGPoint(x: x, y: size.height))
                        } else {
                            beats.move(to: CGPoint(x: x, y: 0))
                            beats.addLine(to: CGPoint(x: x, y: 5))
                            beats.move(to: CGPoint(x: x, y: size.height - 5))
                            beats.addLine(to: CGPoint(x: x, y: size.height))
                        }
                    }
                    ctx.stroke(beats, with: .color(.white.opacity(0.30)), lineWidth: 1)
                    ctx.stroke(downbeats, with: .color(.white.opacity(0.40)), lineWidth: 1)
                }
            }

            // Cue point marker: vertical line + top triangle at the cue's screen x.
            if let cue = cueSeconds {
                let cueX = centerX + CGFloat((cue * binsPerSecond) - currentBin) * pixelsPerBin
                if cueX >= 0, cueX <= size.width {
                    var line = Path()
                    line.move(to: CGPoint(x: cueX, y: 0))
                    line.addLine(to: CGPoint(x: cueX, y: size.height))
                    ctx.stroke(line, with: .color(.white.opacity(0.55)), lineWidth: 1)
                    var tri = Path()
                    tri.move(to: CGPoint(x: cueX - 4, y: 0))
                    tri.addLine(to: CGPoint(x: cueX + 4, y: 0))
                    tri.addLine(to: CGPoint(x: cueX, y: 6))
                    tri.closeSubpath()
                    ctx.fill(tri, with: .color(.white))
                }
            }

            // Center playhead: soft glow band + crisp core line.
            let glow = Path(CGRect(x: centerX - 2, y: 0, width: 4, height: size.height))
            ctx.fill(glow, with: .color(color.opacity(0.25)))
            var ph = Path()
            ph.move(to: CGPoint(x: centerX, y: 0))
            ph.addLine(to: CGPoint(x: centerX, y: size.height))
            ctx.stroke(ph, with: .color(.white.opacity(0.9)), lineWidth: 1)
        }
        .background(DJ.inset)
    }
}
