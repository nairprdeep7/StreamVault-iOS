import XCTest
@testable import StreamVault

final class VideoQualityEngineTests: XCTestCase {
    private let sampleManifest = """
    #EXTM3U
    #EXT-X-STREAM-INF:BANDWIDTH=400000,RESOLUTION=426x240,CODECS="avc1.42c01e"
    240p/index.m3u8
    #EXT-X-STREAM-INF:BANDWIDTH=1800000,RESOLUTION=854x480,CODECS="avc1.4d401f"
    480p/index.m3u8
    #EXT-X-STREAM-INF:BANDWIDTH=4200000,RESOLUTION=1280x720,CODECS="avc1.64001f"
    720p/index.m3u8
    #EXT-X-STREAM-INF:BANDWIDTH=8000000,RESOLUTION=1920x1080,CODECS="avc1.640028"
    1080p/index.m3u8
    #EXT-X-STREAM-INF:BANDWIDTH=75000000,RESOLUTION=7680x4320,CODECS="hvc1.2.4.L180"
    8k/index.m3u8
    """

    func testParserOnlyExposesGenuineSourceResolutions() {
        let baseURL = URL(string: "https://cdn.example.com/video/master.m3u8")!
        let variants = VideoQualityEngine.parseHLSMasterManifest(sampleManifest, baseURL: baseURL)

        XCTAssertEqual(variants.map(\.resolution), [.p240, .p480, .p720, .p1080, .p4320])
        XCTAssertFalse(variants.contains(where: { $0.resolution == .p2160 }), "Must never fabricate unlisted 4K variant")
    }

    func testAutoModeNeverForces8KOnSlowOrConstrainedNetwork() {
        let baseURL = URL(string: "https://cdn.example.com/video/master.m3u8")!
        let variants = VideoQualityEngine.parseHLSMasterManifest(sampleManifest, baseURL: baseURL)

        let slowChoice = VideoQualityEngine.selectOptimalVariant(
            preference: .autoHighestSuitable,
            availableVariants: variants,
            networkTier: .constrained,
            observedBitrateBps: 1_500_000,
            recentStallCount: 1,
            allowCellularHighQuality: false
        )

        XCTAssertNotNil(slowChoice)
        XCTAssertLessThanOrEqual(slowChoice!.resolution, .p480)
        XCTAssertNotEqual(slowChoice?.resolution, .p4320)
    }

    func testAutoModeAdaptsUpwardOnFastWiFi() {
        let baseURL = URL(string: "https://cdn.example.com/video/master.m3u8")!
        let variants = VideoQualityEngine.parseHLSMasterManifest(sampleManifest, baseURL: baseURL)

        let wifiChoice = VideoQualityEngine.selectOptimalVariant(
            preference: .autoHighestSuitable,
            availableVariants: variants,
            networkTier: .wifi,
            observedBitrateBps: 25_000_000,
            recentStallCount: 0,
            allowCellularHighQuality: false
        )

        XCTAssertEqual(wifiChoice?.resolution, .p1080)
    }

    func testAudiusFullLengthTrackDecodingProducesStreamURLWithout30SecondCap() throws {
        let json = """
        {
          "data": [
            {
              "id": "abc123",
              "title": "Midnight Velocity",
              "duration": 264,
              "genre": "Electronic",
              "release_date": "2026-04-01",
              "is_unlisted": false,
              "is_available": true,
              "artwork": { "1000x1000": "https://cdn.example.com/art1000.jpg" },
              "user": { "id": "u1", "name": "Nova Synth", "handle": "novasynth" }
            }
          ]
        }
        """.data(using: .utf8)!

        let tracks = try AuthorisedMusicAPIClient.decodeAudiusTracks(from: json)
        XCTAssertEqual(tracks.count, 1)
        XCTAssertEqual(tracks[0].title, "Midnight Velocity")
        XCTAssertEqual(tracks[0].durationSeconds, 264)
        XCTAssertTrue(tracks[0].audioStreamURL.absoluteString.contains("/tracks/abc123/stream?app_name=StreamVault"))
        XCTAssertTrue(tracks[0].allowsBackgroundPlayback)
    }

    func testAudioQualityBitratesAndBufferDurations() {
        XCTAssertEqual(AudioQualityPreference.autoAdaptive.preferredPeakBitRateBps, 0)
        XCTAssertEqual(AudioQualityPreference.high320.preferredPeakBitRateBps, 320_000)
        XCTAssertEqual(AudioQualityPreference.standard160.preferredPeakBitRateBps, 160_000)
        XCTAssertEqual(AudioQualityPreference.dataSaver96.preferredPeakBitRateBps, 96_000)
    }
}
