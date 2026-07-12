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
        let bundled = [
            (file: "midnight_house_124", title: "Midnight House"),
            (file: "warehouse_techno_132", title: "Warehouse Techno"),
            (file: "neon_garage_130", title: "Neon Garage"),
            (file: "acid_rush_128", title: "Acid Rush")
        ]
        return bundled.compactMap { track in
            guard let url = Bundle.main.url(forResource: track.file, withExtension: "wav",
                                            subdirectory: "DemoLoops")
                ?? Bundle.main.url(forResource: track.file, withExtension: "wav") else { return nil }
            return TrackRef(id: track.file, title: track.title,
                            url: url, isBundled: true)
        }
    }
}
