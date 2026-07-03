import SwiftUI

struct DeckView: View {
    @ObservedObject var deck: DeckViewModel
    var compact: Bool = false
    var onBrowse: () -> Void

    var body: some View {
        VStack(spacing: compact ? 6 : 10) {
            header
            loadStatus
            PlatterView(positionSeconds: deck.positionSeconds,
                        isPlaying: deck.isPlaying, artwork: nil,
                        size: compact ? 116 : 220)
            tempo
            eq
            controls
        }
        .padding(compact ? 8 : 10)
        .frame(maxWidth: .infinity)
        .background(Color(white: 0.08))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private var header: some View {
        HStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 1) {
                Text(deck.metadata.title)
                    .font(compact ? .caption.weight(.semibold) : .headline)
                    .foregroundStyle(.white).lineLimit(1)
                if !compact {
                    Text(deck.metadata.artist).font(.caption).foregroundStyle(.gray).lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            Text(timeString)
                .font(.system(compact ? .caption2 : .caption, design: .monospaced))
                .foregroundStyle(.green)
            Button(action: onBrowse) { Image(systemName: "music.note.list") }
                .foregroundStyle(.white)
        }
    }

    private var tempo: some View {
        HStack(spacing: 4) {
            if !compact { Text("TEMPO").font(.caption2).foregroundStyle(.gray) }
            Slider(value: $deck.tempoPercent, in: -8...8)
            Text(String(format: "%+.1f", deck.tempoPercent))
                .font(.system(.caption2, design: .monospaced)).foregroundStyle(.white)
        }
    }

    private var eq: some View {
        HStack(spacing: compact ? 6 : 18) {
            KnobView(value: $deck.eqHigh, label: "HIGH")
            KnobView(value: $deck.eqMid, label: "MID")
            KnobView(value: $deck.eqLow, label: "LOW")
        }
    }

    private var controls: some View {
        HStack(spacing: compact ? 8 : 14) {
            TransportControls(deck: deck)
            FaderView(value: $deck.volume, label: "VOL").frame(width: compact ? 34 : 44)
        }
        .frame(height: compact ? 74 : 90)
    }

    @ViewBuilder private var loadStatus: some View {
        switch deck.loadState {
        case .loading:
            ProgressView().tint(.white)
        case .failed(let msg):
            Text(msg).font(.caption2).foregroundStyle(.red).lineLimit(2).multilineTextAlignment(.center)
        default:
            EmptyView()
        }
    }

    private var timeString: String {
        let remaining = max(0, deck.durationSeconds - deck.positionSeconds)
        return String(format: "-%01d:%02d", Int(remaining) / 60, Int(remaining) % 60)
    }
}
