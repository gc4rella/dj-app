import SwiftUI
import WebKit

struct YouTubePlayerView: View {
    let media: YouTubeMedia
    var isPlaying: Bool
    var volume: Double

    var body: some View {
        YouTubeWebView(media: media, isPlaying: isPlaying, volume: volume)
            .background(.black)
            .accessibilityLabel("YouTube player")
    }
}

@MainActor
private enum YouTubePlayerSupport {
    static var origin: URL {
        let fallback = "com.dj-app.djapp"
        let appID = (Bundle.main.bundleIdentifier ?? fallback).lowercased()
        return URL(string: "https://\(appID)") ?? URL(string: "https://\(fallback)")!
    }

    static func configuration() -> WKWebViewConfiguration {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        // Playback is gated behind this app's own deck-style play button, so the
        // page doesn't need its own user gesture to start audio.
        configuration.mediaTypesRequiringUserActionForPlayback = []
        #if os(iOS)
        configuration.allowsInlineMediaPlayback = true
        #endif
        return configuration
    }

    static func load(_ media: YouTubeMedia, into webView: WKWebView) {
        var request = URLRequest(url: media.embedURL(origin: origin))
        request.setValue(origin.absoluteString, forHTTPHeaderField: "Referer")
        webView.load(request)
    }

    static func play(_ webView: WKWebView) {
        webView.evaluateJavaScript("document.getElementById('movie_player')?.playVideo();")
    }

    static func pause(_ webView: WKWebView) {
        webView.evaluateJavaScript("document.getElementById('movie_player')?.pauseVideo();")
    }

    static func setVolume(_ webView: WKWebView, volume: Double) {
        let percent = min(max(Int((volume * 100).rounded()), 0), 100)
        webView.evaluateJavaScript("document.getElementById('movie_player')?.setVolume(\(percent));")
    }

    static func apply(isPlaying: Bool, volume: Double, to webView: WKWebView) {
        setVolume(webView, volume: volume)
        if isPlaying { play(webView) } else { pause(webView) }
    }

    static func tearDown(_ webView: WKWebView) {
        pause(webView)
        webView.stopLoading()
        webView.load(URLRequest(url: URL(string: "about:blank")!))
    }
}

#if os(iOS)
private struct YouTubeWebView: UIViewRepresentable {
    let media: YouTubeMedia
    let isPlaying: Bool
    let volume: Double

    final class Coordinator {
        var loadedMediaID: String?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let webView = WKWebView(frame: .zero, configuration: YouTubePlayerSupport.configuration())
        webView.isOpaque = false
        webView.backgroundColor = .black
        webView.scrollView.isScrollEnabled = false
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        if context.coordinator.loadedMediaID != media.id {
            context.coordinator.loadedMediaID = media.id
            YouTubePlayerSupport.load(media, into: webView)
        }
        YouTubePlayerSupport.apply(isPlaying: isPlaying, volume: volume, to: webView)
    }

    static func dismantleUIView(_ webView: WKWebView, coordinator: Coordinator) {
        YouTubePlayerSupport.tearDown(webView)
    }
}
#elseif os(macOS)
private struct YouTubeWebView: NSViewRepresentable {
    let media: YouTubeMedia
    let isPlaying: Bool
    let volume: Double

    final class Coordinator {
        var loadedMediaID: String?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> WKWebView {
        WKWebView(frame: .zero, configuration: YouTubePlayerSupport.configuration())
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        if context.coordinator.loadedMediaID != media.id {
            context.coordinator.loadedMediaID = media.id
            YouTubePlayerSupport.load(media, into: webView)
        }
        YouTubePlayerSupport.apply(isPlaying: isPlaying, volume: volume, to: webView)
    }

    static func dismantleNSView(_ webView: WKWebView, coordinator: Coordinator) {
        YouTubePlayerSupport.tearDown(webView)
    }
}
#endif
