import SwiftUI

struct DeckView: View {
    @ObservedObject var deck: DeckViewModel
    var onBrowse: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            header
            loadStatus
            PlatterView(positionSeconds: deck.positionSeconds,
                        isPlaying: deck.isPlaying, artwork: nil)
                .frame(maxHeight: 240)
            tempo
            eq
            HStack(spacing: 14) {
                TransportControls(deck: deck)
                FaderView(value: $deck.volume, label: "VOL").frame(width: 44)
            }
            .frame(height: 90)
        }
        .padding(10)
        .background(Color(white: 0.08))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading) {
                Text(deck.metadata.title).font(.headline).foregroundStyle(.white).lineLimit(1)
                Text(deck.metadata.artist).font(.caption).foregroundStyle(.gray).lineLimit(1)
            }
            Spacer()
            Text(timeString).font(.system(.caption, design: .monospaced)).foregroundStyle(.green)
            Button(action: onBrowse) { Image(systemName: "music.note.list") }
                .foregroundStyle(.white)
        }
    }

    private var tempo: some View {
        HStack {
            Text("TEMPO").font(.caption2).foregroundStyle(.gray)
            Slider(value: $deck.tempoPercent, in: -8...8)
            Text(String(format: "%+.1f%%", deck.tempoPercent))
                .font(.system(.caption2, design: .monospaced)).foregroundStyle(.white)
        }
    }

    private var eq: some View {
        HStack(spacing: 18) {
            KnobView(value: $deck.eqHigh, label: "HIGH")
            KnobView(value: $deck.eqMid, label: "MID")
            KnobView(value: $deck.eqLow, label: "LOW")
        }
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
