import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class LibraryViewModel: ObservableObject {
    @Published private(set) var tracks: [TrackRef] = []
    @Published private(set) var importError: String?

    private let supportDir: URL
    private let manifestURL: URL

    init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        supportDir = base.appendingPathComponent("ImportedTracks", isDirectory: true)
        manifestURL = supportDir.appendingPathComponent("manifest.json")
        try? FileManager.default.createDirectory(at: supportDir, withIntermediateDirectories: true)
        reload()
    }

    func reload() {
        tracks = LocalTrackSource(imported: loadImported()).tracks()
    }

    /// Copy a security-scoped picked file into the sandbox and register it.
    func importFile(_ picked: URL) {
        let needsStop = picked.startAccessingSecurityScopedResource()
        defer { if needsStop { picked.stopAccessingSecurityScopedResource() } }
        let dest = supportDir.appendingPathComponent(picked.lastPathComponent)
        try? FileManager.default.removeItem(at: dest)
        do {
            try FileManager.default.copyItem(at: picked, to: dest)
            var imported = loadImported()
            let ref = TrackRef(id: dest.lastPathComponent,
                               title: dest.deletingPathExtension().lastPathComponent,
                               url: dest, isBundled: false)
            imported.removeAll { $0.id == ref.id }
            imported.append(ref)
            saveImported(imported)
            reload()
            importError = nil
        } catch {
            importError = error.localizedDescription
        }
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

    private func loadImported() -> [TrackRef] {
        guard let data = try? Data(contentsOf: manifestURL),
              let names = try? JSONDecoder().decode([String].self, from: data) else { return [] }
        // Files always live in supportDir; store filenames only so the manifest survives container-path changes.
        return names.compactMap { name in
            let url = supportDir.appendingPathComponent(name)
            guard FileManager.default.fileExists(atPath: url.path) else { return nil }
            return TrackRef(id: name,
                            title: url.deletingPathExtension().lastPathComponent,
                            url: url, isBundled: false)
        }
    }

    private func saveImported(_ refs: [TrackRef]) {
        let names = refs.map { $0.url.lastPathComponent }
        if let data = try? JSONEncoder().encode(names) {
            try? data.write(to: manifestURL, options: .atomic)
        }
    }
}
