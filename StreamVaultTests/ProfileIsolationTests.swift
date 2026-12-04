import XCTest
@testable import StreamVault

@MainActor
final class ProfileIsolationTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suiteName: String!

    override func setUp() {
        super.setUp()
        suiteName = "org.streamvault.tests.profiles.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    func testDefaultProfileIsPrimaryAndAllThreeProfilesExist() {
        let settings = GlobalSettingsStore(defaults: defaults)
        let manager = AccountManager(defaults: defaults, settings: settings)

        XCTAssertEqual(manager.profiles.count, 3)
        XCTAssertEqual(manager.activeProfile.email, "deeptrax50213@gmail.com")
        XCTAssertEqual(manager.profiles[1].email, "deeptrax7@gmail.com")
        XCTAssertTrue(manager.profiles[2].isGuest)
    }

    func testHistoriesAreStrictlyIsolatedAcrossPrimarySecondaryAndGuest() throws {
        let container = try StreamVaultSchema.makeContainer(inMemory: true)
        let store = ProfileDataStore(container: container)

        let v1 = MediaCatalogRepository.openMediaVideos[0]
        let v2 = MediaCatalogRepository.openMediaVideos[1]
        let t1 = MediaCatalogRepository.openLicenseTracks[0]

        let p1 = AccountProfile.primary.id
        let p2 = AccountProfile.secondary.id
        let guest = AccountProfile.guest.id

        store.recordVideoWatch(video: v1, positionSeconds: 120, for: p1)
        store.recordVideoWatch(video: v2, positionSeconds: 45, for: p2)
        store.recordMusicPlay(track: t1, positionSeconds: 88, for: guest)
        store.recordSearchQuery("swiftui", mode: .video, for: p1)
        store.recordSearchQuery("jazz", mode: .music, for: p2)

        XCTAssertEqual(store.fetchWatchHistory(for: p1).map(\.videoID), [v1.id])
        XCTAssertEqual(store.fetchWatchHistory(for: p2).map(\.videoID), [v2.id])
        XCTAssertTrue(store.fetchWatchHistory(for: guest).isEmpty)

        XCTAssertEqual(store.fetchMusicHistory(for: guest).map(\.trackID), [t1.id])
        XCTAssertTrue(store.fetchMusicHistory(for: p1).isEmpty)

        // Deleting Profile 1 history must NEVER delete Profile 2 or Guest data
        store.clearWatchHistory(for: p1)
        XCTAssertTrue(store.fetchWatchHistory(for: p1).isEmpty)
        XCTAssertEqual(store.fetchWatchHistory(for: p2).map(\.videoID), [v2.id])
        XCTAssertEqual(store.fetchMusicHistory(for: guest).map(\.trackID), [t1.id])
    }

    func testVideoQualityPreferenceIsSharedGloballyAcrossAllProfiles() {
        let settings = GlobalSettingsStore(defaults: defaults)
        let manager = AccountManager(defaults: defaults, settings: settings)

        // Default is Auto — Highest Suitable Quality
        XCTAssertEqual(settings.sharedVideoQuality, .autoHighestSuitable)

        // Change while on Primary profile
        settings.sharedVideoQuality = .manual(.p1080)

        // Switch to Secondary & Guest — shared quality preference remains 1080p
        manager.switchProfile(to: .secondary)
        XCTAssertEqual(settings.sharedVideoQuality, .manual(.p1080))

        manager.switchProfile(to: .guest)
        XCTAssertEqual(settings.sharedVideoQuality, .manual(.p1080))
    }
}
