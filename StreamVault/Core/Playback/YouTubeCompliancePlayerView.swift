import AVFoundation
import SwiftUI
import UIKit
import WebKit

/// Persistent WKWebView host for official YouTube embed playback with native iOS Picture-in-Picture.
/// - Enables `allowsInlineMediaPlayback = true` AND `allowsPictureInPictureMediaPlayback = true`.
/// - Injects an all-frames `WKUserScript` that bridges native HTML5 `<video>` `webkitSetPresentationMode('picture-in-picture')`
///   and reports PiP/play/pause/ended events back to SwiftUI.
/// - Stays alive when the user navigates away from the player screen or switches apps so the
///   system-level iOS floating PiP window continues uninterrupted with play/pause/resume controls.
@MainActor
public final class PersistentYouTubeWebViewHost: NSObject, WKScriptMessageHandler {
    public private(set) var webView: WKWebView?
    public private(set) var loadedVideoID: String?

    public var onPiPStateChanged: ((Bool) -> Void)?
    public var onPlaybackStateChanged: ((Bool) -> Void)?
    public var onVideoEnded: (() -> Void)?

    public override init() {
        super.init()
    }

    public func ensureWebView() -> WKWebView {
        if let existing = webView {
            return existing
        }

        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.allowsPictureInPictureMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []

        let ucc = WKUserContentController()
        ucc.add(self, name: "reyPiPBridge")

        // All-frames script so we can trigger native WebKit Picture-in-Picture on the live YouTube <video>
        let bridgeJS = """
        (function() {
          if (window.__reyPiPInstalled) return;
          window.__reyPiPInstalled = true;

          function postState(type, value) {
            try {
              if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.reyPiPBridge) {
                window.webkit.messageHandlers.reyPiPBridge.postMessage({ type: type, value: value });
              }
            } catch (e) {}
          }

          function bindVideo(v) {
            if (!v || v.__reyBound) return;
            v.__reyBound = true;
            v.setAttribute('playsinline', '');
            v.setAttribute('webkit-playsinline', '');
            v.addEventListener('webkitpresentationmodechanged', function() {
              postState('pip', v.webkitPresentationMode === 'picture-in-picture');
            });
            v.addEventListener('play', function() { postState('playing', true); });
            v.addEventListener('pause', function() { postState('playing', false); });
            v.addEventListener('ended', function() { postState('ended', true); });
          }

          function findVideo() {
            var v = document.querySelector('video');
            if (v) bindVideo(v);
            return v;
          }

          var observer = new MutationObserver(function() { findVideo(); });
          if (document.documentElement) {
            observer.observe(document.documentElement, { childList: true, subtree: true });
          }
          findVideo();

          window.addEventListener('message', function(ev) {
            var data = ev.data;
            if (!data || data.source !== 'rey-pip-cmd') return;
            var v = findVideo();
            if (!v) return;
            try {
              if (data.cmd === 'enterPiP') {
                if (typeof v.webkitSetPresentationMode === 'function' && v.webkitPresentationMode !== 'picture-in-picture') {
                  if (v.paused) { v.play().catch(function(){}); }
                  v.webkitSetPresentationMode('picture-in-picture');
                }
              } else if (data.cmd === 'exitPiP') {
                if (typeof v.webkitSetPresentationMode === 'function' && v.webkitPresentationMode === 'picture-in-picture') {
                  v.webkitSetPresentationMode('inline');
                }
              } else if (data.cmd === 'togglePiP') {
                if (typeof v.webkitSetPresentationMode === 'function') {
                  if (v.webkitPresentationMode === 'picture-in-picture') {
                    v.webkitSetPresentationMode('inline');
                  } else {
                    if (v.paused) { v.play().catch(function(){}); }
                    v.webkitSetPresentationMode('picture-in-picture');
                  }
                }
              } else if (data.cmd === 'play') {
                v.play().catch(function(){});
              } else if (data.cmd === 'pause') {
                v.pause();
              }
            } catch (err) {}
          });
        })();
        """

        let script = WKUserScript(source: bridgeJS, injectionTime: .atDocumentEnd, forMainFrameOnly: false)
        ucc.addUserScript(script)
        config.userContentController = ucc

        let wv = WKWebView(frame: CGRect(x: 0, y: 0, width: 320, height: 180), configuration: config)
        wv.scrollView.isScrollEnabled = false
        wv.scrollView.bounces = false
        wv.isOpaque = false
        wv.backgroundColor = .black
        self.webView = wv
        return wv
    }

    public func load(videoID: String, startSeconds: Int = 0, autoPlay: Bool = true) {
        let safeID = videoID.filter { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" }
        guard !safeID.isEmpty else { return }

        let wv = ensureWebView()
        if loadedVideoID == safeID {
            if autoPlay { play() }
            return
        }
        loadedVideoID = safeID

        let autoplayFlag = autoPlay ? 1 : 0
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
            id="yt-embed"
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
        wv.loadHTMLString(html, baseURL: baseURL)
    }

    public func enterPictureInPicture() {
        dispatchCommand("enterPiP")
    }

    public func exitPictureInPicture() {
        dispatchCommand("exitPiP")
    }

    public func togglePictureInPicture() {
        dispatchCommand("togglePiP")
    }

    public func play() {
        dispatchCommand("play")
        postYouTubeIFrameCommand("playVideo")
    }

    public func pause() {
        dispatchCommand("pause")
        postYouTubeIFrameCommand("pauseVideo")
    }

    public func teardown() {
        loadedVideoID = nil
        if let wv = webView {
            wv.stopLoading()
            wv.loadHTMLString("", baseURL: nil)
            wv.removeFromSuperview()
        }
        webView = nil
    }

    private func dispatchCommand(_ cmd: String) {
        guard let wv = webView else { return }
        let js = """
        (function() {
          var f = document.getElementById('yt-embed');
          if (f && f.contentWindow) {
            f.contentWindow.postMessage({ source: 'rey-pip-cmd', cmd: '\(cmd)' }, '*');
          }
          window.postMessage({ source: 'rey-pip-cmd', cmd: '\(cmd)' }, '*');
        })();
        """
        wv.evaluateJavaScript(js, completionHandler: nil)
    }

    private func postYouTubeIFrameCommand(_ funcName: String) {
        guard let wv = webView else { return }
        let js = """
        (function() {
          var f = document.getElementById('yt-embed');
          if (f && f.contentWindow) {
            f.contentWindow.postMessage(JSON.stringify({event:'command',func:'\(funcName)',args:[]}), '*');
          }
        })();
        """
        wv.evaluateJavaScript(js, completionHandler: nil)
    }

    nonisolated public func userContentController(
        _ userContentController: WKUserContentController,
        didReceive message: WKScriptMessage
    ) {
        guard let body = message.body as? [String: Any],
              let type = body["type"] as? String else { return }
        let boolVal = body["value"] as? Bool ?? false
        Task { @MainActor [weak self] in
            switch type {
            case "pip":
                self?.onPiPStateChanged?(boolVal)
            case "playing":
                self?.onPlaybackStateChanged?(boolVal)
            case "ended":
                self?.onVideoEnded?()
            default:
                break
            }
        }
    }
}

/// SwiftUI view that re-parents the persistent YouTube WKWebView cleanly so PiP survives navigation.
public struct YouTubeCompliancePlayerView: UIViewRepresentable {
    public let host: PersistentYouTubeWebViewHost
    public let videoID: String
    public let startSeconds: Int
    public let isPlaying: Bool

    public init(
        host: PersistentYouTubeWebViewHost,
        videoID: String,
        startSeconds: Int = 0,
        isPlaying: Bool = true
    ) {
        self.host = host
        self.videoID = videoID
        self.startSeconds = startSeconds
        self.isPlaying = isPlaying
    }

    public func makeUIView(context: Context) -> UIView {
        let container = UIView()
        container.backgroundColor = .black
        attachWebView(to: container)
        return container
    }

    public func updateUIView(_ uiView: UIView, context: Context) {
        attachWebView(to: uiView)
        if host.loadedVideoID != videoID {
            host.load(videoID: videoID, startSeconds: startSeconds, autoPlay: isPlaying)
        }
    }

    private func attachWebView(to container: UIView) {
        let wv = host.ensureWebView()
        if wv.superview !== container {
            wv.removeFromSuperview()
            wv.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(wv)
            NSLayoutConstraint.activate([
                wv.leadingAnchor.constraint(equalTo: container.leadingAnchor),
                wv.trailingAnchor.constraint(equalTo: container.trailingAnchor),
                wv.topAnchor.constraint(equalTo: container.topAnchor),
                wv.bottomAnchor.constraint(equalTo: container.bottomAnchor)
            ])
        }
    }
}

/// Minimal invisible host placed in RootContainerView when VideoPlayerSheetView is dismissed
/// so an active native AVPlayerLayer or YouTube WKWebView stays in the window hierarchy for iOS PiP!
public struct PersistentVideoPiPAnchorView: UIViewRepresentable {
    public let engine: VideoPlayerEngine

    public init(engine: VideoPlayerEngine) {
        self.engine = engine
    }

    public func makeUIView(context: Context) -> AnchorView {
        let view = AnchorView()
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = false
        syncAttachment(in: view)
        return view
    }

    public func updateUIView(_ uiView: AnchorView, context: Context) {
        syncAttachment(in: uiView)
    }

    private func syncAttachment(in container: AnchorView) {
        guard let video = engine.currentVideo else { return }
        if video.sourceKind == .youTubeOfficialEmbed {
            if let wv = engine.youTubeHost.webView, wv.superview == nil {
                wv.translatesAutoresizingMaskIntoConstraints = false
                container.addSubview(wv)
                NSLayoutConstraint.activate([
                    wv.leadingAnchor.constraint(equalTo: container.leadingAnchor),
                    wv.trailingAnchor.constraint(equalTo: container.trailingAnchor),
                    wv.topAnchor.constraint(equalTo: container.topAnchor),
                    wv.bottomAnchor.constraint(equalTo: container.bottomAnchor)
                ])
            }
        } else {
            engine.attachPlayerLayer(container.playerLayer)
        }
    }

    public final class AnchorView: UIView {
        public override class var layerClass: AnyClass { AVPlayerLayer.self }
        public var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }
}
