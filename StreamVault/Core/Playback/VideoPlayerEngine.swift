import AVFoundation
import Foundation
import MediaPlayer
import SwiftUI
import UIKit

/// Native AVFoundation Video Player Engine for Video Mode ONLY.
/// - Strictly NO Picture-in-Picture (PiP never activates; no floating video window).
/// - For authorised direct HLS/MP4 sources: detaches AVPlayerLayer on entering background so
///   authorised audio continues seamlessly while locked or in another app, with full Lock Screen
///   & Control Center controls, then seamlessly reattaches video frames on returning to foreground
///   without restarting playback.
/// - For official YouTube embed videos: strictly respects YouTube policy by pausing gracefully
///   on backgrounding and displaying a clear compliance explanation (never extracting YouTube audio).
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
    public private(set) var isVideoSurfaceDetachedForBackground: Bool = false
    public private(set) var backgroundComplianceNotice: String?
    public private(set) var errorMessage: String?

    /// Strictly disabled per product requirement (PiP must never activate).
    public let isPictureInPictureSupported: Bool = false

    /// Genuine variants discovered from the actual video source (never fabricated).
    public private(set) var availableVariants: [VideoStreamVariant] = []
    public private(set) var activeVariant: VideoStreamVariant?
    public private(set) var observedBitrateBps: Double?
    public private(set) var recentStallCount: Int = 0

    /// Genuine subtitle/caption options exposed by the AVPlayerItem's legible media selection group.
    public private(set) var availableCaptionOptions: [SubtitleTrackDescriptor] = []
    public private(set) var selectedCaptionID: String? = nil

    /// Incrementing signal telling YouTubeCompliancePlayerView to pause cleanly without reloading.
    public private(set) var youTubePauseSignal: Int = 0

    /// Callback invoked periodically and on pause/background/teardown to persist playback position per profile.
    public var onPositionChanged: ((VideoItem, TimeInterval) -> Void)?

    /// Callback invoked when the current video finishes playing (drives Video Mode Auto Play ON/OFF).
    public var onVideoEnded: ((VideoItem) -> Void)?

    private let qualityEngine = VideoQualityEngine()
    private let settings: GlobalSettingsStore
    private let networkMonitor: NetworkMonitor

    private weak var attachedPlayerLayer: AVPlayerLayer?
    private var timeObserverToken: Any?
    private var statusObservation: NSKeyValueObservation?
    private var timeControlObservation: NSKeyValueObservation?
    private var loadedRangesObservation: NSKeyValueObservation?
    private var stallObserver: NSObjectProtocol?
    private var endObserver: NSObjectProtocol?
    private var backgroundObserver: NSObjectProtocol?
    private var foregroundObserver: NSObjectProtocol?
    private var interruptionObserver: NSObjectProtocol?
    private var routeChangeObserver: NSObjectProtocol?
    private var manifestTask: Task<Void, Never>?
    private var artworkTask: Task<Void, Never>?
    private var cachedThumbnail: UIImage?
    private var remoteCommandTokens: [(MPRemoteCommand, Any)] = []
    private var wasPlayingBeforeInterruption: Bool = false
    private var lastQualityAdaptationAt: Date = .distantPast
    private var lastSavedTick: TimeInterval = -10

    public init(settings: GlobalSettingsStore, networkMonitor: NetworkMonitor) {
        self.settings = settings
        self.networkMonitor = networkMonitor
        self.playbackRate = settings.defaultPlaybackSpeed
        super.init()
        observeAppLifecycleAndAudioSession()
    }

    public func load(video: VideoItem, startPosition: TimeInterval = 0, autoPlay: Bool = true) {
        teardownInternal(clearCurrentVideo: false)
        self.currentVideo = video
        self.errorMessage = nil
        self.backgroundComplianceNotice = nil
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
        self.cachedThumbnail = nil

        guard video.sourceKind == .nativeAuthorisedHLS else {
            // Official YouTube embed items play strictly via compliant foreground WKWebView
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
        configureVideoRemoteCommands()

        let asset = AVURLAsset(url: url)
        let item = AVPlayerItem(asset: asset)
        item.preferredForwardBufferDuration = networkMonitor.tier == .wifi ? 18.0 : 12.0
        item.canUseNetworkResourcesForLiveStreamingWhilePaused = false

        let newPlayer = AVPlayer(playerItem: item)
        newPlayer.automaticallyWaitsToMinimizeStalling = true
        newPlayer.audiovisualBackgroundPlaybackPolicy = .continuesIfPossible
        newPlayer.volume = volume
        newPlayer.isMuted = isMuted
        self.player = newPlayer

        if !isVideoSurfaceDetachedForBackground {
            attachedPlayerLayer?.player = newPlayer
        }

        attachObservers(to: newPlayer, item: item, startPosition: startPosition, autoPlay: autoPlay)
        updateVideoNowPlayingInfo()
        fetchVideoArtwork(for: video)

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
        backgroundComplianceNotice = nil
        if currentVideo?.sourceKind == .youTubeOfficialEmbed {
            isPlaying.toggle()
            if !isPlaying {
                youTubePauseSignal &+= 1
                persistCurrentPosition()
            }
            return
        }
        guard let player else { return }
        if isPlaying {
            player.pause()
            isPlaying = false
            persistCurrentPosition()
        } else {
            configureVideoAudioSession()
            if currentTime >= duration - 1, duration > 5 {
                seek(to: 0)
            }
            player.playImmediately(atRate: playbackRate)
            isPlaying = true
        }
        updateVideoNowPlayingInfo()
    }

    public func play() {
        backgroundComplianceNotice = nil
        if currentVideo?.sourceKind == .youTubeOfficialEmbed {
            isPlaying = true
            return
        }
        guard let player else { return }
        configureVideoAudioSession()
        player.playImmediately(atRate: playbackRate)
        isPlaying = true
        updateVideoNowPlayingInfo()
    }

    public func pause() {
        if currentVideo?.sourceKind == .youTubeOfficialEmbed {
            isPlaying = false
            youTubePauseSignal &+= 1
            persistCurrentPosition()
            return
        }
        player?.pause()
        isPlaying = false
        persistCurrentPosition()
        updateVideoNowPlayingInfo()
    }

    public func seek(to seconds: TimeInterval) {
        let clamped = max(0, min(seconds, max(duration, seconds)))
        currentTime = clamped
        guard let player else { return }
        let cmTime = CMTime(seconds: clamped, preferredTimescale: 600)
        player.seek(to: cmTime, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor in
                self?.persistCurrentPosition()
                self?.updateVideoNowPlayingInfo()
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
        updateVideoNowPlayingInfo()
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

    /// Binds an AVPlayerLayer for inline/fullscreen rendering WITHOUT enabling Picture-in-Picture.
    public func attachPlayerLayer(_ layer: AVPlayerLayer) {
        attachedPlayerLayer = layer
        layer.player = isVideoSurfaceDetachedForBackground ? nil : player
    }

    public func dismissComplianceNotice() {
        backgroundComplianceNotice = nil
    }

    public func retryCurrentVideo() {
        guard let video = currentVideo else { return }
        load(video: video, startPosition: currentTime, autoPlay: true)
    }

    /// Handles iOS entering background (screen lock or switching apps) WITHOUT Picture-in-Picture.
    /// - Authorised HLS/MP4 videos detach their AVPlayerLayer so audio continues smoothly on the lock screen.
    /// - YouTube official embeds pause gracefully with a transparent compliance explanation.
    public func handleEnterBackground() {
        guard let video = currentVideo else { return }
        persistCurrentPosition()

        switch video.sourceKind {
        case .nativeAuthorisedHLS:
            // Detach video layer so iOS permits authorised background audio without PiP
            isVideoSurfaceDetachedForBackground = true
            attachedPlayerLayer?.player = nil
            updateVideoNowPlayingInfo()

        case .youTubeOfficialEmbed:
            // Respect YouTube's official background playback restriction
            if isPlaying {
                isPlaying = false
                youTubePauseSignal &+= 1
                backgroundComplianceNotice = "YouTube paused in the background because YouTube's official player does not permit background audio. Tap Play to continue from your saved position."
            }
        }
    }

    /// Seamlessly reattaches video rendering on returning to foreground without restarting playback.
    public func handleEnterForeground() {
        isVideoSurfaceDetachedForBackground = false
        if let player, currentVideo?.sourceKind == .nativeAuthorisedHLS {
            attachedPlayerLayer?.player = player
            updateVideoNowPlayingInfo()
        }
    }

    /// Immediately terminates all video playback, observers, and Lock Screen controls.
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
        artworkTask?.cancel()
        artworkTask = nil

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

        attachedPlayerLayer?.player = nil
        player?.pause()
        player?.replaceCurrentItem(with: nil)
        player = nil

        teardownVideoRemoteCommands()
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil

        isPlaying = false
        isBuffering = false
        isReady = false
        isVideoSurfaceDetachedForBackground = false
        if clearCurrentVideo {
            currentVideo = nil
            backgroundComplianceNotice = nil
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
                    self.updateVideoNowPlayingInfo()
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
                    self.updateVideoNowPlayingInfo()
                case .paused:
                    self.isBuffering = false
                    self.isPlaying = false
                    self.updateVideoNowPlayingInfo()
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
                self.updateVideoNowPlayingInfo()
                if let finished = self.currentVideo {
                    self.onVideoEnded?(finished)
                }
            }
        }
    }

    // MARK: - Lock Screen & Control Center Controls (Authorised Direct Video Only)

    private func configureVideoRemoteCommands() {
        teardownVideoRemoteCommands()
        UIApplication.shared.beginReceivingRemoteControlEvents()
        let center = MPRemoteCommandCenter.shared()

        center.playCommand.isEnabled = true
        let playToken = center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.play() }
            return .success
        }

        center.pauseCommand.isEnabled = true
        let pauseToken = center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.pause() }
            return .success
        }

        center.togglePlayPauseCommand.isEnabled = true
        let toggleToken = center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.togglePlayPause() }
            return .success
        }

        center.skipForwardCommand.isEnabled = true
        center.skipForwardCommand.preferredIntervals = [10]
        let fwdToken = center.skipForwardCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.seekBy(10) }
            return .success
        }

        center.skipBackwardCommand.isEnabled = true
        center.skipBackwardCommand.preferredIntervals = [10]
        let backToken = center.skipBackwardCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.seekBy(-10) }
            return .success
        }

        center.changePlaybackPositionCommand.isEnabled = true
        let seekToken = center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let posEvent = event as? MPChangePlaybackPositionCommandEvent else {
                return .commandFailed
            }
            Task { @MainActor in self?.seek(to: posEvent.positionTime) }
            return .success
        }

        remoteCommandTokens = [
            (center.playCommand, playToken),
            (center.pauseCommand, pauseToken),
            (center.togglePlayPauseCommand, toggleToken),
            (center.skipForwardCommand, fwdToken),
            (center.skipBackwardCommand, backToken),
            (center.changePlaybackPositionCommand, seekToken)
        ]
    }

    private func teardownVideoRemoteCommands() {
        for (command, token) in remoteCommandTokens {
            command.removeTarget(token)
        }
        remoteCommandTokens.removeAll()
    }

    private func updateVideoNowPlayingInfo() {
        guard let video = currentVideo, video.sourceKind == .nativeAuthorisedHLS else {
            return
        }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: video.title,
            MPMediaItemPropertyArtist: video.channelName,
            MPMediaItemPropertyPlaybackDuration: max(duration, video.durationSeconds),
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? Double(playbackRate) : 0.0,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.video.rawValue
        ]
        if let thumb = cachedThumbnail {
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: thumb.size) { _ in thumb }
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private func fetchVideoArtwork(for video: VideoItem) {
        artworkTask?.cancel()
        artworkTask = Task { [weak self] in
            guard let image = await ImageCacheManager.shared.image(for: video.thumbnailURL),
                  !Task.isCancelled else { return }
            self?.cachedThumbnail = image
            self?.updateVideoNowPlayingInfo()
        }
    }

    // MARK: - App Lifecycle, Interruptions & Route Changes

    private func observeAppLifecycleAndAudioSession() {
        backgroundObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleEnterBackground()
            }
        }

        foregroundObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.willEnterForegroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleEnterForeground()
            }
        }

        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let userInfo = notification.userInfo,
                  let typeRaw = userInfo[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: typeRaw) else { return }
            let optionsRaw = userInfo[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            let options = AVAudioSession.InterruptionOptions(rawValue: optionsRaw)
            Task { @MainActor [weak self] in
                guard let self, self.currentVideo != nil else { return }
                switch type {
                case .began:
                    self.wasPlayingBeforeInterruption = self.isPlaying
                    self.pause()
                case .ended:
                    if options.contains(.shouldResume), self.wasPlayingBeforeInterruption {
                        self.play()
                    }
                    self.wasPlayingBeforeInterruption = false
                @unknown default:
                    break
                }
            }
        }

        routeChangeObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let userInfo = notification.userInfo,
                  let reasonRaw = userInfo[AVAudioSessionRouteChangeReasonKey] as? UInt,
                  let reason = AVAudioSession.RouteChangeReason(rawValue: reasonRaw) else { return }
            if reason == .oldDeviceUnavailable {
                Task { @MainActor [weak self] in
                    guard let self, self.currentVideo != nil else { return }
                    self.pause()
                }
            }
        }
    }

    private func applyQualityPolicy(force: Bool) {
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

/// Native UIKit AVPlayerLayer host supporting smooth scaling and background-audio detach without PiP.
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
        engine.attachPlayerLayer(uiView.playerLayer)
    }

    public final class PlayerContainerView: UIView {
        public override class var layerClass: AnyClass { AVPlayerLayer.self }
        public var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }
}
