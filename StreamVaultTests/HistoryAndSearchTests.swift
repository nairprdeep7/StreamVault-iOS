import XCTest
@testable import StreamVault

@MainActor
final class HistoryAndSearchTests: XCTestCase {
    func testPausedHistoryBlocksNewEntries() throws {
        let container = try StreamVaultSchema.makeContainer(inMemory: true)
        let store = ProfileDataStore(container: container)
        let pid = AccountProfile.primary.id
        let video = MediaCatalogRepository.openMediaVideos[0]

        store.setPauseWatchHistory(true, for: pid)
        store.recordVideoWatch(video: video, positionSeconds: 60, for: pid)

        XCTAssertTrue(store.fetchWatchHistory(for: pid).isEmpty)

        store.setPauseWatchHistory(false, for: pid)
        store.recordVideoWatch(video: video, positionSeconds: 65, for: pid)
        XCTAssertEqual(store.fetchWatchHistory(for: pid).count, 1)
    }

    func testShortsFilterRejectsYouTubeShorts() {
        XCTAssertTrue(VideoItem.isYouTubeShort(title: "Cool Trick #Shorts", description: "", durationSeconds: 45))
        XCTAssertTrue(VideoItem.isYouTubeShort(title: "Quick clip", description: "Check #short", durationSeconds: 30))
        XCTAssertFalse(VideoItem.isYouTubeShort(title: "Full Documentary", description: "Feature length film", durationSeconds: 1200))
    }

    func testISO8601DurationParsing() {
        XCTAssertEqual(YouTubeDataAPIClient.parseISO8601Duration("PT1H2M30S"), 3750)
        XCTAssertEqual(YouTubeDataAPIClient.parseISO8601Duration("PT5M12S"), 312)
        XCTAssertEqual(YouTubeDataAPIClient.parseISO8601Duration("PT45S"), 45)
    }

    func testBottomNavigationContainsExactlyFourTabsWithoutProfile() {
        XCTAssertEqual(AppTab.allCases, [.home, .explore, .subscriptions, .library])
        XCTAssertEqual(AppTab.allCases.count, 4)
    }
}
