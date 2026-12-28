import XCTest
@testable import DJApp

final class ContentLicenseTests: XCTestCase {
    private func license(_ path: String) -> ContentLicense? {
        ContentLicense(licenseURL: "http://creativecommons.org/\(path)")
    }

    func testReadsWhatEachLicenceAllows() {
        XCTAssertEqual(license("licenses/by/3.0/")?.label, "CC BY 3.0")
        XCTAssertEqual(license("licenses/by-sa/3.0/de/")?.allowsCommercialUse, true)
        XCTAssertEqual(license("licenses/by-nc/4.0/")?.allowsCommercialUse, false)
        XCTAssertEqual(license("licenses/by-nc/4.0/")?.allowsMixing, true)
        XCTAssertEqual(license("licenses/by-nc-nd/3.0/")?.allowsMixing, false)
        XCTAssertEqual(license("licenses/by-nd-nc/1.0/")?.allowsMixing, false)
        XCTAssertEqual(license("publicdomain/zero/1.0/")?.label, "CC0")
        XCTAssertEqual(license("publicdomain/mark/1.0/")?.allowsCommercialUse, true)
    }

    func testRejectsUnknownTerms() {
        XCTAssertNil(license("licenses/sampling+/1.0/"))
        XCTAssertNil(license(""))
        XCTAssertNil(ContentLicense(licenseURL: "https://example.com/licenses/by/3.0/"))
        XCTAssertNil(ContentLicense(licenseURL: "all rights reserved"))
    }
}

/// Fixtures are trimmed from real archive.org responses.
final class InternetArchiveCatalogTests: XCTestCase {
    private let release = OnlineRelease(
        id: "inoQuo070", title: "we are alive", artist: "inoQuo",
        license: ContentLicense(licenseURL: "http://creativecommons.org/licenses/by-sa/3.0/")!,
        pageURL: URL(string: "https://archive.org/details/inoQuo070")!)

    private func searchQuery(_ query: String) -> [String: String] {
        let url = InternetArchiveCatalog.searchURL(query: query, page: 2)
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        return Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })
    }

    func testSearchURLNeutralisesQuerySyntax() {
        let query = searchQuery("deep-house) OR mediatype:movies NOT")
        let q = query["q"] ?? ""
        XCTAssertTrue(q.hasSuffix("AND deep AND house AND or AND mediatype AND movies AND not"), q)
        XCTAssertEqual(query["page"], "2")
        XCTAssertNil(query["sort"])
    }

    func testEmptySearchBrowsesMostDownloaded() {
        let query = searchQuery("  ")
        XCTAssertEqual(query["sort"], "downloads desc")
    }

    func testBackendErrorBodyIsReportedAsBusy() {
        let body = Data(#"{"error":"[BACKEND_ERROR] Invalid or no response from Elasticsearch"}"#.utf8)
        XCTAssertThrowsError(try InternetArchiveCatalog.parseSearch(body, commercialUseOnly: false)) {
            XCTAssertEqual($0 as? OnlineCatalogError, .busy)
        }
    }

    private let searchJSON = Data("""
    {"response":{"numFound":3002,"start":0,"docs":[
      {"identifier":"inoQuo070","title":"[inoQuo070] v.a. - we are alive","creator":"inoQuo",
       "licenseurl":"http://creativecommons.org/licenses/by-sa/3.0/","downloads":5102},
      {"identifier":"TachyonEp003","title":["EFFENDORF: DASEIN (EP)"],"creator":["a","b"],
       "licenseurl":"http://creativecommons.org/licenses/by-nc/3.0/"},
      {"identifier":"os029","title":"Skope - Buildings [os029]",
       "licenseurl":"http://creativecommons.org/licenses/by-nd-nc/1.0/"},
      {"identifier":"unlicensed","title":"x"}
    ]}}
    """.utf8)

    func testParseSearchKeepsOnlyMixableReleases() throws {
        let page = try InternetArchiveCatalog.parseSearch(searchJSON, commercialUseOnly: false)
        XCTAssertEqual(page.releases.map(\.id), ["inoQuo070", "TachyonEp003"])
        XCTAssertEqual(page.releases[1].title, "EFFENDORF: DASEIN (EP)")
        XCTAssertEqual(page.releases[1].artist, "a, b")
        XCTAssertTrue(page.hasMore)
    }

    func testParseSearchCanRequireCommercialUse() throws {
        let page = try InternetArchiveCatalog.parseSearch(searchJSON, commercialUseOnly: true)
        XCTAssertEqual(page.releases.map(\.id), ["inoQuo070"])
    }

    func testParseTracksPicksOnePlayableCopyPerTrack() throws {
        let json = Data("""
        {"files":[
          {"name":"02 Mix #1?.mp3","source":"original","format":"VBR MP3","length":"3720.5","size":"90000000",
           "title":"Label Mix","artist":"ORG"},
          {"name":"01_Dadive_-_Indelible.afpk","source":"derivative","original":"01_Dadive_-_Indelible.flac","format":"Columbia Peaks"},
          {"name":"01_Dadive_-_Indelible.flac","source":"original","format":"Flac","length":"372.05","size":"43060850"},
          {"name":"01_Dadive_-_Indelible.mp3","source":"derivative","original":"01_Dadive_-_Indelible.flac","format":"VBR MP3","length":"06:12","size":"9515008"},
          {"name":"01_Dadive_-_Indelible.ogg","source":"derivative","original":"01_Dadive_-_Indelible.flac","format":"Ogg Vorbis","length":"372.05"},
          {"name":"03_secret.mp3","source":"original","format":"VBR MP3","private":"true"},
          {"name":"cover.jpg","source":"original","format":"JPEG"}
        ]}
        """.utf8)
        let tracks = try InternetArchiveCatalog.parseTracks(json, release: release)

        XCTAssertEqual(tracks.count, 2)
        XCTAssertEqual(tracks[0].id, "inoQuo070/01_Dadive_-_Indelible.mp3")
        XCTAssertEqual(tracks[0].title, "01 Dadive - Indelible")
        XCTAssertEqual(tracks[0].artist, "inoQuo")
        XCTAssertEqual(tracks[0].durationSeconds, 372)
        XCTAssertEqual(tracks[0].byteCount, 9_515_008)
        XCTAssertTrue(tracks[0].fitsOnDeck)

        XCTAssertEqual(tracks[1].title, "Label Mix")
        XCTAssertEqual(tracks[1].artist, "ORG")
        XCTAssertFalse(tracks[1].fitsOnDeck)
        XCTAssertEqual(tracks[1].downloadURL.absoluteString,
                       "https://archive.org/download/inoQuo070/02%20Mix%20%231%3F.mp3")
    }

    func testUnknownItemIsUnavailable() {
        XCTAssertThrowsError(try InternetArchiveCatalog.parseTracks(Data("[]".utf8), release: release)) {
            XCTAssertEqual($0 as? OnlineCatalogError, .unavailable)
        }
    }

    func testParsesLengths() {
        XCTAssertEqual(InternetArchiveCatalog.seconds(fromLength: "372.05"), 372.05)
        XCTAssertEqual(InternetArchiveCatalog.seconds(fromLength: "06:12"), 372)
        XCTAssertEqual(InternetArchiveCatalog.seconds(fromLength: "1:02:03"), 3723)
        XCTAssertNil(InternetArchiveCatalog.seconds(fromLength: "0"))
        XCTAssertNil(InternetArchiveCatalog.seconds(fromLength: "abc"))
    }
}
