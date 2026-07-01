import SwiftUI

struct TransportControls: View {
    @ObservedObject var deck: DeckViewModel

    var body: some View {
        HStack(spacing: 16) {
            Button { deck.cue() } label: {
                Image(systemName: "backward.end.fill").font(.title2)
            }
            Button { deck.togglePlay() } label: {
                Image(systemName: deck.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                    .font(.system(size: 44))
                    .foregroundStyle(.green)
            }
        }
        .foregroundStyle(.white)
        .disabled(deck.loadState != .loaded)
    }
}
