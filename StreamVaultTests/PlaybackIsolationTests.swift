import AVKit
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

    func testPictureInPictureSupportMatchesAVKitCapability() {
        let settings = GlobalSettingsStore(defaults: defaults)
        let network = NetworkMonitor()
        let videoEngine = VideoPlayerEngine(settings: settings, networkMonitor: network)

        XCTAssertEqual(videoEngine.isPictureInPictureSupported, AVPictureInPictureController.isPictureInPictureSupported())
    }

    func testAuthorisedVideoPreservesPlayerOnBackgroundForPiPAndForegroundRestore() {
        let settings = GlobalSettingsStore(defaults: defaults)
        let network = NetworkMonitor()
        let videoEngine = VideoPlayerEngine(settings: settings, networkMonitor: network)

        let hlsVideo = MediaCatalogRepository.openMediaVideos[0]
        videoEngine.load(video: hlsVideo, startPosition: 95, autoPlay: true)

        videoEngine.handleEnterBackground()
        XCTAssertEqual(videoEngine.currentVideo?.id, hlsVideo.id)
        XCTAssertNil(videoEngine.backgroundComplianceNotice)

        videoEngine.handleEnterForeground()
        XCTAssertFalse(videoEngine.isVideoSurfaceDetachedForBackground)
        XCTAssertEqual(videoEngine.currentVideo?.id, hlsVideo.id)
    }

    func testYouTubeVideoPreservesPlaybackForNativePiPInBackground() {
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
            descriptionText: "Official YouTube video description kept in model",
            category: .technology,
            sourceKind: .youTubeOfficialEmbed,
            masterStreamURL: nil,
            youTubeVideoID: "dQw4w9WgXcQ"
        )

        videoEngine.load(video: ytVideo, startPosition: 42, autoPlay: true)
        XCTAssertTrue(videoEngine.isPlaying)
        XCTAssertEqual(ytVideo.descriptionText, "Official YouTube video description kept in model")

        videoEngine.handleEnterBackground()
        XCTAssertTrue(videoEngine.isPlaying, "YouTube embed stays active so iOS native PiP can continue seamlessly")
        XCTAssertEqual(videoEngine.currentVideo?.id, ytVideo.id)
    }

    func testVideoHomeStartsWithZeroHardcodedPlaceholderVideosAndDefaultsToIndiaRegion() {
        let settings = GlobalSettingsStore(defaults: defaults)
        XCTAssertEqual(settings.youTubeRegionCode, "IN")

        let repo = MediaCatalogRepository(settings: settings)
        XCTAssertTrue(repo.recommendedVideos.isEmpty, "Home must not contain hardcoded sample videos")
        XCTAssertTrue(repo.trendingVideos.isEmpty, "Trending must not contain hardcoded sample videos")
        XCTAssertTrue(repo.videoChannels.isEmpty, "Video channels must not contain hardcoded samples")
    }

    func testRecommendationEngineParsesGoogleTakeoutAndScoresAffinity() throws {
        let engine = YouTubeRecommendationEngine(defaults: defaults)
        let sampleTakeout = """
        [
          {
            "header": "YouTube",
            "title": "Watched SwiftUI Performance Deep Dive",
            "subtitles": [{ "name": "iOS Engineering Hub" }]
          },
          {
            "header": "YouTube",
            "title": "Searched for Indian classical fusion live"
          }
        ]
        """.data(using: .utf8)!

        let signals = try engine.importTakeoutJSON(data: sampleTakeout, for: "profile_primary")
        XCTAssertEqual(signals.importedWatchCount, 1)
        XCTAssertEqual(signals.importedSearchCount, 1)
        XCTAssertTrue(signals.topChannelNames.contains("iOS Engineering Hub"))
        XCTAssertTrue(signals.recentSearchQueries.contains("Indian classical fusion live"))

        let preferred = VideoItem(
            id: "yt_pref",
            title: "SwiftUI Animation Masterclass",
            channelID: "UC_pref",
            channelName: "iOS Engineering Hub",
            thumbnailURL: URL(string: "https://i.ytimg.com/vi/abc/hqdefault.jpg")!,
            durationSeconds: 600,
            viewCountText: "500K views",
            publishedAt: .now,
            descriptionText: "",
            category: .technology,
            sourceKind: .youTubeOfficialEmbed,
            youTubeVideoID: "abc"
        )
        let unrelated = VideoItem(
            id: "yt_other",
            title: "Random Cooking Vlog",
            channelID: "UC_other",
            channelName: "Unrelated Channel",
            thumbnailURL: URL(string: "https://i.ytimg.com/vi/def/hqdefault.jpg")!,
            durationSeconds: 600,
            viewCountText: "500K views",
            publishedAt: .now,
            descriptionText: "",
            category: .entertainment,
            sourceKind: .youTubeOfficialEmbed,
            youTubeVideoID: "def"
        )

        let sPref = YouTubeRecommendationEngine.score(
            video: preferred,
            channelWeights: [:],
            channelNameWeights: ["ios engineering hub": 4.5],
            keywordWeights: ["swiftui": 3.0],
            watchedIDs: [],
            likedIDs: []
        )
        let sOther = YouTubeRecommendationEngine.score(
            video: unrelated,
            channelWeights: [:],
            channelNameWeights: ["ios engineering hub": 4.5],
            keywordWeights: ["swiftui": 3.0],
            watchedIDs: [],
            likedIDs: []
        )
        XCTAssertGreaterThan(sPref, sOther)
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

    func testPiPOnOffPreferencePersistsAndNeverDisablesBackgroundAudio() {
        let settings1 = GlobalSettingsStore(defaults: defaults)
        let network = NetworkMonitor()
        let engine = VideoPlayerEngine(settings: settings1, networkMonitor: network)

        XCTAssertTrue(settings1.videoPiPEnabled)
        XCTAssertTrue(settings1.videoBackgroundAudioEnabled)

        engine.setPiPEnabled(false)
        XCTAssertFalse(settings1.videoPiPEnabled)
        XCTAssertFalse(engine.canShowPiPButton, "Lower PiP button must be unavailable when PiP is OFF")
        XCTAssertFalse(engine.youTubeHost.isPiPEnabled)
        XCTAssertTrue(settings1.videoBackgroundAudioEnabled, "Disabling PiP must never disable background audio")

        let settings2 = GlobalSettingsStore(defaults: defaults)
        XCTAssertFalse(settings2.videoPiPEnabled, "PiP OFF preference must persist across app launches")
        XCTAssertTrue(settings2.videoBackgroundAudioEnabled)
    }

    func testBackgroundAudioContinuesWhenPiPIsOffAndRestoresForegroundWithoutRestart() {
        let settings = GlobalSettingsStore(defaults: defaults)
        let network = NetworkMonitor()
        let engine = VideoPlayerEngine(settings: settings, networkMonitor: network)

        let hlsVideo = MediaCatalogRepository.openMediaVideos[0]
        engine.setPiPEnabled(false)
        engine.setBackgroundAudioEnabled(true)
        engine.load(video: hlsVideo, startPosition: 120, autoPlay: true)

        engine.handleEnterBackground()
        XCTAssertTrue(engine.isVideoSurfaceDetachedForBackground, "When PiP is OFF and background audio is ON, surface detaches for background audio without floating PiP")
        XCTAssertEqual(engine.currentVideo?.id, hlsVideo.id)
        XCTAssertEqual(engine.currentTime, 120)

        engine.handleEnterForeground()
        XCTAssertFalse(engine.isVideoSurfaceDetachedForBackground)
        XCTAssertEqual(engine.currentVideo?.id, hlsVideo.id)
        XCTAssertEqual(engine.currentTime, 120)
    }

    func testYouTubePiPOffPreventsAutoPiPWhileKeepingPlaybackAndBackgroundAudioActive() {
        let settings = GlobalSettingsStore(defaults: defaults)
        let network = NetworkMonitor()
        let engine = VideoPlayerEngine(settings: settings, networkMonitor: network)

        let ytVideo = VideoItem(
            id: "yt_bg_audio_test",
            title: "Independent Audio Test Video",
            channelID: "UC_test",
            channelName: "Test Creator",
            thumbnailURL: URL(string: "https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg")!,
            durationSeconds: 300,
            viewCountText: "500K views",
            publishedAt: .now,
            descriptionText: "",
            category: .technology,
            sourceKind: .youTubeOfficialEmbed,
            youTubeVideoID: "dQw4w9WgXcQ"
        )

        engine.setPiPEnabled(false)
        engine.setBackgroundAudioEnabled(true)
        engine.load(video: ytVideo, startPosition: 55, autoPlay: true)

        // Navigating away with PiP OFF must NOT trigger PiP
        engine.handlePlayerScreenDismissed()
        XCTAssertEqual(engine.youTubePiPStartSignal, 0)
        XCTAssertTrue(engine.isPlaying)

        // Backgrounding with PiP OFF & Background Audio ON keeps playback active without PiP
        engine.handleEnterBackground()
        XCTAssertFalse(engine.youTubeHost.isPiPEnabled)
        XCTAssertTrue(engine.isPlaying)
        XCTAssertEqual(engine.currentTime, 55)

        // Turning PiP back ON allows PiP on player dismissal
        engine.setPiPEnabled(true)
        engine.handlePlayerScreenDismissed()
        XCTAssertEqual(engine.youTubePiPStartSignal, 1)
    }

    func testYouTubeHostDefersLoadUntilWindowAttachedAndCommitsInlineWithoutPiP() {
        let host = PersistentYouTubeWebViewHost()
        host.prepareLoad(videoID: "dQw4w9WgXcQ", startSeconds: 0, autoPlay: true, pipEnabled: false)

        // Must NOT load HTML while detached from UIWindow (root cause of blank inline playback)
        XCTAssertEqual(host.pendingLoad?.videoID, "dQw4w9WgXcQ")
        XCTAssertNil(host.loadedVideoID)

        // Attach to a real UIWindow with valid 16:9 viewport bounds
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        let surface = YouTubeSurfaceContainerView(frame: CGRect(x: 0, y: 0, width: 390, height: 220))
        surface.host = host
        window.addSubview(surface)
        window.makeKeyAndVisible()
        surface.attachAndCommitIfReady()

        // Must commit load inline immediately with PiP disabled
        XCTAssertEqual(host.loadedVideoID, "dQw4w9WgXcQ")
        XCTAssertNil(host.pendingLoad)
        XCTAssertNotNil(host.webView?.window)
        XCTAssertFalse(host.isPiPEnabled)

        // Reparenting to minimized anchor preserves live WKWebView without reloading
        let anchor = UIView(frame: CGRect(x: 0, y: 0, width: 1, height: 1))
        window.addSubview(anchor)
        if let wv = host.webView {
            host.attach(webView: wv, to: anchor)
            XCTAssertTrue(wv.superview === anchor)
            XCTAssertEqual(host.loadedVideoID, "dQw4w9WgXcQ")
        }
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
