import XCTest
@testable import DJApp

final class YouTubeMediaTests: XCTestCase {
    func testParsesVideoIDsAndSupportedURLShapes() {
        let expected = YouTubeMedia(kind: .video(id: "M7lc1UVf-VE", playlistID: nil))

        XCTAssertEqual(YouTubeMedia.parse("M7lc1UVf-VE"), expected)
        XCTAssertEqual(YouTubeMedia.parse("https://youtu.be/M7lc1UVf-VE?t=12"), expected)
        XCTAssertEqual(YouTubeMedia.parse("https://www.youtube.com/watch?v=M7lc1UVf-VE"), expected)
        XCTAssertEqual(YouTubeMedia.parse("https://m.youtube.com/shorts/M7lc1UVf-VE"), expected)
        XCTAssertEqual(YouTubeMedia.parse("https://www.youtube-nocookie.com/embed/M7lc1UVf-VE"), expected)
    }

    func testPreservesPlaylistContextOnVideoURL() {
        let parsed = YouTubeMedia.parse(
            "https://music.youtube.com/watch?v=M7lc1UVf-VE&list=PL1234567890ABCDE"
        )

        XCTAssertEqual(parsed,
                       YouTubeMedia(kind: .video(id: "M7lc1UVf-VE",
                                                 playlistID: "PL1234567890ABCDE")))
    }

    func testParsesPlaylistURLsAndRecognizableRawIDs() {
        let expected = YouTubeMedia(kind: .playlist(id: "PL1234567890ABCDE"))

        XCTAssertEqual(YouTubeMedia.parse("PL1234567890ABCDE"), expected)
        XCTAssertEqual(
            YouTubeMedia.parse("https://www.youtube.com/playlist?list=PL1234567890ABCDE"),
            expected
        )
        XCTAssertEqual(
            YouTubeMedia.parse("https://www.youtube.com/embed/videoseries?list=PL1234567890ABCDE"),
            expected
        )
    }

    func testRejectsMalformedAndNonYouTubeValues() {
        XCTAssertNil(YouTubeMedia.parse(""))
        XCTAssertNil(YouTubeMedia.parse("music to mix"))
        XCTAssertNil(YouTubeMedia.parse("https://example.com/watch?v=M7lc1UVf-VE"))
        XCTAssertNil(YouTubeMedia.parse("https://evilyoutube.com/watch?v=M7lc1UVf-VE"))
        XCTAssertNil(YouTubeMedia.parse("https://youtube.com/watch?v=too-short"))
    }

    func testBuildsEncodedSearchURL() {
        let url = YouTubeMedia.searchURL(for: "Daft Punk live")
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)

        XCTAssertEqual(components?.host, "www.youtube.com")
        XCTAssertEqual(components?.path, "/results")
        XCTAssertEqual(components?.queryItems?.first?.value, "Daft Punk live")
    }

    func testEmbedURLUsesManualInlinePlaybackAndAppOrigin() {
        let media = YouTubeMedia(kind: .video(id: "M7lc1UVf-VE", playlistID: nil))
        let url = media.embedURL(origin: URL(string: "https://com.dj-app.djapp")!)
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let query = Dictionary(
            components?.queryItems?.map { ($0.name, $0.value ?? "") } ?? [],
            uniquingKeysWith: { first, _ in first }
        )

        XCTAssertEqual(components?.host, "www.youtube.com")
        XCTAssertEqual(components?.path, "/embed/M7lc1UVf-VE")
        XCTAssertEqual(query["autoplay"], "0")
        XCTAssertEqual(query["playsinline"], "1")
        XCTAssertEqual(query["enablejsapi"], "1")
        XCTAssertEqual(query["origin"], "https://com.dj-app.djapp")
    }
}
