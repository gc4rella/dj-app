import SwiftUI

struct DJView: View {
    @EnvironmentObject var app: AppModel
    @State private var browsingDeck: DeckViewModel?
    @State private var focusedDeckID = "A"
    @State private var showStreaming: Bool = {
        #if DEBUG
        ProcessInfo.processInfo.environment["DJ_SHOW_STREAMING"] == "1"
        #else
        false
        #endif
    }()

    var body: some View {
        GeometryReader { proxy in
            if usesWideConsole(for: proxy.size) {
                regularLayout
            } else if LandscapeConsole.fits(proxy.size) {
                LandscapeConsole(deckA: app.deckA, deckB: app.deckB, mixer: app.mixer,
                                 coach: app.coach,
                                 size: proxy.size,
                                 onBrowse: { browsingDeck = $0 },
                                 onListen: { showStreaming = true })
            } else {
                focusedLayout(compactDeck: proxy.size.width < 600 || proxy.size.height < 700,
                              compactLayout: CompactDeckLayout(screenHeight: proxy.size.height))
            }
        }
        .background(
            LinearGradient(colors: [Color(red: 0.07, green: 0.075, blue: 0.095), DJ.background, .black],
                           startPoint: .top, endPoint: .bottom)
            .ignoresSafeArea()
        )
        .sheet(item: Binding(get: { browsingDeck.map { IdentifiedDeck(deck: $0) } },
                             set: { browsingDeck = $0?.deck })) { wrapper in
            LibraryView(library: app.library,
                        deckID: wrapper.deck.id) { ref in
                wrapper.deck.load(track: ref)
            }
        }
        .streamingPresentation(isPresented: $showStreaming) {
            StreamingView(initialInput: debugStreamingInput)
                .onAppear { app.pauseAllDecks() }
        }
        .overlay(alignment: .top) { CoachOverlay(coach: app.coach) }
        .overlay(alignment: .top) {
            if let err = app.engineError {
                HStack(spacing: 8) {
                    Text(err).font(.caption).foregroundStyle(.white)
                    Spacer(minLength: 0)
                    Button { app.engineError = nil } label: {
                        Image(systemName: "xmark").font(.caption.weight(.bold)).foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Dismiss error")
                }
                .padding(10)
                .background(.red.opacity(0.9))
            }
        }
    }

    private func usesWideConsole(for size: CGSize) -> Bool {
        size.width >= 960 && size.height >= 680
    }

    private var regularLayout: some View {
        VStack(spacing: 8) {
            performanceBar
            HStack(spacing: 10) {
                DeckView(deck: app.deckA, syncWith: app.deckB) { browsingDeck = app.deckA }
                    .frame(maxWidth: .infinity)
                centerColumn.frame(width: 270)
                DeckView(deck: app.deckB, syncWith: app.deckA) { browsingDeck = app.deckB }
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(10)
    }

    private func focusedLayout(compactDeck: Bool, compactLayout: CompactDeckLayout) -> some View {
        VStack(spacing: 8) {
            performanceBar
            waveStack.frame(height: compactDeck ? compactLayout.waveformHeight : 88)
            DeckFocusSelector(deckA: app.deckA, deckB: app.deckB, selection: $focusedDeckID)
            ScrollView(.vertical, showsIndicators: false) {
                DeckView(deck: focusedDeck, syncWith: oppositeDeck, compact: compactDeck,
                         compactLayout: compactLayout) {
                    browsingDeck = focusedDeck
                }
                .id(focusedDeck.id)
            }
            .scrollBounceBehavior(.basedOnSize)
            crossfaderRow
        }
        .padding(.horizontal, 8)
        .padding(.bottom, 8)
    }

    private var performanceBar: some View {
        HStack(spacing: 9) {
            Image(systemName: "waveform.path")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(.white)
            Text("DJ")
                .font(.headline.weight(.black))
                .foregroundStyle(.white)
            TechLabel(text: "PERFORMANCE", color: .white.opacity(0.5))
            Spacer(minLength: 8)
            CoachButton(coach: app.coach)
            Button {
                showStreaming = true
            } label: {
                Label("LISTEN", systemImage: "play.rectangle.fill")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 44)
                    .background(Color.red.opacity(0.86), in: RoundedRectangle(cornerRadius: 6))
            }
            .buttonStyle(.plain)
            .help("Open the YouTube player")
        }
        .padding(.leading, 12)
        .padding(.trailing, 4)
        .frame(minHeight: 44)
        .background(DJ.inset.opacity(0.92), in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(DJ.edge, lineWidth: 1))
    }

    private var centerColumn: some View {
        VStack(spacing: 12) {
            waveStack
            crossfaderRow
        }
    }

    private var waveStack: some View {
        VStack(spacing: 6) {
            DeckWaveform(deck: app.deckA, color: DJ.accentA)
            DeckWaveform(deck: app.deckB, color: DJ.accentB)
        }
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(DJ.edge, lineWidth: 1))
    }

    private var crossfaderRow: some View {
        CrossfaderRow(mixer: app.mixer)
    }

    private var focusedDeck: DeckViewModel { focusedDeckID == "B" ? app.deckB : app.deckA }
    private var oppositeDeck: DeckViewModel { focusedDeckID == "B" ? app.deckA : app.deckB }

    private var debugStreamingInput: String {
        #if DEBUG
        ProcessInfo.processInfo.environment["DJ_YOUTUBE_URL"] ?? ""
        #else
        ""
        #endif
    }
}

private struct DeckFocusSelector: View {
    @ObservedObject var deckA: DeckViewModel
    @ObservedObject var deckB: DeckViewModel
    @Binding var selection: String

    var body: some View {
        HStack(spacing: 6) {
            segment(for: deckA)
            segment(for: deckB)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Focused deck")
    }

    private func segment(for deck: DeckViewModel) -> some View {
        let accent = DJ.accent(forDeckID: deck.id)
        let selected = selection == deck.id
        return Button {
            selection = deck.id
            Haptics.detent()
        } label: {
            HStack(spacing: 8) {
                Text(deck.id)
                    .font(.caption.monospaced().weight(.black))
                    .foregroundStyle(selected ? .black : accent)
                    .frame(width: 28, height: 28)
                    .background(selected ? accent : .clear,
                                in: RoundedRectangle(cornerRadius: 5))
                    .overlay(RoundedRectangle(cornerRadius: 5).stroke(accent.opacity(0.7), lineWidth: 1))
                VStack(alignment: .leading, spacing: 1) {
                    Text(deck.metadata.title)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    TechLabel(text: deck.isPlaying ? "PLAYING" : deck.loadState == .loaded ? "READY" : "EMPTY",
                              color: deck.isPlaying ? accent : DJ.textDim)
                }
                Spacer(minLength: 0)
                if deck.isPlaying {
                    Image(systemName: "waveform")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(accent)
                }
            }
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(selected ? accent.opacity(0.12) : DJ.panel,
                        in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6)
                .stroke(selected ? accent.opacity(0.8) : DJ.edge, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Deck \(deck.id), \(deck.metadata.title)")
        .accessibilityValue(selected ? "Selected" : deck.isPlaying ? "Playing" : "Not selected")
    }
}

/// Observes one deck directly so waveform position changes actually invalidate
/// this view. Dragging the waveform seeks under the fixed playhead.
struct DeckWaveform: View {
    @ObservedObject var deck: DeckViewModel
    var color: Color
    @State private var dragStartSeconds: Double?

    private let secondsPerPoint = 1.0 / (200.0 * 2.0)

    var body: some View {
        WaveformView(bins: deck.bins, positionSeconds: deck.positionSeconds,
                     durationSeconds: deck.durationSeconds, color: color,
                     cueSeconds: deck.loadState == .loaded ? deck.cuePointSeconds : nil,
                     beatgrid: deck.loadState == .loaded ? deck.beatgrid : nil)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 2)
                .onChanged { gesture in
                    if dragStartSeconds == nil { dragStartSeconds = deck.positionSeconds }
                    deck.seek(toSeconds: (dragStartSeconds ?? 0)
                              - Double(gesture.translation.width) * secondsPerPoint)
                }
                .onEnded { _ in dragStartSeconds = nil })
            .contextMenu {
                Button("Start bars at the playhead", systemImage: "1.square") {
                    deck.setBarStart(); Haptics.success()
                }
                .disabled(deck.beatgrid == nil)
            }
            .accessibilityLabel("Deck \(deck.id) waveform")
            .accessibilityAction(named: "Start bars at the playhead") { deck.setBarStart() }
            .accessibilityValue("\(Int(deck.positionSeconds)) seconds")
            .accessibilityAdjustableAction { direction in
                let delta = direction == .increment ? 5.0 : -5.0
                deck.seek(toSeconds: deck.positionSeconds + delta)
            }
    }
}

private struct CrossfaderRow: View {
    @ObservedObject var mixer: MixerViewModel

    var body: some View {
        VStack(spacing: 2) {
            CrossfaderView(value: $mixer.crossfader).frame(height: 44)
            HStack {
                TechLabel(text: "A", color: DJ.accentA)
                Spacer()
                TechLabel(text: "CROSSFADER")
                Spacer()
                TechLabel(text: "B", color: DJ.accentB)
            }
        }
    }
}

private struct IdentifiedDeck: Identifiable {
    let deck: DeckViewModel
    var id: String { deck.id }
}

private extension View {
    @ViewBuilder
    func streamingPresentation<Content: View>(isPresented: Binding<Bool>,
                                              @ViewBuilder content: @escaping () -> Content) -> some View {
        #if os(iOS)
        fullScreenCover(isPresented: isPresented, content: content)
        #else
        sheet(isPresented: isPresented, content: content)
        #endif
    }
}
