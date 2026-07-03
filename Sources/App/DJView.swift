import SwiftUI

struct DJView: View {
    @EnvironmentObject var app: AppModel
    @Environment(\.horizontalSizeClass) private var hSize
    @State private var browsingDeck: DeckViewModel?

    var body: some View {
        Group {
            if hSize == .compact { compactLayout } else { regularLayout }
        }
        .background(Color.black.ignoresSafeArea())
        .sheet(item: Binding(get: { browsingDeck.map { IdentifiedDeck(deck: $0) } },
                             set: { browsingDeck = $0?.deck })) { wrapper in
            LibraryView(library: app.library) { ref in
                wrapper.deck.load(url: ref.url)
            }
        }
        .overlay(alignment: .top) {
            if let err = app.engineError {
                Text(err)
                    .font(.caption).foregroundStyle(.white)
                    .padding(8).frame(maxWidth: .infinity)
                    .background(.red.opacity(0.85))
            }
        }
    }

    private var regularLayout: some View {
        HStack(spacing: 10) {
            DeckView(deck: app.deckA) { browsingDeck = app.deckA }.frame(maxWidth: .infinity)
            centerColumn.frame(width: 280)
            DeckView(deck: app.deckB) { browsingDeck = app.deckB }.frame(maxWidth: .infinity)
        }
        .padding(10)
    }

    private var compactLayout: some View {
        VStack(spacing: 8) {
            waveStack.frame(height: 96)
            HStack(alignment: .top, spacing: 8) {
                DeckView(deck: app.deckA, compact: true) { browsingDeck = app.deckA }
                DeckView(deck: app.deckB, compact: true) { browsingDeck = app.deckB }
            }
            crossfaderRow
            Spacer(minLength: 0)
        }
        .padding(8)
    }

    private var centerColumn: some View {
        VStack(spacing: 12) {
            waveStack
            crossfaderRow
        }
    }

    private var waveStack: some View {
        VStack(spacing: 6) {
            WaveformView(bins: app.deckA.bins, positionSeconds: app.deckA.positionSeconds,
                         durationSeconds: app.deckA.durationSeconds, color: .cyan)
            WaveformView(bins: app.deckB.bins, positionSeconds: app.deckB.positionSeconds,
                         durationSeconds: app.deckB.durationSeconds, color: .orange)
        }
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    private var crossfaderRow: some View {
        VStack(spacing: 2) {
            CrossfaderView(value: $app.mixer.crossfader).frame(height: 40)
            HStack { Text("A").foregroundStyle(.cyan); Spacer(); Text("B").foregroundStyle(.orange) }
                .font(.caption2)
        }
    }
}

/// Wrapper so a DeckViewModel can drive a `.sheet(item:)`.
private struct IdentifiedDeck: Identifiable {
    let deck: DeckViewModel
    var id: String { deck.id }
}
