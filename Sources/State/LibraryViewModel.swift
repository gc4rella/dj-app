import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class LibraryViewModel: ObservableObject {
    @Published private(set) var tracks: [TrackRef] = []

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
        } catch { /* surfaced by absence of new row; non-fatal */ }
    }

    private func loadImported() -> [TrackRef] {
        guard let data = try? Data(contentsOf: manifestURL),
              let refs = try? JSONDecoder().decode([TrackRef].self, from: data) else { return [] }
        // Drop refs whose files vanished.
        return refs.filter { FileManager.default.fileExists(atPath: $0.url.path) }
    }

    private func saveImported(_ refs: [TrackRef]) {
        if let data = try? JSONEncoder().encode(refs) { try? data.write(to: manifestURL) }
    }
}
