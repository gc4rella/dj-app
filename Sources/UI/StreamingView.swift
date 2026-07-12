import SwiftUI

struct StreamingView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase

    @State private var input: String
    @State private var media: YouTubeMedia?
    @State private var isPlaying = false
    @State private var volume: Double = 0.85

    init(initialInput: String = "") {
        _input = State(initialValue: initialInput)
        _media = State(initialValue: YouTubeMedia.parse(initialInput))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    serviceHeader
                    inputBar
                    inputHint

                    if let media {
                        player(media)
                    } else {
                        playerPlaceholder
                    }

                    Button(action: searchYouTube) {
                        Label(input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                              ? "Open YouTube in Browser" : "Search YouTube in Browser",
                              systemImage: "magnifyingglass")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .tint(.white)
                }
                .frame(maxWidth: 960)
                .padding(16)
                .frame(maxWidth: .infinity)
            }
            .background(DJ.background.ignoresSafeArea())
            .navigationTitle("Listen")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { isPlaying = false; dismiss() } label: {
                        Image(systemName: "xmark")
                    }
                    .accessibilityLabel("Close player")
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private var serviceHeader: some View {
        HStack(spacing: 12) {
            Image(systemName: "play.rectangle.fill")
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(Color(red: 1, green: 0.1, blue: 0.12))
                .frame(width: 44, height: 44)
                .background(DJ.panelRaised, in: RoundedRectangle(cornerRadius: 6))
            VStack(alignment: .leading, spacing: 2) {
                Text("YOUTUBE")
                    .font(.headline.weight(.bold))
                TechLabel(text: "STREAM PLAYER", color: .white.opacity(0.55))
            }
            Spacer()
            if let media {
                TechLabel(text: media.kindLabel, color: .red)
            }
        }
    }

    private var inputBar: some View {
        HStack(spacing: 8) {
            inputField
            Button(action: submitInput) {
                Image(systemName: YouTubeMedia.parse(input) == nil ? "magnifyingglass" : "play.fill")
                    .font(.system(size: 15, weight: .bold))
                    .frame(width: 44, height: 44)
                    .foregroundStyle(.white)
                    .background(Color.red, in: RoundedRectangle(cornerRadius: 6))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(YouTubeMedia.parse(input) == nil ? "Search YouTube" : "Load video")
        }
        .padding(6)
        .background(DJ.inset, in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(DJ.edge, lineWidth: 1))
    }

    private var inputHint: some View {
        Text(YouTubeMedia.parse(input) == nil
             ? "Free text search opens YouTube in your browser — the app can't control playback there. Paste a video/playlist link or ID to play it in-app."
             : "This will load in the in-app player, controllable from here.")
            .font(.caption2)
            .foregroundStyle(.white.opacity(0.55))
    }

    @ViewBuilder private var inputField: some View {
        #if os(iOS)
        TextField("Search or paste a YouTube link", text: $input)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .keyboardType(.URL)
            .submitLabel(.go)
            .onSubmit(submitInput)
        #else
        TextField("Search or paste a YouTube link", text: $input)
            .onSubmit(submitInput)
        #endif
    }

    private func player(_ media: YouTubeMedia) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            YouTubePlayerView(media: media,
                              isPlaying: isPlaying && scenePhase == .active,
                              volume: volume)
                .aspectRatio(16 / 9, contentMode: .fit)
                .frame(minHeight: 200)

            streamingTransport

            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    TechLabel(text: media.kindLabel)
                    Text(media.displayID)
                        .font(.caption.monospaced())
                        .foregroundStyle(.white)
                        .lineLimit(1)
                }
                Spacer()
                Button {
                    openURL(media.externalURL)
                } label: {
                    Image(systemName: "arrow.up.forward.app")
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.bordered)
                .accessibilityLabel("Open in YouTube")

                Button {
                    self.media = nil
                    isPlaying = false
                } label: {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.bordered)
                .accessibilityLabel("Replace video")
            }
        }
    }

    /// Deck-style transport for this stream. It's an independent audio source —
    /// not routed through the mixer, so no EQ/waveform/crossfader/sync here.
    private var streamingTransport: some View {
        HStack(spacing: 14) {
            Button {
                isPlaying.toggle()
                Haptics.tap()
            } label: {
                Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(isPlaying ? Color.black : .red)
                    .frame(width: 52, height: 52)
                    .background(Circle().fill(isPlaying ? AnyShapeStyle(Color.red) : AnyShapeStyle(DJ.panelRaised)))
                    .overlay(Circle().stroke(isPlaying ? Color.red : DJ.edge, lineWidth: 1.5))
                    .shadow(color: isPlaying ? Color.red.opacity(0.6) : .clear, radius: 8)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isPlaying ? "Pause stream" : "Play stream")

            VStack(alignment: .leading, spacing: 4) {
                TechLabel(text: "VOL", color: .white.opacity(0.55))
                Slider(value: $volume, in: 0...1)
                    .tint(.red)
            }
        }
        .padding(10)
        .background(DJ.inset, in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(DJ.edge, lineWidth: 1))
    }

    private var playerPlaceholder: some View {
        ZStack {
            Rectangle().fill(.black)
            VStack(spacing: 10) {
                Image(systemName: "play.rectangle")
                    .font(.system(size: 46, weight: .light))
                    .foregroundStyle(.white.opacity(0.5))
                TechLabel(text: "YOUTUBE PLAYER")
            }
        }
        .aspectRatio(16 / 9, contentMode: .fit)
        .frame(minHeight: 200)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(DJ.edge, lineWidth: 1))
    }

    private func submitInput() {
        if let parsed = YouTubeMedia.parse(input) {
            media = parsed
            isPlaying = false
            Haptics.success()
        } else {
            searchYouTube()
        }
    }

    private func searchYouTube() {
        let query = input.trimmingCharacters(in: .whitespacesAndNewlines)
        openURL(YouTubeMedia.searchURL(for: query))
    }
}

#Preview {
    StreamingView(initialInput: "https://www.youtube.com/watch?v=M7lc1UVf-VE")
}
