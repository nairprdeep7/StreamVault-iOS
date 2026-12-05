import Foundation

/// Single authority enforcing strict playback isolation across ALL THREE independent modes:
/// 1. Video Mode (`videoEngine`)
/// 2. Music Mode (`musicEngine`)
/// 3. साVAN Mode (`saavanEngine`)
///
/// Invariants:
/// - Never allows two modes to play audio or video simultaneously.
/// - Switching modes immediately stops all other modes' playback, releases their sessions,
///   and opens the newly selected mode with its own preserved navigation & tab context.
/// - Enforces Video Mode Auto Play ON/OFF preference consistently.
@MainActor
@Observable
public final class PlaybackIsolationCoordinator {
    public private(set) var currentMode: AppMode

    /// Independent bottom-tab memory per mode so switching modes preserves each mode's location.
    public var videoTab: AppTab = .home
    public var musicTab: AppTab = .home
    public var saavanTab: AppTab = .home

    public var selectedTab: AppTab {
        get {
            switch currentMode {
            case .video: return videoTab
            case .music: return musicTab
            case .saavan: return saavanTab
            }
        }
        set {
            switch currentMode {
            case .video: videoTab = newValue
            case .music: musicTab = newValue
            case .saavan: saavanTab = newValue
            }
        }
    }

    /// Presentation state for the Video Player sheet (Video Mode only).
    public var isVideoPlayerPresented: Bool = false

    /// Saved video context used to restore exact playback position when returning to Video Mode.
    public private(set) var savedVideoBeforeModeSwitch: (video: VideoItem, position: TimeInterval)?
    public private(set) var restoredVideoBannerMessage: String?

    /// Up-next provider wired by AppEnvironment to power Video Mode Auto Play ON/OFF and Lock Screen Next.
    public var nextVideoProvider: ((VideoItem) -> VideoItem?)?

    private var previousVideoStack: [VideoItem] = []

    public let videoEngine: VideoPlayerEngine
    public let musicEngine: MusicAudioEngine
    public let saavanEngine: MusicAudioEngine

    private let settings: GlobalSettingsStore
    private let profileStore: ProfileDataStore
    private let accountManager: AccountManager

    public init(
        settings: GlobalSettingsStore,
        profileStore: ProfileDataStore,
        accountManager: AccountManager,
        networkMonitor: NetworkMonitor
    ) {
        self.settings = settings
        self.profileStore = profileStore
        self.accountManager = accountManager
        let initialMode = settings.isModeEnabled(settings.lastActiveMode)
            ? settings.lastActiveMode
            : (settings.enabledModes.first ?? .video)
        self.currentMode = initialMode
        self.videoEngine = VideoPlayerEngine(settings: settings, networkMonitor: networkMonitor)
        self.musicEngine = MusicAudioEngine(settings: settings)
        self.saavanEngine = MusicAudioEngine(settings: settings)

        wireCallbacks()
    }

    private func wireCallbacks() {
        videoEngine.onPositionChanged = { [weak self] video, seconds in
            guard let self else { return }
            self.profileStore.recordVideoWatch(
                video: video,
                positionSeconds: seconds,
                for: self.accountManager.activeProfile.id
            )
        }

        videoEngine.onVideoEnded = { [weak self] finishedVideo in
            guard let self, self.currentMode == .video, self.settings.videoAutoPlayNext else { return }
            if let nextVideo = self.nextVideoProvider?(finishedVideo) {
                self.playVideo(nextVideo, fromSavedPosition: false)
            }
        }

        videoEngine.onRestoreFromPictureInPicture = { [weak self] in
            guard let self, self.currentMode == .video, self.videoEngine.currentVideo != nil else { return }
            self.isVideoPlayerPresented = true
        }

        videoEngine.onNextTrackRequested = { [weak self] in
            guard let self, self.currentMode == .video, let current = self.videoEngine.currentVideo else { return }
            if let nextVideo = self.nextVideoProvider?(current) {
                self.playVideo(nextVideo, fromSavedPosition: false)
            }
        }

        videoEngine.onPreviousTrackRequested = { [weak self] in
            guard let self, self.currentMode == .video else { return }
            if self.videoEngine.currentTime > 4 {
                self.videoEngine.seek(to: 0)
            } else if let prev = self.previousVideoStack.popLast() {
                self.playVideo(prev, fromSavedPosition: false, recordPrevious: false)
            } else {
                self.videoEngine.seek(to: 0)
            }
        }

        musicEngine.onTrackPositionChanged = { [weak self] track, seconds in
            guard let self else { return }
            self.profileStore.recordMusicPlay(
                track: track,
                positionSeconds: seconds,
                for: self.accountManager.activeProfile.id
            )
        }

        saavanEngine.onTrackPositionChanged = { [weak self] track, seconds in
            guard let self else { return }
            self.profileStore.recordMusicPlay(
                track: track,
                positionSeconds: seconds,
                for: self.accountManager.activeProfile.id
            )
        }
    }

    /// Returns the audio engine belonging strictly to the currently active audio mode.
    public var activeAudioEngine: MusicAudioEngine? {
        switch currentMode {
        case .video: return nil
        case .music: return musicEngine
        case .saavan: return saavanEngine
        }
    }

    /// Cycles to the next enabled mode (used when tapping the compact mode logo).
    public func toggleMode() {
        let enabled = settings.enabledModes
        guard enabled.count > 1 else { return }
        if let idx = enabled.firstIndex(of: currentMode) {
            let next = enabled[(idx + 1) % enabled.count]
            switchMode(to: next)
        } else if let first = enabled.first {
            switchMode(to: first)
        }
    }

    /// Strict 3-mode transition: immediately stops ALL other modes before activating target.
    public func switchMode(to target: AppMode) {
        guard settings.isModeEnabled(target) else { return }
        guard target != currentMode else { return }

        // Save Video context if leaving Video Mode
        if currentMode == .video, let saved = videoEngine.stopAndKeepVideoReferenceForRestore() {
            savedVideoBeforeModeSwitch = saved
        }

        // Stop ALL playback engines strictly to guarantee zero simultaneous playback
        isVideoPlayerPresented = false
        restoredVideoBannerMessage = nil
        videoEngine.teardownImmediately()
        musicEngine.teardownImmediately()
        saavanEngine.teardownImmediately()

        currentMode = target
        settings.lastActiveMode = target

        // Restore saved video position when returning to Video Mode
        if target == .video, let saved = savedVideoBeforeModeSwitch {
            videoEngine.load(video: saved.video, startPosition: saved.position, autoPlay: false)
            restoredVideoBannerMessage = "Restored \"\(saved.video.title)\" at \(MediaTimeFormatter.format(seconds: saved.position))"
        }
    }

    public func switchToMusicMode() {
        switchMode(to: .music)
    }

    public func switchToVideoMode() {
        switchMode(to: .video)
    }

    public func switchToSaavanMode() {
        switchMode(to: .saavan)
    }

    /// Ensures the active mode remains valid if the user disables it in Settings → Mode Visibility.
    public func enforceEnabledModeAfterVisibilityChange() {
        if !settings.isModeEnabled(currentMode), let fallback = settings.enabledModes.first {
            switchMode(to: fallback)
        }
    }

    /// Starts video playback (allowed ONLY in Video Mode).
    public func playVideo(_ video: VideoItem, fromSavedPosition: Bool = true, recordPrevious: Bool = true) {
        if currentMode != .video {
            if settings.isModeEnabled(.video) {
                switchMode(to: .video)
            } else {
                return
            }
        }
        // Defensive isolation check
        musicEngine.teardownImmediately()
        saavanEngine.teardownImmediately()

        if recordPrevious, let current = videoEngine.currentVideo, current.id != video.id {
            previousVideoStack.append(current)
            if previousVideoStack.count > 25 {
                previousVideoStack.removeFirst()
            }
        }

        let startAt = fromSavedPosition
            ? profileStore.savedVideoPosition(videoID: video.id, for: accountManager.activeProfile.id)
            : 0
        restoredVideoBannerMessage = nil
        videoEngine.load(video: video, startPosition: startAt, autoPlay: true)
        savedVideoBeforeModeSwitch = (video, startAt)
        isVideoPlayerPresented = true
    }

    /// Starts audio-only playback in Music Mode (Audius).
    public func playMusic(track: MusicTrack, inQueue queue: [MusicTrack]? = nil, resumeSavedPosition: Bool = false) {
        if currentMode != .music {
            if settings.isModeEnabled(.music) {
                switchMode(to: .music)
            } else {
                return
            }
        }
        videoEngine.teardownImmediately()
        saavanEngine.teardownImmediately()
        isVideoPlayerPresented = false

        let startAt = resumeSavedPosition
            ? profileStore.savedMusicPosition(trackID: track.id, for: accountManager.activeProfile.id)
            : 0
        musicEngine.play(track: track, inQueue: queue, startPosition: startAt)
    }

    /// Starts audio-only playback in साVAN Mode (completely isolated from Video & Music engines).
    public func playSaavan(track: MusicTrack, inQueue queue: [MusicTrack]? = nil, resumeSavedPosition: Bool = false) {
        if currentMode != .saavan {
            if settings.isModeEnabled(.saavan) {
                switchMode(to: .saavan)
            } else {
                return
            }
        }
        videoEngine.teardownImmediately()
        musicEngine.teardownImmediately()
        isVideoPlayerPresented = false

        let startAt = resumeSavedPosition
            ? profileStore.savedMusicPosition(trackID: track.id, for: accountManager.activeProfile.id)
            : 0
        saavanEngine.play(track: track, inQueue: queue, startPosition: startAt)
    }

    /// Cleanly isolates playback when switching between Primary, Secondary, and Guest profiles.
    public func switchAccount(to newProfile: AccountProfile) {
        guard newProfile.id != accountManager.activeProfile.id else { return }

        videoEngine.teardownImmediately()
        musicEngine.teardownImmediately()
        saavanEngine.teardownImmediately()
        isVideoPlayerPresented = false
        savedVideoBeforeModeSwitch = nil
        restoredVideoBannerMessage = nil

        accountManager.switchProfile(to: newProfile)
    }

    public func dismissRestoredBanner() {
        restoredVideoBannerMessage = nil
    }

    /// Diagnostic invariant helper verified by automated tests: at most ONE mode may ever play.
    public var hasSimultaneousPlayback: Bool {
        let activeCount = [videoEngine.isPlaying, musicEngine.isPlaying, saavanEngine.isPlaying]
            .filter { $0 }
            .count
        return activeCount > 1
    }
}
