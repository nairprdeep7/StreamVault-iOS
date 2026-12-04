import Foundation

/// Single authority enforcing strict playback isolation between Video Mode and Music Mode.
/// Invariants:
/// 1. Video Mode and Music Mode NEVER play simultaneously.
/// 2. Switching Video → Music immediately stops video, releases its session, saves position,
///    and NEVER carries over video audio into Music Mode.
/// 3. Switching Music → Video immediately stops audio, clears Lock Screen/Now Playing,
///    and restores the previous video's saved playback position.
/// 4. Remembers the last selected mode across app restarts.
@MainActor
@Observable
public final class PlaybackIsolationCoordinator {
    public private(set) var currentMode: AppMode
    public var selectedTab: AppTab = .home

    /// Presentation state for the Video Player sheet (Video Mode only).
    public var isVideoPlayerPresented: Bool = false

    /// Saved video context used to restore exact playback position when returning to Video Mode.
    public private(set) var savedVideoBeforeMusicSwitch: (video: VideoItem, position: TimeInterval)?
    public private(set) var restoredVideoBannerMessage: String?

    public let videoEngine: VideoPlayerEngine
    public let musicEngine: MusicAudioEngine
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
        self.currentMode = settings.lastActiveMode
        self.videoEngine = VideoPlayerEngine(settings: settings, networkMonitor: networkMonitor)
        self.musicEngine = MusicAudioEngine(settings: settings)

        wirePositionPersistence()
    }

    private func wirePositionPersistence() {
        videoEngine.onPositionChanged = { [weak self] video, seconds in
            guard let self else { return }
            self.profileStore.recordVideoWatch(
                video: video,
                positionSeconds: seconds,
                for: self.accountManager.activeProfile.id
            )
        }

        musicEngine.onTrackPositionChanged = { [weak self] track, seconds in
            guard let self else { return }
            self.profileStore.recordMusicPlay(
                track: track,
                positionSeconds: seconds,
                for: self.accountManager.activeProfile.id
            )
        }
    }

    /// Toggles between Video Mode and Music Mode when the user taps the top-left brand logo.
    public func toggleMode() {
        switch currentMode {
        case .video:
            switchToMusicMode()
        case .music:
            switchToVideoMode()
        }
    }

    /// Video → Music strict transition.
    public func switchToMusicMode() {
        guard currentMode != .music else { return }

        // 1. Stop currently playing video immediately, save position, release session
        if let saved = videoEngine.stopAndKeepVideoReferenceForRestore() {
            savedVideoBeforeMusicSwitch = saved
        }
        isVideoPlayerPresented = false
        restoredVideoBannerMessage = nil

        // 2. Ensure zero video playback remains active
        videoEngine.teardownImmediately()

        // 3. Switch mode & persist across restart (never auto-continue previous video's audio)
        currentMode = .music
        settings.lastActiveMode = .music
    }

    /// Music → Video strict transition.
    public func switchToVideoMode() {
        guard currentMode != .video else { return }

        // 1. Stop music playback immediately and release audio session / Now Playing
        musicEngine.teardownImmediately()

        // 2. Switch mode & persist across restart
        currentMode = .video
        settings.lastActiveMode = .video

        // 3. Restore previous video's saved playback position without creating duplicate sessions
        if let saved = savedVideoBeforeMusicSwitch {
            videoEngine.load(video: saved.video, startPosition: saved.position, autoPlay: false)
            restoredVideoBannerMessage = "Restored \"\(saved.video.title)\" at \(MediaTimeFormatter.format(seconds: saved.position))"
        }
    }

    /// Starts video playback (allowed ONLY in Video Mode).
    public func playVideo(_ video: VideoItem, fromSavedPosition: Bool = true) {
        if currentMode != .video {
            switchToVideoMode()
        }
        // Defensive isolation check
        musicEngine.teardownImmediately()

        let startAt = fromSavedPosition
            ? profileStore.savedVideoPosition(videoID: video.id, for: accountManager.activeProfile.id)
            : 0
        restoredVideoBannerMessage = nil
        videoEngine.load(video: video, startPosition: startAt, autoPlay: true)
        savedVideoBeforeMusicSwitch = (video, startAt)
        isVideoPlayerPresented = true
    }

    /// Starts audio-only music playback (allowed ONLY in Music Mode).
    public func playMusic(track: MusicTrack, inQueue queue: [MusicTrack]? = nil, resumeSavedPosition: Bool = false) {
        if currentMode != .music {
            switchToMusicMode()
        }
        // Defensive isolation check: Music Mode must NEVER have an active video engine
        videoEngine.teardownImmediately()
        isVideoPlayerPresented = false

        let startAt = resumeSavedPosition
            ? profileStore.savedMusicPosition(trackID: track.id, for: accountManager.activeProfile.id)
            : 0
        musicEngine.play(track: track, inQueue: queue, startPosition: startAt)
    }

    /// Cleanly isolates playback when switching between Primary, Secondary, and Guest profiles.
    public func switchAccount(to newProfile: AccountProfile) {
        guard newProfile.id != accountManager.activeProfile.id else { return }

        videoEngine.teardownImmediately()
        musicEngine.teardownImmediately()
        isVideoPlayerPresented = false
        savedVideoBeforeMusicSwitch = nil
        restoredVideoBannerMessage = nil

        accountManager.switchProfile(to: newProfile)
    }

    public func dismissRestoredBanner() {
        restoredVideoBannerMessage = nil
    }

    /// Diagnostic invariant helper verified by automated tests.
    public var hasSimultaneousPlayback: Bool {
        videoEngine.isPlaying && musicEngine.isPlaying
    }
}
