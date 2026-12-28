import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class LibraryViewModel: ObservableObject {
    @Published private(set) var tracks: [TrackRef] = []
    @Published private(set) var importError: String?

    private let supportDir: URL
    private let manifestURL: URL

    /// `directory` overrides where imported files live, for tests.
    init(directory: URL? = nil) {
        supportDir = directory
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("ImportedTracks", isDirectory: true)
        manifestURL = supportDir.appendingPathComponent("manifest.json")
        try? FileManager.default.createDirectory(at: supportDir, withIntermediateDirectories: true)
        reload()
    }

    func reload() {
        tracks = LocalTrackSource(imported: loadImported()).tracks()
    }

    /// Copy a security-scoped picked file into the sandbox and register it. The copy
    /// runs off the main thread: files can be large, or still downloading from iCloud.
    func importFile(_ picked: URL) async {
        let directory = supportDir
        do {
            let staged = try await Task.detached(priority: .userInitiated) {
                try Self.stage(picked, in: directory)
            }.value
            // Re-importing a file that's already in the library is a no-op.
            guard let staged else { return importError = nil }
            try add(staged, preferredName: picked.lastPathComponent,
                    title: picked.deletingPathExtension().lastPathComponent)
            importError = nil
        } catch {
            importError = error.localizedDescription
        }
    }

    /// Copies `picked` to a temporary name in `directory`, or returns nil when an
    /// identical file of the same name is already there.
    private nonisolated static func stage(_ picked: URL, in directory: URL) throws -> URL? {
        let needsStop = picked.startAccessingSecurityScopedResource()
        defer { if needsStop { picked.stopAccessingSecurityScopedResource() } }
        let existing = directory.appendingPathComponent(picked.lastPathComponent)
        if FileManager.default.contentsEqual(atPath: picked.path, andPath: existing.path) { return nil }
        let staged = directory.appendingPathComponent(".import-\(UUID().uuidString)")
        try FileManager.default.copyItem(at: picked, to: staged)
        return staged
    }

    /// Move a finished download into the library.
    func addDownload(_ track: OnlineTrack, from file: URL) throws -> TrackRef {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: " -"))
        let safeTitle = String(String.UnicodeScalarView(track.title.unicodeScalars.filter(allowed.contains)))
            .trimmingCharacters(in: .whitespaces)
        // The suffix keeps names unique, and stops the filename BPM guess from reading a
        // number that happens to end the title.
        let suffix = UUID().uuidString.prefix(8)
        let name = "\(safeTitle.isEmpty ? "Track" : String(safeTitle.prefix(60))) \(suffix)"
            + ".\(track.downloadURL.pathExtension)"
        return try add(file, preferredName: name, title: track.title,
                       artist: track.artist, origin: track.origin)
    }

    func track(fromSourceID sourceID: String) -> TrackRef? {
        tracks.first { $0.origin?.sourceID == sourceID }
    }

    /// Moves `file` into the library under a name nothing else uses, so two different
    /// files called "01 Intro.mp3" can't replace each other.
    @discardableResult
    private func add(_ file: URL, preferredName: String, title: String,
                     artist: String? = nil, origin: TrackOrigin? = nil) throws -> TrackRef {
        let base = (preferredName as NSString).deletingPathExtension
        let ext = (preferredName as NSString).pathExtension
        var dest = supportDir.appendingPathComponent(preferredName)
        var copy = 2
        while FileManager.default.fileExists(atPath: dest.path) {
            dest = supportDir.appendingPathComponent("\(base) (\(copy))").appendingPathExtension(ext)
            copy += 1
        }
        do {
            try FileManager.default.moveItem(at: file, to: dest)
        } catch {
            try? FileManager.default.removeItem(at: file)
            throw error
        }
        let ref = TrackRef(id: dest.lastPathComponent, title: title, url: dest,
                           isBundled: false, artist: artist, origin: origin)
        saveImported(loadImported() + [ref])
        reload()
        return ref
    }

    func dismissImportError() { importError = nil }

    /// Remove an imported track: delete the copied file and drop it from the manifest.
    /// Bundled demo tracks can't be removed.
    func removeImported(_ ref: TrackRef) {
        guard !ref.isBundled else { return }
        try? FileManager.default.removeItem(at: ref.url)
        var imported = loadImported()
        imported.removeAll { $0.id == ref.id }
        saveImported(imported)
        reload()
    }

    /// Files always live in supportDir; storing filenames only means the manifest
    /// survives container-path changes.
    private struct ManifestEntry: Codable {
        var file: String
        var title: String
        var artist: String?
        var origin: TrackOrigin?
    }

    private func loadImported() -> [TrackRef] {
        guard let data = try? Data(contentsOf: manifestURL) else { return [] }
        let entries: [ManifestEntry]
        if let current = try? JSONDecoder().decode([ManifestEntry].self, from: data) {
            entries = current
        } else if let names = try? JSONDecoder().decode([String].self, from: data) {
            // Earlier versions stored a plain list of filenames.
            entries = names.map {
                ManifestEntry(file: $0, title: ($0 as NSString).deletingPathExtension)
            }
        } else {
            return []
        }
        return entries.compactMap { entry in
            let url = supportDir.appendingPathComponent(entry.file)
            guard FileManager.default.fileExists(atPath: url.path) else { return nil }
            return TrackRef(id: entry.file, title: entry.title, url: url, isBundled: false,
                            artist: entry.artist, origin: entry.origin)
        }
    }

    private func saveImported(_ refs: [TrackRef]) {
        let entries = refs.map {
            ManifestEntry(file: $0.url.lastPathComponent, title: $0.title,
                          artist: $0.artist, origin: $0.origin)
        }
        if let data = try? JSONEncoder().encode(entries) {
            try? data.write(to: manifestURL, options: .atomic)
        }
    }
}
