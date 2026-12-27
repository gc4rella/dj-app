import Foundation

/// A Creative Commons or public-domain licence, reduced to the two questions a DJ
/// has to answer: may I mix this, and may I play it at a paid gig?
struct ContentLicense: Codable, Equatable, Hashable, Sendable {
    let label: String
    let url: URL
    let allowsMixing: Bool
    let allowsCommercialUse: Bool

    /// Parses a creativecommons.org licence URL. Returns nil for anything that isn't
    /// recognised: unknown terms must never be presented as free to use.
    init?(licenseURL raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var components = URLComponents(string: trimmed),
              let host = components.host?.lowercased(),
              host == "creativecommons.org" || host == "www.creativecommons.org" else { return nil }
        components.scheme = "https"
        guard let url = components.url else { return nil }

        let parts = components.path.lowercased().split(separator: "/").map(String.init)
        guard parts.count >= 2 else { return nil }

        switch (parts[0], parts[1]) {
        case ("publicdomain", "zero"):
            self.init(label: "CC0", url: url, allowsMixing: true, allowsCommercialUse: true)
        case ("publicdomain", "mark"), ("licenses", "publicdomain"):
            self.init(label: "Public domain", url: url, allowsMixing: true, allowsCommercialUse: true)
        case ("licenses", let code):
            let terms = Set(code.split(separator: "-").map(String.init))
            guard !terms.isEmpty, terms.isSubset(of: ["by", "nc", "nd", "sa"]) else { return nil }
            let version = parts.count > 2 ? " \(parts[2])" : ""
            self.init(label: "CC \(code.uppercased())\(version)", url: url,
                      allowsMixing: !terms.contains("nd"),
                      allowsCommercialUse: !terms.contains("nc"))
        default:
            return nil
        }
    }

    private init(label: String, url: URL, allowsMixing: Bool, allowsCommercialUse: Bool) {
        self.label = label
        self.url = url
        self.allowsMixing = allowsMixing
        self.allowsCommercialUse = allowsCommercialUse
    }
}
