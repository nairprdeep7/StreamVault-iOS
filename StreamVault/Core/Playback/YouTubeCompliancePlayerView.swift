import SwiftUI
import WebKit

/// Compliant foreground-only YouTube embed surface used exclusively when playing
/// YouTube Data API v3 video IDs in Video Mode.
/// Respects YouTube Terms of Service, advertisements, and DRM; never extracts streams,
/// never blocks ads, and never runs in Music Mode or in the background.
public struct YouTubeCompliancePlayerView: UIViewRepresentable {
    public let videoID: String
    public let startSeconds: Int
    public let isPlaying: Bool

    public init(videoID: String, startSeconds: Int = 0, isPlaying: Bool = true) {
        self.videoID = videoID
        self.startSeconds = startSeconds
        self.isPlaying = isPlaying
    }

    public func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.allowsPictureInPictureMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.scrollView.isScrollEnabled = false
        webView.isOpaque = false
        webView.backgroundColor = .black
        loadEmbed(in: webView)
        return webView
    }

    public func updateUIView(_ uiView: WKWebView, context: Context) {
        if context.coordinator.loadedVideoID != videoID {
            context.coordinator.loadedVideoID = videoID
            loadEmbed(in: uiView)
        }
    }

    public static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
        uiView.stopLoading()
        uiView.loadHTMLString("", baseURL: nil)
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(loadedVideoID: videoID)
    }

    private func loadEmbed(in webView: WKWebView) {
        let safeID = videoID.filter { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" }
        let autoplayFlag = isPlaying ? 1 : 0
        let urlString = "https://www.youtube.com/embed/\(safeID)?playsinline=1&rel=0&modestbranding=1&start=\(max(0, startSeconds))&autoplay=\(autoplayFlag)"
        if let url = URL(string: urlString) {
            webView.load(URLRequest(url: url))
        }
    }

    public final class Coordinator {
        public var loadedVideoID: String
        public init(loadedVideoID: String) {
            self.loadedVideoID = loadedVideoID
        }
    }
}
