import SwiftUI
import UniformTypeIdentifiers

struct LibraryView: View {
    @ObservedObject var library: LibraryViewModel
    var deckID: String
    var onPick: (TrackRef) -> Void
    @StateObject private var online: OnlineLibraryViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var showImporter = false
    @State private var searchText = ""

    init(library: LibraryViewModel, deckID: String = "A", onPick: @escaping (TrackRef) -> Void) {
        self.library = library
        self.deckID = deckID
        self.onPick = onPick
        _online = StateObject(wrappedValue: OnlineLibraryViewModel(library: library))
    }

    private var accent: Color { DJ.accent(forDeckID: deckID) }

    var body: some View {
        NavigationStack {
            List {
                onlineLink
                if filteredTracks.isEmpty {
                    Label("No matching tracks", systemImage: "magnifyingglass")
                        .foregroundStyle(DJ.textDim)
                        .listRowBackground(DJ.panel)
                } else {
                    trackSection("INCLUDED", tracks: bundledTracks)
                    trackSection("IMPORTED", tracks: importedTracks)
                }
            }
            .scrollContentBackground(.hidden)
            .background(DJ.background)
            .searchable(text: $searchText, prompt: "Search tracks")
            .navigationTitle("Load Deck \(deckID)")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button { showImporter = true } label: {
                        Label("Import audio", systemImage: "plus")
                    }
                    .tint(accent)
                }
            }
            .fileImporter(isPresented: $showImporter,
                          allowedContentTypes: [.audio, .mp3, .wav, .mpeg4Audio],
                          allowsMultipleSelection: false) { result in
                if case let .success(urls) = result, let url = urls.first {
                    Task { await library.importFile(url) }
                }
            }
            .alert("Couldn't Import Track",
                   isPresented: Binding(get: { library.importError != nil },
                                        set: { if !$0 { library.dismissImportError() } })) {
                Button("OK") { library.dismissImportError() }
            } message: {
                Text(library.importError ?? "Unknown error")
            }
        }
        .preferredColorScheme(.dark)
    }

    private var onlineLink: some View {
        NavigationLink {
            OnlineLibraryView(online: online, deckID: deckID, onLoad: load)
        } label: {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Find tracks online").foregroundStyle(.white)
                    TechLabel(text: "Free releases you can mix")
                }
            } icon: {
                Image(systemName: "globe").foregroundStyle(accent)
            }
            .frame(minHeight: 44)
        }
        .listRowBackground(DJ.panel)
    }

    private func load(_ track: TrackRef) {
        onPick(track)
        dismiss()
    }

    @ViewBuilder
    private func trackSection(_ title: String, tracks: [TrackRef]) -> some View {
        if !tracks.isEmpty {
            Section {
                ForEach(tracks) { track in
                    trackRow(track)
                }
            } header: {
                TechLabel(text: title, color: accent.opacity(0.85))
            }
        }
    }

    private func trackRow(_ track: TrackRef) -> some View {
        Button {
            load(track)
            Haptics.tap()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: track.isBundled ? "waveform" : "arrow.down.circle")
                    .foregroundStyle(accent)
                    .frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text(track.title)
                        .font(.body.weight(.medium))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    if let artist = track.artist {
                        Text(artist).font(.caption).foregroundStyle(DJ.textDim).lineLimit(1)
                    }
                    if let origin = track.origin {
                        LicenseLabel(license: origin.license)
                    } else {
                        TechLabel(text: track.isBundled ? "INCLUDED LOOP" : "ON DEVICE")
                    }
                }
                Spacer(minLength: 8)
                if let bpm = bpm(fromTrackName: track.url.deletingPathExtension().lastPathComponent) {
                    Text(String(format: "%.0f", bpm))
                        .font(.caption.monospaced().weight(.semibold))
                        .foregroundStyle(accent)
                    TechLabel(text: "BPM")
                }
                Image(systemName: "arrow.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(DJ.textDim)
            }
            .frame(minHeight: 44)
            // Without this, a tap on the empty space between title and BPM does nothing.
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(DJ.panel)
        .swipeActions(edge: .trailing) {
            if !track.isBundled {
                Button(role: .destructive) { library.removeImported(track) } label: {
                    Label("Delete", systemImage: "trash")
                }
            }
        }
        .contextMenu {
            if let origin = track.origin {
                Link("Open on the \(origin.service)", destination: origin.pageURL)
                Link("Licence: \(origin.license.label)", destination: origin.license.url)
            }
            if !track.isBundled {
                Button(role: .destructive) { library.removeImported(track) } label: {
                    Label("Delete", systemImage: "trash")
                }
            }
        }
    }

    private var filteredTracks: [TrackRef] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return library.tracks }
        return library.tracks.filter {
            $0.title.localizedCaseInsensitiveContains(query)
                || ($0.artist?.localizedCaseInsensitiveContains(query) ?? false)
        }
    }

    private var bundledTracks: [TrackRef] { filteredTracks.filter(\.isBundled) }
    private var importedTracks: [TrackRef] { filteredTracks.filter { !$0.isBundled } }
}
