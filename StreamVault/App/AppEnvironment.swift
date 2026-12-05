import Foundation
import SwiftData
import SwiftUI

/// Central dependency container injected across REy. via SwiftUI `.environment(...)`.
/// Owns independent per-mode NavigationPaths and ModeSearchStates so returning from
/// playback or switching modes never loses search results, scroll context, or navigation history.
@MainActor
@Observable
public final class AppEnvironment {
    public let themeManager: ThemeManager
    public let settings: GlobalSettingsStore
    public let networkMonitor: NetworkMonitor
    public let profileStore: ProfileDataStore
    public let accountManager: AccountManager
    public let catalog: MediaCatalogRepository
    public let playback: PlaybackIsolationCoordinator

    /// Independent native NavigationStack paths per mode (enables interactive iOS left-edge swipe back).
    public var videoPath: [ModeRoute] = []
    public var musicPath: [ModeRoute] = []
    public var saavanPath: [ModeRoute] = []

    /// Independent persistent Search state per mode (preserves query, results, filters, sort, and scroll).
    public let videoSearchState = ModeSearchState(mode: .video)
    public let musicSearchState = ModeSearchState(mode: .music)
    public let saavanSearchState = ModeSearchState(mode: .saavan)

    public var isProfilePresented: Bool = false

    public init(inMemory: Bool = false) {
        let theme = ThemeManager()
        let settingsStore = GlobalSettingsStore()
        let network = NetworkMonitor()
        let container: ModelContainer
        do {
            container = try StreamVaultSchema.makeContainer(inMemory: inMemory)
        } catch {
            container = try! StreamVaultSchema.makeContainer(inMemory: true)
        }
        let store = ProfileDataStore(container: container)
        let accounts = AccountManager(settings: settingsStore)
        let repo = MediaCatalogRepository(settings: settingsStore)
        let coordinator = PlaybackIsolationCoordinator(
            settings: settingsStore,
            profileStore: store,
            accountManager: accounts,
            networkMonitor: network
        )

        self.themeManager = theme
        self.settings = settingsStore
        self.networkMonitor = network
        self.profileStore = store
        self.accountManager = accounts
        self.catalog = repo
        self.playback = coordinator

        // Wire Video Mode Auto Play ON/OFF next-video provider
        coordinator.nextVideoProvider = { [weak repo] finished in
            repo?.nextVideo(after: finished)
        }

        seedStarterSubscriptionsIfNeeded(for: accounts.activeProfile.id)
        restoreSavedPlaybackStateOnLaunch()
    }

    public func searchState(for mode: AppMode) -> ModeSearchState {
        switch mode {
        case .video: return videoSearchState
        case .music: return musicSearchState
        case .saavan: return saavanSearchState
        }
    }

    public func pushRoute(_ route: ModeRoute, in mode: AppMode? = nil) {
        let target = mode ?? playback.currentMode
        switch target {
        case .video:
            if videoPath.last != route { videoPath.append(route) }
        case .music:
            if musicPath.last != route { musicPath.append(route) }
        case .saavan:
            if saavanPath.last != route { saavanPath.append(route) }
        }
    }

    public func openSearch(in mode: AppMode? = nil) {
        pushRoute(.search, in: mode)
    }

    public func openChannel(_ channel: ChannelItem, in mode: AppMode? = nil) {
        pushRoute(.channel(channel), in: mode)
    }

    public func openAlbum(_ album: MusicAlbum, in mode: AppMode? = nil) {
        pushRoute(.album(album), in: mode)
    }

    public func openPlaylist(_ playlist: MediaPlaylist, in mode: AppMode? = nil) {
        pushRoute(.playlist(playlist), in: mode)
    }

    /// Restores the active profile's last saved playback item & timestamp after app termination
    /// or force-quit (paused and ready to resume without starting duplicate playback sessions).
    public func restoreSavedPlaybackStateOnLaunch() {
        let profileID = accountManager.activeProfile.id
        let privacy = profileStore.privacyState(for: profileID)

        switch playback.currentMode {
        case .video:
            if let lastID = privacy.lastWatchedVideoID,
               let record = profileStore.fetchWatchHistory(for: profileID).first(where: { $0.videoID == lastID }) {
                let video = catalog.video(byID: lastID) ?? VideoItem(
                    id: record.videoID,
                    title: record.title,
                    channelID: record.channelID,
                    channelName: record.channelName,
                    thumbnailURL: URL(string: record.thumbnailURLString) ?? URL(string: "https://picsum.photos/320/180")!,
                    durationSeconds: record.durationSeconds,
                    viewCountText: "Saved Session",
                    publishedAt: record.watchedAt,
                    descriptionText: "",
                    category: VideoCategory(rawValue: record.categoryRawValue) ?? .trending,
                    sourceKind: VideoSourceKind(rawValue: record.sourceKindRawValue) ?? .nativeAuthorisedHLS,
                    masterStreamURL: record.masterStreamURLString.flatMap(URL.init(string:)),
                    youTubeVideoID: record.youTubeVideoID
                )
                playback.videoEngine.load(video: video, startPosition: privacy.lastWatchedPositionSeconds, autoPlay: false)
            }
        case .music:
            if let lastID = privacy.lastPlayedMusicTrackID,
               !lastID.hasPrefix("saavan_"),
               let record = profileStore.fetchMusicHistory(for: profileID).first(where: { $0.trackID == lastID }),
               let artURL = URL(string: record.artworkURLString),
               let streamURL = URL(string: record.audioStreamURLString) {
                let track = catalog.track(byID: lastID) ?? MusicTrack(
                    id: record.trackID,
                    title: record.title,
                    artistName: record.artistName,
                    artistID: record.artistID,
                    albumTitle: record.albumTitle,
                    albumID: record.albumID,
                    artworkURL: artURL,
                    audioStreamURL: streamURL,
                    durationSeconds: record.durationSeconds,
                    genre: MusicCategory(rawValue: record.genreRawValue) ?? .trending,
                    releaseYear: record.releaseYear,
                    lyrics: record.lyrics
                )
                playback.musicEngine.restorePausedTrack(
                    track,
                    inQueue: catalog.allKnownTracks,
                    position: privacy.lastPlayedMusicPositionSeconds
                )
            }
        case .saavan:
            if let lastID = privacy.lastPlayedMusicTrackID,
               lastID.hasPrefix("saavan_"),
               let record = profileStore.fetchMusicHistory(for: profileID).first(where: { $0.trackID == lastID }),
               let artURL = URL(string: record.artworkURLString),
               let streamURL = URL(string: record.audioStreamURLString) {
                let track = MusicTrack(
                    id: record.trackID,
                    title: record.title,
                    artistName: record.artistName,
                    artistID: record.artistID,
                    albumTitle: record.albumTitle,
                    albumID: record.albumID,
                    artworkURL: artURL,
                    audioStreamURL: streamURL,
                    durationSeconds: record.durationSeconds,
                    genre: .trending,
                    releaseYear: record.releaseYear,
                    lyrics: record.lyrics,
                    sourceAttribution: "साVAN"
                )
                playback.saavanEngine.restorePausedTrack(
                    track,
                    inQueue: [track],
                    position: privacy.lastPlayedMusicPositionSeconds
                )
            }
        }
    }

    public func seedStarterSubscriptionsIfNeeded(for profileID: String) {
        // Only seed starter Music Mode channels if empty; Video Mode never seeds hardcoded sample channels.
        let starterMusicChannels = Array(MediaCatalogRepository.builtInMusicChannels.prefix(2))
        if profileStore.fetchSubscriptions(for: profileID, musicOnly: true).isEmpty {
            profileStore.ensureDefaultSubscriptionsIfEmpty(for: profileID, defaults: starterMusicChannels)
        }
    }

    public func switchProfile(to profile: AccountProfile) {
        playback.switchAccount(to: profile)
        seedStarterSubscriptionsIfNeeded(for: profile.id)
        Task {
            let token = await accountManager.validAccessToken(for: profile)
            await catalog.loadVideoHomeIfNeeded(
                accessToken: token,
                profileID: profile.id,
                profileStore: profileStore,
                force: true
            )
        }
    }

    public func bootstrapActiveModeData() async {
        let profile = accountManager.activeProfile
        let token = await accountManager.validAccessToken(for: profile)
        switch playback.currentMode {
        case .video:
            await catalog.loadVideoHomeIfNeeded(
                accessToken: token,
                profileID: profile.id,
                profileStore: profileStore
            )
        case .music:
            await catalog.loadMusicHomeIfNeeded(accessToken: token)
        case .saavan:
            await catalog.loadSaavanHomeIfNeeded()
        }
    }
}
