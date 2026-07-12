import Foundation

struct YouTubeMedia: Equatable, Hashable, Identifiable, Sendable {
    enum Kind: Equatable, Hashable, Sendable {
        case video(id: String, playlistID: String?)
        case playlist(id: String)
    }

    let kind: Kind

    var id: String {
        switch kind {
        case let .video(id, playlistID): "video:\(id):\(playlistID ?? "")"
        case let .playlist(id): "playlist:\(id)"
        }
    }

    var displayID: String {
        switch kind {
        case let .video(id, _): id
        case let .playlist(id): id
        }
    }

    var kindLabel: String {
        switch kind {
        case .video: "VIDEO"
        case .playlist: "PLAYLIST"
        }
    }

    static func parse(_ rawValue: String) -> YouTubeMedia? {
        let value = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return nil }

        if isVideoID(value) {
            return YouTubeMedia(kind: .video(id: value, playlistID: nil))
        }
        if isRecognizablePlaylistID(value) {
            return YouTubeMedia(kind: .playlist(id: value))
        }

        let candidate: String
        if value.contains("://") {
            candidate = value
        } else if value.hasPrefix("youtu.be/") || value.contains("youtube.com/") {
            candidate = "https://\(value)"
        } else {
            return nil
        }

        guard let components = URLComponents(string: candidate),
              let host = components.host?.lowercased(),
              components.scheme == "https" || components.scheme == "http",
              isYouTubeHost(host)
        else { return nil }

        let query = Dictionary(
            components.queryItems?.map { ($0.name, $0.value ?? "") } ?? [],
            uniquingKeysWith: { first, _ in first }
        )
        let playlistID = query["list"].flatMap { isPlaylistID($0) ? $0 : nil }
        let parts = components.path.split(separator: "/").map(String.init)

        if host == "youtu.be", let candidateID = parts.first, isVideoID(candidateID) {
            return YouTubeMedia(kind: .video(id: candidateID, playlistID: playlistID))
        }

        if parts.first == "watch", let candidateID = query["v"], isVideoID(candidateID) {
            return YouTubeMedia(kind: .video(id: candidateID, playlistID: playlistID))
        }

        if let route = parts.first,
           ["embed", "shorts", "live"].contains(route),
           let candidateID = parts.dropFirst().first,
           candidateID != "videoseries",
           isVideoID(candidateID) {
            return YouTubeMedia(kind: .video(id: candidateID, playlistID: playlistID))
        }

        if let playlistID {
            return YouTubeMedia(kind: .playlist(id: playlistID))
        }
        return nil
    }

    static func searchURL(for query: String) -> URL {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return URL(string: "https://www.youtube.com")! }
        var components = URLComponents(string: "https://www.youtube.com/results")!
        components.queryItems = [URLQueryItem(name: "search_query", value: trimmed)]
        return components.url!
    }

    var externalURL: URL {
        var components: URLComponents
        switch kind {
        case let .video(id, playlistID):
            components = URLComponents(string: "https://www.youtube.com/watch")!
            components.queryItems = [URLQueryItem(name: "v", value: id)]
            if let playlistID {
                components.queryItems?.append(URLQueryItem(name: "list", value: playlistID))
            }
        case let .playlist(id):
            components = URLComponents(string: "https://www.youtube.com/playlist")!
            components.queryItems = [URLQueryItem(name: "list", value: id)]
        }
        return components.url!
    }

    func embedURL(origin: URL) -> URL {
        let path: String
        var queryItems: [URLQueryItem] = []
        switch kind {
        case let .video(id, playlistID):
            path = "/embed/\(id)"
            if let playlistID { queryItems.append(URLQueryItem(name: "list", value: playlistID)) }
        case let .playlist(id):
            path = "/embed/videoseries"
            queryItems.append(URLQueryItem(name: "list", value: id))
        }
        var components = URLComponents()
        components.scheme = "https"
        components.host = "www.youtube.com"
        components.path = path
        queryItems.append(contentsOf: [
            URLQueryItem(name: "playsinline", value: "1"),
            URLQueryItem(name: "autoplay", value: "0"),
            URLQueryItem(name: "enablejsapi", value: "1"),
            URLQueryItem(name: "rel", value: "0"),
            URLQueryItem(name: "origin", value: origin.absoluteString)
        ])
        components.queryItems = queryItems
        return components.url!
    }

    private static func isYouTubeHost(_ host: String) -> Bool {
        host == "youtu.be"
            || host == "youtube.com"
            || host.hasSuffix(".youtube.com")
            || host == "youtube-nocookie.com"
            || host.hasSuffix(".youtube-nocookie.com")
    }

    private static func isVideoID(_ value: String) -> Bool {
        value.count == 11 && value.allSatisfy(isIdentifierCharacter)
    }

    private static func isPlaylistID(_ value: String) -> Bool {
        (10...80).contains(value.count) && value.allSatisfy(isIdentifierCharacter)
    }

    private static func isRecognizablePlaylistID(_ value: String) -> Bool {
        let prefixes = ["PL", "UU", "LL", "FL", "RD", "OLAK5uy_", "WL"]
        return isPlaylistID(value) && prefixes.contains { value.hasPrefix($0) }
    }

    private static func isIdentifierCharacter(_ character: Character) -> Bool {
        character.isLetter || character.isNumber || character == "_" || character == "-"
    }
}
