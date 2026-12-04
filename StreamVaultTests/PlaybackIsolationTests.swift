import XCTest
@testable import StreamVault

@MainActor
final class PlaybackIsolationTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suiteName: String!

    override func setUp() {
        super.setUp()
        suiteName = "org.streamvault.tests.isolation.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    func testSwitchingVideoToMusicStopsVideoImmediatelyAndNeverPlaysSimultaneously() throws {
        let container = try StreamVaultSchema.makeContainer(inMemory: true)
        let store = ProfileDataStore(container: container)
        let settings = GlobalSettingsStore(defaults: defaults)
        let accounts = AccountManager(defaults: defaults, settings: settings)
        let network = NetworkMonitor()
        let coordinator = PlaybackIsolationCoordinator(
            settings: settings,
            profileStore: store,
            accountManager: accounts,
            networkMonitor: network
        )

        let sampleVideo = MediaCatalogRepository.openMediaVideos[0]
        coordinator.playVideo(sampleVideo, fromSavedPosition: false)
        XCTAssertEqual(coordinator.currentMode, .video)
        XCTAssertNotNil(coordinator.videoEngine.currentVideo)
        XCTAssertFalse(coordinator.hasSimultaneousPlayback)

        // Switch to Music Mode
        coordinator.switchToMusicMode()

        XCTAssertEqual(coordinator.currentMode, .music)
        XCTAssertEqual(settings.lastActiveMode, .music)
        XCTAssertNil(coordinator.videoEngine.currentVideo, "Video session must be released in Music Mode")
        XCTAssertFalse(coordinator.videoEngine.isPlaying)
        XCTAssertFalse(coordinator.isVideoPlayerPresented)
        XCTAssertNil(coordinator.musicEngine.currentTrack, "Must NOT automatically continue previous video audio")
        XCTAssertFalse(coordinator.hasSimultaneousPlayback)
    }

    func testSwitchingMusicToVideoStopsMusicAndRestoresSavedVideoPosition() throws {
        let container = try StreamVaultSchema.makeContainer(inMemory: true)
        let store = ProfileDataStore(container: container)
        let settings = GlobalSettingsStore(defaults: defaults)
        let accounts = AccountManager(defaults: defaults, settings: settings)
        let network = NetworkMonitor()
        let coordinator = PlaybackIsolationCoordinator(
            settings: settings,
            profileStore: store,
            accountManager: accounts,
            networkMonitor: network
        )

        let sampleVideo = MediaCatalogRepository.openMediaVideos[0]
        let sampleTrack = MediaCatalogRepository.openLicenseTracks[0]

        // Start video, simulate progress, switch to Music Mode, start audio
        coordinator.playVideo(sampleVideo, fromSavedPosition: false)
        coordinator.videoEngine.seek(to: 145)
        coordinator.switchToMusicMode()
        coordinator.playMusic(track: sampleTrack, inQueue: [sampleTrack])

        XCTAssertEqual(coordinator.currentMode, .music)
        XCTAssertNotNil(coordinator.musicEngine.currentTrack)
        XCTAssertFalse(coordinator.videoEngine.isPlaying)

        // Switch back to Video Mode
        coordinator.switchToVideoMode()

        XCTAssertEqual(coordinator.currentMode, .video)
        XCTAssertEqual(settings.lastActiveMode, .video)
        XCTAssertFalse(coordinator.musicEngine.isPlaying, "Music playback must stop immediately on Video Mode return")
        XCTAssertEqual(coordinator.videoEngine.currentVideo?.id, sampleVideo.id)
        XCTAssertEqual(coordinator.savedVideoBeforeModeSwitch?.video.id, sampleVideo.id)
        XCTAssertFalse(coordinator.hasSimultaneousPlayback)
    }

    func testSelectedModePersistsAcrossRestart() throws {
        let settings1 = GlobalSettingsStore(defaults: defaults)
        settings1.lastActiveMode = .music

        let settings2 = GlobalSettingsStore(defaults: defaults)
        XCTAssertEqual(settings2.lastActiveMode, .music)
    }

    func testPictureInPictureIsStrictlyDisabled() {
        let settings = GlobalSettingsStore(defaults: defaults)
        let network = NetworkMonitor()
        let videoEngine = VideoPlayerEngine(settings: settings, networkMonitor: network)

        XCTAssertFalse(videoEngine.isPictureInPictureSupported, "Picture-in-Picture must never activate")
    }

    func testAuthorisedVideoDetachesSurfaceForBackgroundAudioAndReattachesWithoutRestart() {
        let settings = GlobalSettingsStore(defaults: defaults)
        let network = NetworkMonitor()
        let videoEngine = VideoPlayerEngine(settings: settings, networkMonitor: network)

        let hlsVideo = MediaCatalogRepository.openMediaVideos[0]
        videoEngine.load(video: hlsVideo, startPosition: 95, autoPlay: true)

        videoEngine.handleEnterBackground()
        XCTAssertTrue(videoEngine.isVideoSurfaceDetachedForBackground)
        XCTAssertEqual(videoEngine.currentVideo?.id, hlsVideo.id)
        XCTAssertNil(videoEngine.backgroundComplianceNotice)

        videoEngine.handleEnterForeground()
        XCTAssertFalse(videoEngine.isVideoSurfaceDetachedForBackground)
        XCTAssertEqual(videoEngine.currentVideo?.id, hlsVideo.id)
    }

    func testYouTubeVideoPausesGracefullyInBackgroundWithComplianceNotice() {
        let settings = GlobalSettingsStore(defaults: defaults)
        let network = NetworkMonitor()
        let videoEngine = VideoPlayerEngine(settings: settings, networkMonitor: network)

        let ytVideo = VideoItem(
            id: "yt_sample123",
            title: "Sample YouTube Video",
            channelID: "ch_yt",
            channelName: "Creator",
            thumbnailURL: URL(string: "https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg")!,
            durationSeconds: 300,
            viewCountText: "1M views",
            publishedAt: .now,
            descriptionText: "Official YouTube video",
            category: .technology,
            sourceKind: .youTubeOfficialEmbed,
            masterStreamURL: nil,
            youTubeVideoID: "dQw4w9WgXcQ"
        )

        videoEngine.load(video: ytVideo, startPosition: 42, autoPlay: true)
        XCTAssertTrue(videoEngine.isPlaying)

        videoEngine.handleEnterBackground()
        XCTAssertFalse(videoEngine.isPlaying, "YouTube embed must pause gracefully in background")
        XCTAssertNotNil(videoEngine.backgroundComplianceNotice)
        XCTAssertEqual(videoEngine.youTubePauseSignal, 1)
    }

    func testMusicRestorePausedTrackPreservesQueueAndPositionAfterColdLaunch() {
        let settings = GlobalSettingsStore(defaults: defaults)
        let musicEngine = MusicAudioEngine(settings: settings)
        let tracks = MediaCatalogRepository.openLicenseTracks

        musicEngine.restorePausedTrack(tracks[2], inQueue: tracks, position: 118)
        XCTAssertEqual(musicEngine.currentTrack?.id, tracks[2].id)
        XCTAssertEqual(musicEngine.currentTime, 118)
        XCTAssertEqual(musicEngine.queue.count, tracks.count)
        XCTAssertFalse(musicEngine.isPlaying)
    }

    func testThreeModeIsolationAndVisibilitySwitches() throws {
        let container = try StreamVaultSchema.makeContainer(inMemory: true)
        let store = ProfileDataStore(container: container)
        let settings = GlobalSettingsStore(defaults: defaults)
        let accounts = AccountManager(defaults: defaults, settings: settings)
        let network = NetworkMonitor()
        let coordinator = PlaybackIsolationCoordinator(
            settings: settings,
            profileStore: store,
            accountManager: accounts,
            networkMonitor: network
        )

        // All 3 modes enabled simultaneously by default
        XCTAssertEqual(settings.enabledModes, [.video, .music, .saavan])

        // Switch across Video -> Music -> साVAN and verify strict isolation
        let track = MediaCatalogRepository.openLicenseTracks[0]
        coordinator.playMusic(track: track, inQueue: [track])
        XCTAssertEqual(coordinator.currentMode, .music)

        coordinator.switchMode(to: .saavan)
        XCTAssertEqual(coordinator.currentMode, .saavan)
        XCTAssertFalse(coordinator.musicEngine.isPlaying)
        XCTAssertFalse(coordinator.videoEngine.isPlaying)
        XCTAssertFalse(coordinator.hasSimultaneousPlayback)

        // Disabling current mode falls back cleanly; disabling final mode is prevented
        XCTAssertTrue(settings.setModeEnabled(.saavan, enabled: false))
        coordinator.enforceEnabledModeAfterVisibilityChange()
        XCTAssertEqual(coordinator.currentMode, .video)
        XCTAssertTrue(settings.setModeEnabled(.music, enabled: false))
        XCTAssertFalse(settings.setModeEnabled(.video, enabled: false), "At least one mode must remain enabled")
    }

    func testVideoAutoPlayPreferencePersists() {
        let settings1 = GlobalSettingsStore(defaults: defaults)
        XCTAssertTrue(settings1.videoAutoPlayNext)
        settings1.videoAutoPlayNext = false

        let settings2 = GlobalSettingsStore(defaults: defaults)
        XCTAssertFalse(settings2.videoAutoPlayNext)
    }

    func testSaavanAPIDecodingMatchesShnwazdevSchema() throws {
        let json = """
        {
          "success": true,
          "data": {
            "total": 1,
            "start": 0,
            "results": [
              {
                "id": "csaAEio2",
                "name": "Kesariya &amp; More",
                "year": "2022",
                "duration": 268,
                "language": "hindi",
                "hasLyrics": true,
                "album": { "id": "alb99", "name": "Brahmastra" },
                "artists": { "primary": [ { "id": "art1", "name": "Arijit Singh" } ] },
                "image": [ { "quality": "500x500", "url": "https://cdn.example.com/500.jpg" } ],
                "downloadUrl": [
                  { "quality": "96kbps", "url": "https://cdn.example.com/96.mp4" },
                  { "quality": "320kbps", "url": "https://cdn.example.com/320.mp4" }
                ]
              }
            ]
          }
        }
        """.data(using: .utf8)!

        let highTracks = try SaavanAPIClient.decodePagedSongs(from: json, quality: .high320)
        XCTAssertEqual(highTracks.count, 1)
        XCTAssertEqual(highTracks[0].title, "Kesariya & More")
        XCTAssertEqual(highTracks[0].artistName, "Arijit Singh")
        XCTAssertEqual(highTracks[0].audioStreamURL.absoluteString, "https://cdn.example.com/320.mp4")

        let saverTracks = try SaavanAPIClient.decodePagedSongs(from: json, quality: .dataSaver96)
        XCTAssertEqual(saverTracks[0].audioStreamURL.absoluteString, "https://cdn.example.com/96.mp4")
    }
}
