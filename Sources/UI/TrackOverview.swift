import SwiftUI

/// The whole track in one strip, with the playhead, cue point and running loop. While the
/// deck is stopped, tap or drag to jump. While it plays the strip ignores touches, so a
/// stray finger can't throw the needle mid-mix.
struct TrackOverview: View {
    @ObservedObject var deck: DeckViewModel

    var body: some View {
        let accent = DJ.accent(forDeckID: deck.id)
        GeometryReader { geo in
            Canvas { ctx, size in
                guard deck.durationSeconds > 0, !deck.overview.isEmpty else { return }
                func x(_ seconds: Double) -> CGFloat {
                    CGFloat(seconds / deck.durationSeconds) * size.width
                }
                let playhead = x(deck.positionSeconds)
                let column = size.width / CGFloat(deck.overview.count)
                var played = [Path](repeating: Path(), count: WaveformBand.allCases.count)
                var upcoming = played
                for (i, bin) in deck.overview.enumerated() {
                    let left = CGFloat(i) * column
                    let height = max(1, CGFloat(max(bin.max, -bin.min)) * size.height)
                    let bar = CGRect(x: left, y: (size.height - height) / 2, width: column, height: height)
                    let band = Int(bin.band.rawValue)
                    if left < playhead { played[band].addRect(bar) } else { upcoming[band].addRect(bar) }
                }
                for band in WaveformBand.allCases {
                    let color = DJ.waveform(band, accent: accent)
                    ctx.fill(played[Int(band.rawValue)], with: .color(color.opacity(0.28)))
                    ctx.fill(upcoming[Int(band.rawValue)], with: .color(color.opacity(0.85)))
                }
                if let loop = deck.beatLoop {
                    let span = CGRect(x: x(loop.lowerBound), y: 0,
                                      width: max(2, x(loop.upperBound) - x(loop.lowerBound)), height: size.height)
                    ctx.fill(Path(span), with: .color(accent.opacity(0.4)))
                }
                let cue = CGRect(x: x(deck.cuePointSeconds), y: 0, width: 1, height: size.height)
                ctx.fill(Path(cue), with: .color(.white.opacity(0.5)))
                ctx.fill(Path(CGRect(x: playhead - 1, y: 0, width: 2, height: size.height)), with: .color(.white))
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                guard !deck.isPlaying, geo.size.width > 0 else { return }
                deck.seek(toSeconds: Double(drag.location.x / geo.size.width) * deck.durationSeconds)
            })
        }
        .background(DJ.inset)
        .clipShape(RoundedRectangle(cornerRadius: 4))
        // The scrolling waveform already offers seeking to assistive technologies.
        .accessibilityHidden(true)
    }
}
