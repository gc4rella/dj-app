import SwiftUI
import UniformTypeIdentifiers

struct LibraryView: View {
    @ObservedObject var library: LibraryViewModel
    var onPick: (TrackRef) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var showImporter = false

    var body: some View {
        NavigationStack {
            List(library.tracks) { track in
                Button { onPick(track); dismiss() } label: {
                    HStack {
                        Image(systemName: track.isBundled ? "waveform" : "square.and.arrow.down")
                        Text(track.title)
                        Spacer()
                    }
                }
            }
            .navigationTitle("Library")
            .toolbar {
                Button { showImporter = true } label: { Image(systemName: "plus") }
            }
            .fileImporter(isPresented: $showImporter,
                          allowedContentTypes: [.audio, .mp3, .wav, .mpeg4Audio],
                          allowsMultipleSelection: false) { result in
                if case let .success(urls) = result, let url = urls.first {
                    library.importFile(url)
                }
            }
        }
    }
}
