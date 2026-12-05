import AVFoundation
import SwiftUI
import UIKit
import WebKit

/// Persistent WKWebView host for official YouTube embed playback supporting:
/// 1. Reliable NORMAL IN-APP INLINE PLAYBACK: defers `loadHTMLString` until the WKWebView is
///    genuinely attached to a live `UIWindow` with real non-zero layout bounds so iOS WebKit
///    never blocks autoplay or drops the inline video compositing surface.
/// 2. Independent Picture-in-Picture ON/OFF gating (`isPiPEnabled`) without interfering with
///    normal inline playback or background audio.
/// 3. Independent background & minimized playback persistence by seamlessly re-parenting the
///    exact same live WKWebView between `VideoPlayerSheetView` and `PersistentVideoPiPAnchorView`
///    without reloading or restarting the video.
@MainActor
public final class PersistentYouTubeWebViewHost: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
    public struct PendingLoad: Equatable {
        public let videoID: String
        public let startSeconds: Int
        public let autoPlay: Bool
        public let pipEnabled: Bool
    }

    public private(set) var webView: WKWebView?
    public private(set) var loadedVideoID: String?
    public private(set) var pendingLoad: PendingLoad?
    public private(set) var isPiPEnabled: Bool = true

    public var onPiPStateChanged: ((Bool) -> Void)?
    public var onPlaybackStateChanged: ((Bool) -> Void)?
    public var onTimeUpdated: ((TimeInterval, TimeInterval) -> Void)?
    public var onVideoEnded: (() -> Void)?

    public override init() {
        super.init()
    }

    public func setPiPEnabled(_ enabled: Bool) {
        isPiPEnabled = enabled
        if let pending = pendingLoad {
            pendingLoad = PendingLoad(
                videoID: pending.videoID,
                startSeconds: pending.startSeconds,
                autoPlay: pending.autoPlay,
                pipEnabled: enabled
            )
        }
        if !enabled {
            exitPictureInPicture()
        }
        dispatchPiPAllowedFlag(enabled)
    }

    /// Queues a video load without loading HTML while detached (`window == nil`).
    /// If the WKWebView is already attached to a visible UIWindow with valid bounds, commits immediately!
    public func prepareLoad(videoID: String, startSeconds: Int = 0, autoPlay: Bool = true, pipEnabled: Bool) {
        let safeID = videoID.filter { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" }
        guard !safeID.isEmpty else { return }

        self.isPiPEnabled = pipEnabled
        self.pendingLoad = PendingLoad(
            videoID: safeID,
            startSeconds: max(0, startSeconds),
            autoPlay: autoPlay,
            pipEnabled: pipEnabled
        )

        if let wv = webView, wv.window != nil, wv.bounds.width > 10, wv.bounds.height > 10 {
            commitPendingLoadIfAttached()
        }
    }

    /// Commits the pending HTML load ONLY once the WKWebView is mounted in a live UIWindow with real bounds.
    /// This fixes iOS WebKit's detached-load autoplay & blank-surface bug completely.
    public func commitPendingLoadIfAttached() {
        guard let request = pendingLoad else { return }

        // If PiP configuration changed for a new video, rebuild WKWebView cleanly inside its current superview
        if let existing = webView,
           existing.configuration.allowsPictureInPictureMediaPlayback != request.pipEnabled,
           loadedVideoID != request.videoID {
            let superview = existing.superview
            teardownKeepingPending()
            let fresh = ensureWebView()
            if let superview {
                attach(webView: fresh, to: superview)
            }
        }

        let wv = ensureWebView()
        guard wv.window != nil, wv.bounds.width > 10, wv.bounds.height > 10 else {
            return
        }

        if loadedVideoID == request.videoID {
            pendingLoad = nil
            dispatchPiPAllowedFlag(request.pipEnabled)
            if request.autoPlay {
                play()
            }
            return
        }

        loadedVideoID = request.videoID
        pendingLoad = nil
        loadEmbedHTML(in: wv, request: request)
    }

    public func ensureWebView() -> WKWebView {
        if let existing = webView {
            return existing
        }

        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.allowsAirPlayForMediaPlayback = true
        config.allowsPictureInPictureMediaPlayback = isPiPEnabled
        config.mediaTypesRequiringUserActionForPlayback = []

        let ucc = WKUserContentController()
        ucc.add(self, name: "reyPiPBridge")

        let initialAllowed = isPiPEnabled ? "true" : "false"

        // All-frames script ensuring smooth inline autoplay, real state sync, and strict PiP ON/OFF gating
        let bridgeJS = """
        (function() {
          if (window.__reyPiPInstalled) return;
          window.__reyPiPInstalled = true;
          window.__reyPiPAllowed = \(initialAllowed);
          window.__reyWantAutoPlay = true;
          var lastTimePost = 0;

          function postState(type, value, extra) {
            try {
              if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.reyPiPBridge) {
                var payload = { type: type, value: value };
                if (extra) {
                  for (var k in extra) { payload[k] = extra[k]; }
                }
                window.webkit.messageHandlers.reyPiPBridge.postMessage(payload);
              }
            } catch (e) {}
          }

          function applyPiPFlag(v) {
            if (!v) return;
            try {
              v.disablePictureInPicture = !window.__reyPiPAllowed;
              if (!window.__reyPiPAllowed && typeof v.webkitSetPresentationMode === 'function' && v.webkitPresentationMode === 'picture-in-picture') {
                v.webkitSetPresentationMode('inline');
              }
            } catch (e) {}
          }

          function tryInlineAutoPlay(v) {
            if (!v || !window.__reyWantAutoPlay) return;
            if (!v.paused) {
              window.__reyWantAutoPlay = false;
              return;
            }
            try {
              v.playsInline = true;
              v.setAttribute('playsinline', '');
              v.setAttribute('webkit-playsinline', '');
              var p = v.play();
              if (p && typeof p.then === 'function') {
                p.then(function() {
                  window.__reyWantAutoPlay = false;
                  postState('playing', true);
                }).catch(function() {});
              }
            } catch (e) {}
          }

          function bindVideo(v) {
            if (!v || v.__reyBound) return;
            v.__reyBound = true;
            v.playsInline = true;
            v.setAttribute('playsinline', '');
            v.setAttribute('webkit-playsinline', '');
            applyPiPFlag(v);

            v.addEventListener('loadedmetadata', function() { tryInlineAutoPlay(v); });
            v.addEventListener('canplay', function() { tryInlineAutoPlay(v); });
            v.addEventListener('webkitpresentationmodechanged', function() {
              var inPiP = v.webkitPresentationMode === 'picture-in-picture';
              if (inPiP && !window.__reyPiPAllowed) {
                try { v.webkitSetPresentationMode('inline'); } catch (e) {}
                postState('pip', false);
                return;
              }
              postState('pip', inPiP);
            });
            v.addEventListener('play', function() {
              window.__reyWantAutoPlay = false;
              postState('playing', true);
            });
            v.addEventListener('pause', function() { postState('playing', false); });
            v.addEventListener('ended', function() { postState('ended', true); });
            v.addEventListener('timeupdate', function() {
              var now = Date.now();
              if (now - lastTimePost >= 900) {
                lastTimePost = now;
                var ct = isFinite(v.currentTime) ? v.currentTime : 0;
                var dur = isFinite(v.duration) ? v.duration : 0;
                postState('time', ct, { duration: dur });
              }
            });
            tryInlineAutoPlay(v);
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
            if (data.cmd === 'setPiPAllowed') {
              window.__reyPiPAllowed = !!data.allowed;
              applyPiPFlag(v);
              return;
            }
            if (!v) return;
            try {
              if (data.cmd === 'enterPiP') {
                if (!window.__reyPiPAllowed) return;
                if (typeof v.webkitSetPresentationMode === 'function' && v.webkitPresentationMode !== 'picture-in-picture') {
                  if (v.paused) { v.play().catch(function(){}); }
                  v.webkitSetPresentationMode('picture-in-picture');
                }
              } else if (data.cmd === 'exitPiP') {
                if (typeof v.webkitSetPresentationMode === 'function' && v.webkitPresentationMode === 'picture-in-picture') {
                  v.webkitSetPresentationMode('inline');
                }
              } else if (data.cmd === 'togglePiP') {
                if (!window.__reyPiPAllowed) {
                  if (typeof v.webkitSetPresentationMode === 'function' && v.webkitPresentationMode === 'picture-in-picture') {
                    v.webkitSetPresentationMode('inline');
                  }
                  return;
                }
                if (typeof v.webkitSetPresentationMode === 'function') {
                  if (v.webkitPresentationMode === 'picture-in-picture') {
                    v.webkitSetPresentationMode('inline');
                  } else {
                    if (v.paused) { v.play().catch(function(){}); }
                    v.webkitSetPresentationMode('picture-in-picture');
                  }
                }
              } else if (data.cmd === 'play') {
                window.__reyWantAutoPlay = true;
                v.play().catch(function(){});
              } else if (data.cmd === 'pause') {
                window.__reyWantAutoPlay = false;
                v.pause();
              } else if (data.cmd === 'seek' && typeof data.seconds === 'number') {
                v.currentTime = Math.max(0, data.seconds);
              }
            } catch (err) {}
          });
        })();
        """

        let script = WKUserScript(source: bridgeJS, injectionTime: .atDocumentEnd, forMainFrameOnly: false)
        ucc.addUserScript(script)
        config.userContentController = ucc

        let wv = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 220), configuration: config)
        wv.navigationDelegate = self
        wv.scrollView.isScrollEnabled = false
        wv.scrollView.bounces = false
        wv.scrollView.contentInsetAdjustmentBehavior = .never
        wv.isOpaque = true
        wv.backgroundColor = .black
        self.webView = wv
        return wv
    }

    public func attach(webView wv: WKWebView, to container: UIView) {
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
            container.layoutIfNeeded()
        }
    }

    private func loadEmbedHTML(in wv: WKWebView, request: PendingLoad) {
        let autoplayFlag = request.autoPlay ? 1 : 0
        let bundleID = (Bundle.main.bundleIdentifier ?? "org.streamvault.ios").lowercased()
        let originString = "https://\(bundleID)"
        let encodedOrigin = originString.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? originString
        let embedSrc = "https://www.youtube.com/embed/\(request.videoID)?playsinline=1&enablejsapi=1&rel=0&modestbranding=1&start=\(request.startSeconds)&autoplay=\(autoplayFlag)&origin=\(encodedOrigin)&widget_referrer=\(encodedOrigin)"
        let allowAttr = request.pipEnabled
            ? "accelerometer; autoplay; clipboard-write; encrypted-media; gyroscope; picture-in-picture; web-share"
            : "accelerometer; autoplay; clipboard-write; encrypted-media; gyroscope; web-share"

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
            allow="\(allowAttr)"
            allowfullscreen>
          </iframe>
          <script>
            (function() {
              var wantPlay = \(request.autoPlay ? "true" : "false");
              var f = document.getElementById('yt-embed');
              function sendPlay() {
                if (!wantPlay || !f || !f.contentWindow) return;
                f.contentWindow.postMessage(JSON.stringify({event:'listening',id:1}), '*');
                f.contentWindow.postMessage(JSON.stringify({event:'command',func:'playVideo',args:[]}), '*');
                f.contentWindow.postMessage({ source: 'rey-pip-cmd', cmd: 'play' }, '*');
              }
              if (f) {
                f.addEventListener('load', function() {
                  setTimeout(sendPlay, 250);
                  setTimeout(sendPlay, 850);
                });
              }
            })();
          </script>
        </body>
        </html>
        """

        let baseURL = URL(string: originString) ?? URL(string: "https://org.streamvault.ios")!
        wv.loadHTMLString(html, baseURL: baseURL)
    }

    public func enterPictureInPicture() {
        guard isPiPEnabled else { return }
        dispatchCommand("enterPiP")
    }

    public func exitPictureInPicture() {
        dispatchCommand("exitPiP")
    }

    public func togglePictureInPicture() {
        guard isPiPEnabled else {
            exitPictureInPicture()
            return
        }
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

    public func seek(to seconds: TimeInterval) {
        guard let wv = webView else { return }
        let clamped = max(0, seconds)
        let js = """
        (function() {
          var f = document.getElementById('yt-embed');
          if (f && f.contentWindow) {
            f.contentWindow.postMessage({ source: 'rey-pip-cmd', cmd: 'seek', seconds: \(clamped) }, '*');
            f.contentWindow.postMessage(JSON.stringify({event:'command',func:'seekTo',args:[\(clamped), true]}), '*');
          }
          window.postMessage({ source: 'rey-pip-cmd', cmd: 'seek', seconds: \(clamped) }, '*');
        })();
        """
        wv.evaluateJavaScript(js, completionHandler: nil)
    }

    public func teardown() {
        pendingLoad = nil
        teardownKeepingPending()
    }

    private func teardownKeepingPending() {
        loadedVideoID = nil
        if let wv = webView {
            wv.navigationDelegate = nil
            wv.stopLoading()
            wv.loadHTMLString("", baseURL: nil)
            wv.removeFromSuperview()
        }
        webView = nil
    }

    private func dispatchPiPAllowedFlag(_ allowed: Bool) {
        guard let wv = webView else { return }
        let flag = allowed ? "true" : "false"
        let js = """
        (function() {
          var f = document.getElementById('yt-embed');
          if (f && f.contentWindow) {
            f.contentWindow.postMessage({ source: 'rey-pip-cmd', cmd: 'setPiPAllowed', allowed: \(flag) }, '*');
          }
          window.postMessage({ source: 'rey-pip-cmd', cmd: 'setPiPAllowed', allowed: \(flag) }, '*');
        })();
        """
        wv.evaluateJavaScript(js, completionHandler: nil)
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
        let numVal = (body["value"] as? NSNumber)?.doubleValue ?? 0
        let durVal = (body["duration"] as? NSNumber)?.doubleValue ?? 0

        Task { @MainActor [weak self] in
            switch type {
            case "pip":
                self?.onPiPStateChanged?(boolVal)
            case "playing":
                self?.onPlaybackStateChanged?(boolVal)
            case "time":
                self?.onTimeUpdated?(numVal, durVal)
            case "ended":
                self?.onVideoEnded?()
            default:
                break
            }
        }
    }
}

/// UIKit container that guarantees `commitPendingLoadIfAttached()` executes ONLY after
/// the view is inside a live `UIWindow` with real non-zero geometry.
public final class YouTubeSurfaceContainerView: UIView {
    public weak var host: PersistentYouTubeWebViewHost?

    public override func didMoveToWindow() {
        super.didMoveToWindow()
        attachAndCommitIfReady()
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        attachAndCommitIfReady()
    }

    public func attachAndCommitIfReady() {
        guard let host else { return }
        let wv = host.ensureWebView()
        host.attach(webView: wv, to: self)
        if window != nil && bounds.width > 10 && bounds.height > 10 {
            host.commitPendingLoadIfAttached()
        }
    }
}

/// SwiftUI view that mounts the persistent YouTube WKWebView cleanly inside `VideoPlayerSheetView`.
public struct YouTubeCompliancePlayerView: UIViewRepresentable {
    public let host: PersistentYouTubeWebViewHost
    public let videoID: String
    public let startSeconds: Int
    public let isPlaying: Bool
    public let pipEnabled: Bool

    public init(
        host: PersistentYouTubeWebViewHost,
        videoID: String,
        startSeconds: Int = 0,
        isPlaying: Bool = true,
        pipEnabled: Bool = true
    ) {
        self.host = host
        self.videoID = videoID
        self.startSeconds = startSeconds
        self.isPlaying = isPlaying
        self.pipEnabled = pipEnabled
    }

    public func makeUIView(context: Context) -> YouTubeSurfaceContainerView {
        let container = YouTubeSurfaceContainerView()
        container.backgroundColor = .black
        container.host = host
        if host.loadedVideoID != videoID && host.pendingLoad?.videoID != videoID {
            host.prepareLoad(videoID: videoID, startSeconds: startSeconds, autoPlay: isPlaying, pipEnabled: pipEnabled)
        }
        container.attachAndCommitIfReady()
        return container
    }

    public func updateUIView(_ uiView: YouTubeSurfaceContainerView, context: Context) {
        uiView.host = host
        if host.loadedVideoID != videoID && host.pendingLoad?.videoID != videoID {
            host.prepareLoad(videoID: videoID, startSeconds: startSeconds, autoPlay: isPlaying, pipEnabled: pipEnabled)
        } else if host.isPiPEnabled != pipEnabled {
            host.setPiPEnabled(pipEnabled)
        }
        uiView.attachAndCommitIfReady()
    }
}

/// Invisible live host mounted in `RootContainerView` whenever `VideoPlayerSheetView` is minimized.
/// Always reparents the active `WKWebView` or `AVPlayerLayer` (`wv.superview !== container`) into the
/// live `UIWindow` so BOTH PiP (when ON) and independent background audio (when PiP is OFF) continue seamlessly!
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
            if let wv = engine.youTubeHost.webView, wv.superview !== container {
                engine.youTubeHost.attach(webView: wv, to: container)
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
