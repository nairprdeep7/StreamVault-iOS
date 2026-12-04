import AVFoundation
import AVKit
import Combine
import Foundation
import SwiftUI
import UIKit

/// Native AVFoundation Video Player Engine for Video Mode ONLY.
/// Supports ABR quality adaptation, PiP, playback speeds (0.25x–2.5x), captions/subtitles,
/// stall recovery, playback position memory, and immediate deterministic teardown on mode switch.
@MainActor
@Observable
public final class VideoPlayerEngine: NSObject {
    public private(set) var player: AVPlayer?
    public private(set) var currentVideo: VideoItem?
    public private(set) var isPlaying: Bool = false
    public private(set) var isBuffering: Bool = false
    public private(set) var isReady: Bool = false
    public private(set) var currentTime: TimeInterval = 0
    public private(set) var duration: TimeInterval = 0
    public private(set) var bufferedTime: TimeInterval = 0
    public private(set) var playbackRate: Float = 1.0
    public private(set) var volume: Float = 1.0
    public private(set) var isMuted: Bool = false
    public private(set) var isFullScreen: Bool = false
    public private(set) var isPictureInPictureActive: Bool = false
    public private(set) var isPictureInPicturePossible: Bool = false
    public private(set) var errorMessage: String?

    /// Genuine variants discovered from the actual video source (never fabricated).
    public private(set) var availableVariants: [VideoStreamVariant] = []
    public private(set) var activeVariant: VideoStreamVariant?
    public private(set) var observedBitrateBps: Double?
    public private(set) var recentStallCount: Int = 0

    /// Genuine subtitle/caption options exposed by the AVPlayerItem's legible media selection group.
    public private(set) var availableCaptionOptions: [SubtitleTrackDescriptor] = []
    public private(set) var selectedCaptionID: String? = nil

    /// Callback invoked periodically and on pause/teardown to persist playback position per profile.
    public var onPositionChanged: ((VideoItem, TimeInterval) -> Void)?

    private let qualityEngine = VideoQualityEngine()
    private let settings: GlobalSettingsStore
    private let networkMonitor: NetworkMonitor

    private var timeObserverToken: Any?
    private var statusObservation: NSKeyValueObservation?
    private var timeControlObservation: NSKeyValueObservation?
    private var loadedRangesObservation: NSKeyValueObservation?
    private var stallObserver: NSObjectProtocol?
    private var endObserver: NSObjectProtocol?
    private var manifestTask: Task<Void, Never>?
    private var pipController: AVPictureInPictureController?
    private var lastQualityAdaptationAt: Date = .distantPast
    private var lastSavedTick: TimeInterval = -10

    public init(settings: GlobalSettingsStore, networkMonitor: NetworkMonitor) {
        self.settings = settings
        self.networkMonitor = networkMonitor
        self.playbackRate = settings.defaultPlaybackSpeed
        super.init()
    }

    public func load(video: VideoItem, startPosition: TimeInterval = 0, autoPlay: Bool = true) {
        teardownInternal(clearCurrentVideo: false)
        self.currentVideo = video
        self.errorMessage = nil
        self.isReady = false
        self.isBuffering = true
        self.currentTime = max(0, startPosition)
        self.duration = video.durationSeconds
        self.bufferedTime = 0
        self.recentStallCount = 0
        self.availableVariants = video.declaredVariants
        self.activeVariant = nil
        self.availableCaptionOptions = video.subtitleTracks
        self.selectedCaptionID = settings.captionsEnabledByDefault ? video.subtitleTracks.first?.id : nil
        self.playbackRate = settings.defaultPlaybackSpeed

        guard video.sourceKind == .nativeAuthorisedHLS else {
            // Official YouTube embed items are rendered by YouTubeCompliancePlayerView (foreground only)
            self.isBuffering = false
            self.isReady = true
            self.isPlaying = autoPlay
            return
        }

        guard let url = video.masterStreamURL else {
            self.isBuffering = false
            self.errorMessage = "This video source is currently unavailable."
            return
        }

        configureVideoAudioSession()

        let asset = AVURLAsset(url: url)
        let item = AVPlayerItem(asset: asset)
        // Intelligent initial buffering for fast startup and reduced stalling
        item.preferredForwardBufferDuration = networkMonitor.tier == .wifi ? 18.0 : 12.0
        item.canUseNetworkResourcesForLiveStreamingWhilePaused = false

        let newPlayer = AVPlayer(playerItem: item)
        newPlayer.automaticallyWaitsToMinimizeStalling = true
        newPlayer.volume = volume
        newPlayer.isMuted = isMuted
        self.player = newPlayer

        attachObservers(to: newPlayer, item: item, startPosition: startPosition, autoPlay: autoPlay)

        // Inspect genuine HLS variants asynchronously without blocking startup
        manifestTask = Task { [weak self] in
            guard let self else { return }
            let variants = await self.qualityEngine.discoverGenuineVariants(for: url)
            guard !Task.isCancelled else { return }
            self.availableVariants = variants
            self.applyQualityPolicy(force: true)
            await self.refreshLegibleMediaOptions(for: item)
        }
    }

    public func togglePlayPause() {
        if currentVideo?.sourceKind == .youTubeOfficialEmbed {
            isPlaying.toggle()
            return
        }
        guard let player else { return }
        if isPlaying {
            player.pause()
            isPlaying = false
            persistCurrentPosition()
        } else {
            if currentTime >= duration - 1, duration > 5 {
                seek(to: 0)
            }
            player.playImmediately(atRate: playbackRate)
            isPlaying = true
        }
    }

    public func play() {
        if currentVideo?.sourceKind == .youTubeOfficialEmbed {
            isPlaying = true
            return
        }
        guard let player else { return }
        player.playImmediately(atRate: playbackRate)
        isPlaying = true
    }

    public func pause() {
        if currentVideo?.sourceKind == .youTubeOfficialEmbed {
            isPlaying = false
            persistCurrentPosition()
            return
        }
        player?.pause()
        isPlaying = false
        persistCurrentPosition()
    }

    public func seek(to seconds: TimeInterval) {
        let clamped = max(0, min(seconds, max(duration, seconds)))
        currentTime = clamped
        guard let player else { return }
        let cmTime = CMTime(seconds: clamped, preferredTimescale: 600)
        player.seek(to: cmTime, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor in
                self?.persistCurrentPosition()
            }
        }
    }

    public func seekBy(_ delta: TimeInterval) {
        seek(to: currentTime + delta)
    }

    public func setPlaybackSpeed(_ rate: Float) {
        playbackRate = rate
        settings.defaultPlaybackSpeed = rate
        if isPlaying, let player {
            player.rate = rate
        }
    }

    public func setVolume(_ value: Float) {
        let clamped = max(0, min(1, value))
        volume = clamped
        isMuted = clamped == 0
        player?.volume = clamped
        player?.isMuted = isMuted
    }

    public func toggleMute() {
        isMuted.toggle()
        player?.isMuted = isMuted
    }

    /// Updates global shared video quality preference and applies immediately to current playback.
    public func setSharedQualityPreference(_ preference: VideoQualityPreference) {
        settings.sharedVideoQuality = preference
        applyQualityPolicy(force: true)
    }

    public func selectCaptionTrack(id: String?) {
        selectedCaptionID = id
        guard let item = player?.currentItem else { return }
        Task {
            guard let group = try? await item.asset.loadMediaSelectionGroup(for: .legible) else { return }
            if let id,
               let option = group.options.first(where: { $0.locale?.identifier == id || $0.displayName == id }) {
                item.select(option, in: group)
            } else {
                item.select(nil, in: group)
            }
        }
    }

    public func attachPlayerLayer(_ layer: AVPlayerLayer) {
        layer.player = player
        guard settings.pictureInPictureEnabled,
              AVPictureInPictureController.isPictureInPictureSupported() else {
            pipController = nil
            isPictureInPicturePossible = false
            return
        }
        if pipController?.playerLayer !== layer {
            let controller = AVPictureInPictureController(playerLayer: layer)
            controller?.delegate = self
            controller?.canStartPictureInPictureAutomaticallyFromInline = true
            pipController = controller
            isPictureInPicturePossible = controller?.isPictureInPicturePossible ?? false
        }
    }

    public func togglePictureInPicture() {
        guard let pipController else { return }
        if pipController.isPictureInPictureActive {
            pipController.stopPictureInPicture()
        } else if pipController.isPictureInPicturePossible {
            pipController.startPictureInPicture()
        }
    }

    public func retryCurrentVideo() {
        guard let video = currentVideo else { return }
        load(video: video, startPosition: currentTime, autoPlay: true)
    }

    /// Immediately terminates all video playback, PiP, observers, and audio session bindings.
    /// Guaranteed to leave zero active video playback or background audio when switching to Music Mode.
    public func teardownImmediately() {
        persistCurrentPosition()
        teardownInternal(clearCurrentVideo: true)
    }

    public func stopAndKeepVideoReferenceForRestore() -> (video: VideoItem, position: TimeInterval)? {
        guard let video = currentVideo else { return nil }
        let savedPos = currentTime
        onPositionChanged?(video, savedPos)
        teardownInternal(clearCurrentVideo: true)
        return (video, savedPos)
    }

    private func teardownInternal(clearCurrentVideo: Bool) {
        manifestTask?.cancel()
        manifestTask = nil

        if let pip = pipController, pip.isPictureInPictureActive {
            pip.stopPictureInPicture()
        }
        pipController = nil
        isPictureInPictureActive = false
        isPictureInPicturePossible = false

        if let token = timeObserverToken, let existingPlayer = player {
            existingPlayer.removeTimeObserver(token)
        }
        timeObserverToken = nil
        statusObservation?.invalidate()
        statusObservation = nil
        timeControlObservation?.invalidate()
        timeControlObservation = nil
        loadedRangesObservation?.invalidate()
        loadedRangesObservation = nil

        if let stallObserver {
            NotificationCenter.default.removeObserver(stallObserver)
        }
        stallObserver = nil
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
        }
        endObserver = nil

        player?.pause()
        player?.replaceCurrentItem(with: nil)
        player = nil

        isPlaying = false
        isBuffering = false
        isReady = false
        if clearCurrentVideo {
            currentVideo = nil
        }
    }

    private func configureVideoAudioSession() {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .moviePlayback, options: [])
            try session.setActive(true)
        } catch {
            // Non-fatal in simulator or restricted audio states
        }
    }

    private func attachObservers(
        to player: AVPlayer,
        item: AVPlayerItem,
        startPosition: TimeInterval,
        autoPlay: Bool
    ) {
        statusObservation = item.observe(\.status, options: [.new]) { [weak self] observedItem, _ in
            let status = observedItem.status
            let errText = observedItem.error?.localizedDescription
            Task { @MainActor [weak self] in
                guard let self else { return }
                switch status {
                case .readyToPlay:
                    self.isReady = true
                    self.isBuffering = false
                    let assetDuration = observedItem.duration.seconds
                    if assetDuration.isFinite && assetDuration > 0 {
                        self.duration = assetDuration
                    }
                    if startPosition > 1 && startPosition < self.duration - 2 {
                        let cm = CMTime(seconds: startPosition, preferredTimescale: 600)
                        player.seek(to: cm, toleranceBefore: .zero, toleranceAfter: .zero)
                    }
                    self.applyQualityPolicy(force: true)
                    if autoPlay {
                        player.playImmediately(atRate: self.playbackRate)
                        self.isPlaying = true
                    }
                case .failed:
                    self.isBuffering = false
                    self.isPlaying = false
                    self.errorMessage = errText ?? "Unable to play this video stream. Check your connection and retry."
                default:
                    break
                }
            }
        }

        timeControlObservation = player.observe(\.timeControlStatus, options: [.new]) { [weak self] observedPlayer, _ in
            let status = observedPlayer.timeControlStatus
            Task { @MainActor [weak self] in
                guard let self else { return }
                switch status {
                case .waitingToPlayAtSpecifiedRate:
                    self.isBuffering = true
                case .playing:
                    self.isBuffering = false
                    self.isPlaying = true
                case .paused:
                    self.isBuffering = false
                    self.isPlaying = false
                @unknown default:
                    break
                }
            }
        }

        loadedRangesObservation = item.observe(\.loadedTimeRanges, options: [.new]) { [weak self] observedItem, _ in
            let range = observedItem.loadedTimeRanges.first?.timeRangeValue
            let buffered = range.map { ($0.start + $0.duration).seconds } ?? 0
            Task { @MainActor [weak self] in
                if buffered.isFinite {
                    self?.bufferedTime = buffered
                }
            }
        }

        let interval = CMTime(seconds: 0.5, preferredTimescale: 600)
        timeObserverToken = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            let seconds = time.seconds
            Task { @MainActor [weak self] in
                guard let self, seconds.isFinite else { return }
                self.currentTime = seconds
                if let event = self.player?.currentItem?.accessLog()?.events.last,
                   event.observedBitrate > 0 {
                    self.observedBitrateBps = event.observedBitrate
                    self.applyQualityPolicy(force: false)
                }
                if abs(seconds - self.lastSavedTick) >= 5 {
                    self.lastSavedTick = seconds
                    self.persistCurrentPosition()
                }
            }
        }

        stallObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemPlaybackStalled,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.recentStallCount += 1
                self.isBuffering = true
                self.applyQualityPolicy(force: true)
                // Attempt gentle stall recovery when online
                if self.networkMonitor.isConnected, self.isPlaying {
                    self.player?.playImmediately(atRate: self.playbackRate)
                }
            }
        }

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isPlaying = false
                self.persistCurrentPosition()
            }
        }
    }

    private func applyQualityPolicy(force: Bool) {
        // Avoid rapid oscillation: minimum 8s hysteresis unless explicitly forced
        if !force && Date().timeIntervalSince(lastQualityAdaptationAt) < 8.0 {
            return
        }
        guard let item = player?.currentItem else { return }

        let chosen = VideoQualityEngine.selectOptimalVariant(
            preference: settings.sharedVideoQuality,
            availableVariants: availableVariants,
            networkTier: networkMonitor.tier,
            observedBitrateBps: observedBitrateBps,
            recentStallCount: recentStallCount,
            allowCellularHighQuality: settings.allowCellularHighQuality
        )
        activeVariant = chosen

        let peakBitrate = VideoQualityEngine.preferredPeakBitRate(
            preference: settings.sharedVideoQuality,
            selectedVariant: chosen,
            networkTier: networkMonitor.tier,
            observedBitrateBps: observedBitrateBps,
            recentStallCount: recentStallCount,
            allowCellularHighQuality: settings.allowCellularHighQuality
        )

        item.preferredPeakBitRate = peakBitrate
        if let dims = chosen?.resolution.pixelDimensions {
            item.preferredMaximumResolution = CGSize(width: dims.width, height: dims.height)
        } else {
            item.preferredMaximumResolution = .zero
        }
        lastQualityAdaptationAt = .now
    }

    private func refreshLegibleMediaOptions(for item: AVPlayerItem) async {
        guard let group = try? await item.asset.loadMediaSelectionGroup(for: .legible) else { return }
        let tracks = group.options.map { opt in
            SubtitleTrackDescriptor(
                id: opt.locale?.identifier ?? opt.displayName,
                languageCode: opt.locale?.identifier ?? "und",
                displayName: opt.displayName
            )
        }
        if !tracks.isEmpty {
            self.availableCaptionOptions = tracks
            if settings.captionsEnabledByDefault {
                let preferred = tracks.first(where: { $0.languageCode.hasPrefix(settings.preferredCaptionLanguage) }) ?? tracks.first
                selectCaptionTrack(id: preferred?.id)
            }
        }
    }

    private func persistCurrentPosition() {
        guard let video = currentVideo else { return }
        onPositionChanged?(video, currentTime)
    }
}

extension VideoPlayerEngine: AVPictureInPictureControllerDelegate {
    nonisolated public func pictureInPictureControllerDidStartPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        Task { @MainActor in
            self.isPictureInPictureActive = true
        }
    }

    nonisolated public func pictureInPictureControllerDidStopPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        Task { @MainActor in
            self.isPictureInPictureActive = false
        }
    }
}

/// Native UIKit AVPlayerLayer host supporting smooth scaling and AVPictureInPictureController.
public struct NativeAVPlayerSurface: UIViewRepresentable {
    public let engine: VideoPlayerEngine

    public init(engine: VideoPlayerEngine) {
        self.engine = engine
    }

    public func makeUIView(context: Context) -> PlayerContainerView {
        let view = PlayerContainerView()
        view.backgroundColor = .black
        view.playerLayer.videoGravity = .resizeAspect
        engine.attachPlayerLayer(view.playerLayer)
        return view
    }

    public func updateUIView(_ uiView: PlayerContainerView, context: Context) {
        if uiView.playerLayer.player !== engine.player {
            engine.attachPlayerLayer(uiView.playerLayer)
        }
    }

    public final class PlayerContainerView: UIView {
        public override class var layerClass: AnyClass { AVPlayerLayer.self }
        public var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }
}
