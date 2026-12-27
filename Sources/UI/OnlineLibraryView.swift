import SwiftUI

/// Searches openly licensed releases. Pushed inside the library sheet's NavigationStack.
struct OnlineLibraryView: View {
    @ObservedObject var online: OnlineLibraryViewModel
    var deckID: String
    var onLoad: (TrackRef) -> Void

    private static let genres = ["Techno", "House", "Dub", "Drum and bass", "Hip hop", "Ambient"]
    private var accent: Color { DJ.accent(forDeckID: deckID) }

    var body: some View {
        List {
            Section {
                genreRow
                Toggle("OK for paid gigs only", isOn: $online.commercialUseOnly)
                    .tint(accent)
                    .listRowBackground(DJ.panel)
            } footer: {
                Text("Free releases from the Internet Archive whose licence allows mixing. Licences are set by the uploader.")
            }
            results
        }
        .scrollContentBackground(.hidden)
        .background(DJ.background)
        .searchable(text: $online.query, placement: searchPlacement, prompt: "Artist, release or genre")
        .onSubmit(of: .search) { runSearch() }
        .onChange(of: online.commercialUseOnly) { runSearch() }
        .navigationTitle("Find Online")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .task {
            if online.searchPhase == .idle { await online.search() }
        }
    }

    /// Keeps the field on screen: on iPhone a pushed list otherwise hides it until pulled down.
    private var searchPlacement: SearchFieldPlacement {
        #if os(iOS)
        .navigationBarDrawer(displayMode: .always)
        #else
        .automatic
        #endif
    }

    private var genreRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Self.genres, id: \.self) { genre in
                    Button(genre) {
                        online.query = genre
                        runSearch()
                    }
                    .buttonStyle(.bordered)
                    .tint(accent)
                }
            }
        }
        .listRowBackground(DJ.panel)
    }

    @ViewBuilder private var results: some View {
        Section {
            ForEach(online.releases) { release in
                NavigationLink {
                    OnlineReleaseView(online: online, release: release, deckID: deckID, onLoad: onLoad)
                } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(release.title)
                            .font(.body.weight(.medium))
                            .foregroundStyle(.white)
                            .lineLimit(2)
                        if let artist = release.artist {
                            Text(artist).font(.caption).foregroundStyle(DJ.textDim).lineLimit(1)
                        }
                        LicenseLabel(license: release.license)
                    }
                    .frame(minHeight: 44)
                }
                .listRowBackground(DJ.panel)
            }
            switch online.searchPhase {
            case .loading:
                ProgressView().frame(maxWidth: .infinity, minHeight: 44).listRowBackground(DJ.panel)
            case let .failed(message):
                RetryRow(message: message) { runSearch() }
            case .loaded where online.releases.isEmpty && !online.hasMore:
                Label("No matching releases", systemImage: "magnifyingglass")
                    .foregroundStyle(DJ.textDim)
                    .listRowBackground(DJ.panel)
            case .loaded where online.hasMore:
                Button("Show more") { Task { await online.loadMore() } }
                    .tint(accent)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .listRowBackground(DJ.panel)
            case .idle, .loaded:
                EmptyView()
            }
        }
    }

    private func runSearch() { Task { await online.search() } }
}

private struct OnlineReleaseView: View {
    @ObservedObject var online: OnlineLibraryViewModel
    let release: OnlineRelease
    let deckID: String
    let onLoad: (TrackRef) -> Void
    @State private var download: Task<Void, Never>?

    private var accent: Color { DJ.accent(forDeckID: deckID) }

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text(release.title).font(.headline).foregroundStyle(.white)
                    if let artist = release.artist {
                        Text(artist).font(.subheadline).foregroundStyle(DJ.textDim)
                    }
                    LicenseLabel(license: release.license)
                }
                .listRowBackground(DJ.panel)
                Link("Licence terms", destination: release.license.url)
                    .tint(accent)
                    .listRowBackground(DJ.panel)
                Link("Open on the Internet Archive", destination: release.pageURL)
                    .tint(accent)
                    .listRowBackground(DJ.panel)
            }
            Section {
                ForEach(online.tracks) { track in
                    trackRow(track).listRowBackground(DJ.panel)
                }
                switch online.tracksPhase {
                case .loading:
                    ProgressView().frame(maxWidth: .infinity, minHeight: 44).listRowBackground(DJ.panel)
                case let .failed(message):
                    RetryRow(message: message) { Task { await online.open(release) } }
                case .loaded where online.tracks.isEmpty:
                    Text("This release has no audio the decks can play.")
                        .foregroundStyle(DJ.textDim)
                        .listRowBackground(DJ.panel)
                case .idle, .loaded:
                    EmptyView()
                }
            } header: {
                TechLabel(text: "Tap a track to load Deck \(deckID)", color: accent.opacity(0.85))
            } footer: {
                if let error = online.downloadError {
                    Text(error).foregroundStyle(.red)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(DJ.background)
        .navigationTitle("Release")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .task { await online.open(release) }
        // Leaving the screen means the deck is no longer waiting for this track.
        .onDisappear { download?.cancel() }
    }

    private func trackRow(_ track: OnlineTrack) -> some View {
        HStack(spacing: 12) {
            Button { start(track, loadsDeck: true) } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(track.title)
                        .font(.body.weight(.medium))
                        .foregroundStyle(track.fitsOnDeck ? .white : DJ.textDim)
                        .lineLimit(2)
                    TechLabel(text: detail(track))
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .accessibilityHint("Loads deck \(deckID)")

            if online.downloadingID == track.id {
                ProgressView().frame(width: 44, height: 44)
            } else if online.isSaved(track) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(accent)
                    .frame(width: 44, height: 44)
                    .accessibilityLabel("In your library")
            } else if track.fitsOnDeck {
                Button { start(track, loadsDeck: false) } label: {
                    Image(systemName: "arrow.down.circle")
                        .foregroundStyle(accent)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Save \(track.title) to library")
            }
        }
        .buttonStyle(.plain)
        .disabled(!track.fitsOnDeck || online.downloadingID != nil)
    }

    private func detail(_ track: OnlineTrack) -> String {
        var parts: [String] = []
        if let seconds = track.durationSeconds {
            parts.append(Duration.seconds(seconds.rounded()).formatted(.time(pattern: .minuteSecond)))
        }
        if let bytes = track.byteCount {
            parts.append(bytes.formatted(.byteCount(style: .file)))
        }
        if !track.fitsOnDeck { parts.append("Too long for a deck") }
        return parts.joined(separator: " · ")
    }

    private func start(_ track: OnlineTrack, loadsDeck: Bool) {
        Haptics.tap()
        download = Task {
            guard let ref = await online.save(track), loadsDeck, !Task.isCancelled else { return }
            onLoad(ref)
        }
    }
}

struct LicenseLabel: View {
    let license: ContentLicense

    var body: some View {
        TechLabel(text: license.allowsCommercialUse
                  ? license.label : "\(license.label) · non-commercial only",
                  color: license.allowsCommercialUse ? .green.opacity(0.8) : .orange.opacity(0.9))
    }
}

private struct RetryRow: View {
    let message: String
    let retry: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(message, systemImage: "wifi.exclamationmark").foregroundStyle(DJ.textDim)
            Button("Try again", action: retry).buttonStyle(.bordered)
        }
        .listRowBackground(DJ.panel)
    }
}
