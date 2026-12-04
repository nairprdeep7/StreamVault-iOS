import Foundation
import SwiftData

/// Central dependency container injected across StreamVault via SwiftUI `.environment(...)`.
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

    public var isSearchPresented: Bool = false
    public var isProfilePresented: Bool = false
    public var activeChannelSheet: ChannelItem?

    public init(inMemory: Bool = false) {
        let theme = ThemeManager()
        let settingsStore = GlobalSettingsStore()
        let network = NetworkMonitor()
        let container: ModelContainer
        do {
            container = try StreamVaultSchema.makeContainer(inMemory: inMemory)
        } catch {
            // Fallback to in-memory container if on-disk storage is full or unavailable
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

        // Seed starter subscriptions per profile only if that profile has zero subscriptions yet
        seedStarterSubscriptionsIfNeeded(for: accounts.activeProfile.id)
        restoreSavedPlaybackStateOnLaunch()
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
        }
    }

    public func seedStarterSubscriptionsIfNeeded(for profileID: String) {
        let starterChannels = Array(MediaCatalogRepository.builtInVideoChannels.prefix(3))
            + Array(MediaCatalogRepository.builtInMusicChannels.prefix(2))
        profileStore.ensureDefaultSubscriptionsIfEmpty(for: profileID, defaults: starterChannels)
    }

    public func switchProfile(to profile: AccountProfile) {
        playback.switchAccount(to: profile)
        seedStarterSubscriptionsIfNeeded(for: profile.id)
        Task {
            let token = await accountManager.validAccessToken(for: profile)
            await catalog.loadVideoHomeIfNeeded(accessToken: token, force: false)
        }
    }

    public func bootstrapActiveModeData() async {
        let token = await accountManager.validAccessToken(for: accountManager.activeProfile)
        switch playback.currentMode {
        case .video:
            await catalog.loadVideoHomeIfNeeded(accessToken: token)
        case .music:
            await catalog.loadMusicHomeIfNeeded(accessToken: token)
        }
    }
}
