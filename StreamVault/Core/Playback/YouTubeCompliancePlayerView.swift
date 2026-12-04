import SwiftUI
import WebKit

/// Compliant foreground-only YouTube embed surface used exclusively when playing
/// YouTube Data API v3 video IDs in Video Mode.
/// Supplies an official HTTPS bundle-identifier `Referer` and `origin` per YouTube's
/// IFrame Player API mobile WebView requirements (resolving Error 153).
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
        webView.scrollView.bounces = false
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
        let bundleID = (Bundle.main.bundleIdentifier ?? "org.streamvault.ios").lowercased()
        let originString = "https://\(bundleID)"
        let encodedOrigin = originString.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? originString
        let embedSrc = "https://www.youtube.com/embed/\(safeID)?playsinline=1&enablejsapi=1&rel=0&modestbranding=1&start=\(max(0, startSeconds))&autoplay=\(autoplayFlag)&origin=\(encodedOrigin)&widget_referrer=\(encodedOrigin)"

        let html = """
        <!DOCTYPE html>
        <html lang="en">
        <head>
          <meta charset="utf-8">
          <meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no">
          <meta name="referrer" content="strict-origin-when-cross-origin">
          <style>
            html, body {
              margin: 0;
              padding: 0;
              width: 100%;
              height: 100%;
              background-color: #000000;
              overflow: hidden;
            }
            iframe {
              position: fixed;
              inset: 0;
              width: 100%;
              height: 100%;
              border: 0;
            }
          </style>
        </head>
        <body>
          <iframe
            src="\(embedSrc)"
            title="YouTube video player"
            frameborder="0"
            referrerpolicy="strict-origin-when-cross-origin"
            allow="accelerometer; autoplay; clipboard-write; encrypted-media; gyroscope; picture-in-picture; web-share"
            allowfullscreen>
          </iframe>
        </body>
        </html>
        """

        let baseURL = URL(string: originString) ?? URL(string: "https://org.streamvault.ios")!
        webView.loadHTMLString(html, baseURL: baseURL)
    }

    public final class Coordinator {
        public var loadedVideoID: String
        public init(loadedVideoID: String) {
            self.loadedVideoID = loadedVideoID
        }
    }
}
