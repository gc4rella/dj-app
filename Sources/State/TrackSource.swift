import Foundation

/// Abstracts where tracks come from. A future SpotifyBrowseSource conforms here (browse only).
protocol TrackSource {
    func tracks() -> [TrackRef]
}

/// Bundled demo loops + user-imported files (persisted in Application Support).
struct LocalTrackSource: TrackSource {
    let imported: [TrackRef]

    func tracks() -> [TrackRef] {
        bundledLoops() + imported
    }

    private func bundledLoops() -> [TrackRef] {
        ["house_124", "techno_128", "deep_120", "funk_126"].compactMap { name in
            guard let url = Bundle.main.url(forResource: name, withExtension: "wav",
                                            subdirectory: "DemoLoops")
                ?? Bundle.main.url(forResource: name, withExtension: "wav") else { return nil }
            return TrackRef(id: name, title: name.replacingOccurrences(of: "_", with: " "),
                            url: url, isBundled: true)
        }
    }
}
