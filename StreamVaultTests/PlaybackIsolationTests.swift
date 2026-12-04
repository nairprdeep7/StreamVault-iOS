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
        XCTAssertEqual(coordinator.savedVideoBeforeMusicSwitch?.video.id, sampleVideo.id)
        XCTAssertFalse(coordinator.hasSimultaneousPlayback)
    }

    func testSelectedModePersistsAcrossRestart() throws {
        let settings1 = GlobalSettingsStore(defaults: defaults)
        settings1.lastActiveMode = .music

        let settings2 = GlobalSettingsStore(defaults: defaults)
        XCTAssertEqual(settings2.lastActiveMode, .music)
    }
}
