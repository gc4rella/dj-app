import Foundation

/// Openly licensed netlabel releases on the Internet Archive. The read API needs no
/// key. Only releases whose licence permits adaptations are returned, because a DJ
/// mix may count as one.
struct InternetArchiveCatalog: OnlineCatalog {
    static let serviceName = "Internet Archive"
    /// Large, because over half of a typical page is dropped for its licence.
    static let pageSize = 100

    private let session: URLSession

    init(session: URLSession = .shared) { self.session = session }

    func search(_ query: String, commercialUseOnly: Bool, page: Int) async throws -> OnlineSearchPage {
        let url = Self.searchURL(query: query, page: page)
        // The search backend fails now and then on queries that work seconds later.
        for delay in [1, 3] {
            do {
                return try Self.parseSearch(try await fetch(url), commercialUseOnly: commercialUseOnly)
            } catch OnlineCatalogError.busy {
                try await Task.sleep(for: .seconds(delay))
            }
        }
        return try Self.parseSearch(try await fetch(url), commercialUseOnly: commercialUseOnly)
    }

    func tracks(in release: OnlineRelease) async throws -> [OnlineTrack] {
        let url = Self.base.appendingPathComponent("metadata").appendingPathComponent(release.id)
        return try Self.parseTracks(try await fetch(url), release: release)
    }

    func download(_ track: OnlineTrack) async throws -> URL {
        let (file, response) = try await session.download(for: Self.request(track.downloadURL))
        do {
            try Self.check(response)
            let named = file.deletingLastPathComponent()
                .appendingPathComponent("\(UUID().uuidString).\(track.downloadURL.pathExtension)")
            try FileManager.default.moveItem(at: file, to: named)
            return named
        } catch {
            try? FileManager.default.removeItem(at: file)
            throw error
        }
    }

    // MARK: - Requests

    private static let base = URL(string: "https://archive.org")!

    private func fetch(_ url: URL) async throws -> Data {
        let (data, response) = try await session.data(for: Self.request(url))
        try Self.check(response)
        return data
    }

    /// The Archive asks automated clients to identify themselves.
    private static func request(_ url: URL) -> URLRequest {
        var request = URLRequest(url: url)
        request.setValue("DJApp/1.0", forHTTPHeaderField: "User-Agent")
        return request
    }

    private static func check(_ response: URLResponse) throws {
        guard let status = (response as? HTTPURLResponse)?.statusCode else { return }
        switch status {
        case 200..<300: return
        case 429, 500, 502, 503, 504: throw OnlineCatalogError.busy
        case 403, 404: throw OnlineCatalogError.unavailable
        default: throw OnlineCatalogError.badResponse(status)
        }
    }

    static func searchURL(query: String, page: Int) -> URL {
        // Keep only letters and digits so typed punctuation can't become query syntax;
        // lowercase so a typed "NOT" stays a word.
        let words = query.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
        // Licence terms are filtered in parseSearch, not here: the Archive's search backend
        // fails on queries that combine several wildcards with search words.
        let clauses = ["mediatype:audio", "collection:netlabels", "licenseurl:*creativecommons*"] + words

        var components = URLComponents(url: base.appendingPathComponent("advancedsearch.php"),
                                       resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "q", value: clauses.joined(separator: " AND ")),
            URLQueryItem(name: "fl", value: "identifier,title,creator,licenseurl"),
            URLQueryItem(name: "rows", value: String(pageSize)),
            URLQueryItem(name: "page", value: String(page)),
            URLQueryItem(name: "output", value: "json")
        ]
        // With words, relevance order is best; without, show what people download most.
        if words.isEmpty {
            components.queryItems?.append(URLQueryItem(name: "sort", value: "downloads desc"))
        }
        return components.url!
    }

    // MARK: - Parsing

    static func parseSearch(_ data: Data, commercialUseOnly: Bool) throws -> OnlineSearchPage {
        let envelope = try JSONDecoder().decode(SearchEnvelope.self, from: data)
        // A failing search backend answers with an "error" message instead of results.
        guard let response = envelope.response else { throw OnlineCatalogError.busy }
        let releases = response.docs.compactMap { doc -> OnlineRelease? in
            guard let license = doc.licenseurl?.text.flatMap(ContentLicense.init(licenseURL:)),
                  license.allowsMixing,
                  license.allowsCommercialUse || !commercialUseOnly else { return nil }
            return OnlineRelease(id: doc.identifier,
                                 title: doc.title?.text ?? doc.identifier,
                                 artist: doc.creator?.text,
                                 license: license,
                                 pageURL: base.appendingPathComponent("details")
                                     .appendingPathComponent(doc.identifier))
        }
        return OnlineSearchPage(releases: releases,
                                hasMore: response.start + response.docs.count < response.numFound)
    }

    static func parseTracks(_ data: Data, release: OnlineRelease) throws -> [OnlineTrack] {
        // An unknown item comes back as an empty array instead of an object.
        guard let item = try? JSONDecoder().decode(ItemMetadata.self, from: data) else {
            throw OnlineCatalogError.unavailable
        }
        // The Archive lists each track several times: the upload plus converted copies.
        // Group those, then take the best copy AVAudioFile can read.
        var order: [String] = []
        var groups: [String: [ItemFile]] = [:]
        for file in item.files ?? [] where file.rank != nil && file.isPublic {
            let key = file.original?.text ?? file.name
            if groups[key] == nil { order.append(key) }
            groups[key, default: []].append(file)
        }
        return order.sorted { $0.localizedStandardCompare($1) == .orderedAscending }.compactMap { key in
            guard let copies = groups[key],
                  let best = copies.min(by: { ($0.rank ?? .max) < ($1.rank ?? .max) }) else { return nil }
            func first(_ field: (ItemFile) -> FlexibleString?) -> String? {
                field(best)?.text ?? copies.compactMap { field($0)?.text }.first
            }
            let sourceID = "\(release.id)/\(best.name)"
            return OnlineTrack(
                id: sourceID,
                title: first(\.title) ?? readableName(best.name),
                artist: first(\.artist) ?? first(\.creator) ?? release.artist,
                durationSeconds: first(\.length).flatMap(seconds(fromLength:)),
                byteCount: best.size?.text.flatMap { Int64($0) },
                downloadURL: base.appendingPathComponent("download")
                    .appendingPathComponent(release.id).appendingPathComponent(best.name),
                origin: TrackOrigin(service: serviceName, sourceID: sourceID,
                                    pageURL: release.pageURL, license: release.license))
        }
    }

    /// Lengths appear both as seconds ("372.05") and as a clock ("06:12", "1:02:03").
    static func seconds(fromLength raw: String) -> Double? {
        let parts = raw.split(separator: ":", omittingEmptySubsequences: false).map { Double($0) }
        guard (1...3).contains(parts.count) else { return nil }
        var total = 0.0
        for part in parts {
            guard let part, part.isFinite, part >= 0 else { return nil }
            total = total * 60 + part
        }
        return total > 0 ? total : nil
    }

    private static func readableName(_ path: String) -> String {
        ((path as NSString).lastPathComponent as NSString).deletingPathExtension
            .replacingOccurrences(of: "_", with: " ")
    }
}

// MARK: - Wire format

private struct SearchEnvelope: Decodable {
    struct Response: Decodable {
        let numFound: Int
        let start: Int
        let docs: [Doc]
    }
    struct Doc: Decodable {
        let identifier: String
        let title: FlexibleString?
        let creator: FlexibleString?
        let licenseurl: FlexibleString?
    }
    let response: Response?
}

private struct ItemMetadata: Decodable {
    let files: [ItemFile]?
}

private struct ItemFile: Decodable {
    let name: String
    let format: FlexibleString?
    let original: FlexibleString?
    let title: FlexibleString?
    let artist: FlexibleString?
    let creator: FlexibleString?
    let length: FlexibleString?
    let size: FlexibleString?
    let `private`: FlexibleString?

    var isPublic: Bool { `private`?.text != "true" }

    /// Download preference, lowest first; nil when the decks can't decode the format.
    /// Lossless copies rank below MP3 because they are several times larger.
    var rank: Int? {
        switch (name as NSString).pathExtension.lowercased() {
        case "mp3": format?.text == "64Kbps MP3" ? 4 : 0
        case "m4a": 1
        case "flac": 2
        case "wav", "aif", "aiff": 3
        default: nil
        }
    }
}

/// Archive fields are free-form: the same key may hold a string, a number or a list.
private struct FlexibleString: Decodable {
    let text: String?

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw: String?
        if let string = try? container.decode(String.self) {
            raw = string
        } else if let list = try? container.decode([String].self) {
            raw = list.joined(separator: ", ")
        } else if let number = try? container.decode(Double.self) {
            raw = number == number.rounded() && abs(number) < 1e15 ? String(Int64(number)) : String(number)
        } else {
            raw = nil
        }
        let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines)
        text = trimmed?.isEmpty == false ? trimmed : nil
    }
}
