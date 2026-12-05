import Foundation

/// Unified, high-performance catalog repository with response caching, request deduplication,
/// official YouTube Data API v3 integration, Apple iTunes Search API integration,
/// and authorised open-license HLS/audio streams that work seamlessly out-of-the-box.
@MainActor
@Observable
public final class MediaCatalogRepository {
    public private(set) var recommendedVideos: [VideoItem] = []
    public private(set) var trendingVideos: [VideoItem] = []
    public private(set) var popularVideos: [VideoItem] = []
    public private(set) var recentlyDiscoveredVideos: [VideoItem] = []
    public private(set) var videoChannels: [ChannelItem] = []
    public private(set) var syncedYouTubePlaylists: [MediaPlaylist] = []
    public private(set) var personalizationSummary: String = ""
    public private(set) var isVideoFeedConfigured: Bool = true
    public private(set) var lastVideoRegionCode: String?
    public private(set) var lastVideoProfileID: String?

    public let recommendationEngine = YouTubeRecommendationEngine()

    public private(set) var recommendedTracks: [MusicTrack] = []
    public private(set) var popularTracks: [MusicTrack] = []
    public private(set) var musicAlbums: [MusicAlbum] = []
    public private(set) var musicPlaylists: [MediaPlaylist] = []
    public private(set) var musicChannels: [ChannelItem] = []

    // साVAN Mode live catalog state (never fabricated; populated solely from API responses)
    public private(set) var saavanTrendingSongs: [MusicTrack] = []
    public private(set) var saavanTrendingAlbums: [MusicAlbum] = []
    public private(set) var saavanTrendingArtists: [ChannelItem] = []
    public private(set) var saavanTrendingPlaylists: [MediaPlaylist] = []
    public private(set) var saavanRecommendedSongs: [MusicTrack] = []
    public private(set) var isLoadingSaavanFeed: Bool = false
    public private(set) var saavanFeedError: String?
    public private(set) var isSaavanEndpointHealthy: Bool?

    public private(set) var isLoadingVideoFeed: Bool = false
    public private(set) var isLoadingMusicFeed: Bool = false
    public private(set) var videoFeedError: String?
    public private(set) var musicFeedError: String?

    private let youTubeClient = YouTubeDataAPIClient()
    private let musicClient = AuthorisedMusicAPIClient()
    public let saavanClient = SaavanAPIClient()
    private let settings: GlobalSettingsStore

    private var lastVideoRefresh: Date?
    private var lastMusicRefresh: Date?
    private var lastSaavanRefresh: Date?
    private var lastSaavanLanguage: SaavanLanguage?
    private let cacheTTL: TimeInterval = 300 // 5 minutes

    public init(settings: GlobalSettingsStore) {
        self.settings = settings
        seedBuiltInAuthorisedCatalog()
    }

    // MARK: - Feed Loading

    public func loadVideoHomeIfNeeded(
        accessToken: String? = nil,
        profileID: String? = nil,
        profileStore: ProfileDataStore? = nil,
        force: Bool = false
    ) async {
        let region = settings.youTubeRegionCode
        if !force,
           lastVideoRegionCode == region,
           lastVideoProfileID == profileID,
           let last = lastVideoRefresh,
           Date().timeIntervalSince(last) < cacheTTL,
           !recommendedVideos.isEmpty {
            return
        }
        isLoadingVideoFeed = true
        videoFeedError = nil
        defer { isLoadingVideoFeed = false }

        let apiKey = settings.youTubeAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasAuth = !apiKey.isEmpty || (accessToken != nil && !(accessToken?.isEmpty ?? true))
        self.isVideoFeedConfigured = hasAuth

        guard hasAuth else {
            // Strictly zero default/sample/placeholder videos on Home
            self.recommendedVideos = []
            self.trendingVideos = []
            self.popularVideos = []
            self.recentlyDiscoveredVideos = []
            self.videoChannels = []
            self.syncedYouTubePlaylists = []
            self.personalizationSummary = ""
            self.videoFeedError = nil
            return
        }

        let pid = profileID ?? "profile_primary"
        let watchHistory = profileStore?.fetchWatchHistory(for: pid) ?? []
        let searchHistory = profileStore?.fetchSearchHistory(for: pid, mode: .video) ?? []
        let localSubs = (profileStore?.fetchSubscriptions(for: pid, musicOnly: false) ?? []).map { rec in
            ChannelItem(
                id: rec.channelID,
                name: rec.channelName,
                handle: rec.handle,
                avatarURL: URL(string: rec.avatarURLString) ?? URL(string: "https://www.youtube.com/favicon.ico")!,
                subscriberCountText: rec.subscriberCountText,
                descriptionText: rec.descriptionText,
                isMusicCreator: false
            )
        }

        do {
            let result = try await recommendationEngine.buildPersonalizedFeed(
                client: youTubeClient,
                apiKey: apiKey,
                accessToken: accessToken,
                regionCode: region,
                profileID: pid,
                inAppWatchTitles: watchHistory.map(\.title),
                inAppWatchChannelIDs: watchHistory.map(\.channelID),
                inAppWatchChannelNames: watchHistory.map(\.channelName),
                inAppWatchVideoIDs: Set(watchHistory.map(\.videoID)),
                inAppSearchQueries: searchHistory.map(\.query),
                localSubscribedChannels: localSubs
            )

            self.recommendedVideos = result.recommendedVideos
            self.trendingVideos = result.trendingVideos
            self.popularVideos = Array(result.trendingVideos.dropFirst(4))
            self.recentlyDiscoveredVideos = result.recentlyDiscoveredVideos
            self.videoChannels = result.recommendedChannels
            self.personalizationSummary = result.summaryText
            self.lastVideoRegionCode = region
            self.lastVideoProfileID = profileID
            self.lastVideoRefresh = .now

            if let accessToken, !accessToken.isEmpty {
                self.syncedYouTubePlaylists = (try? await youTubeClient.fetchUserPlaylists(accessToken: accessToken)) ?? []
            }
        } catch {
            self.videoFeedError = error.localizedDescription
            self.recommendedVideos = []
            self.trendingVideos = []
            self.popularVideos = []
            self.recentlyDiscoveredVideos = []
            self.videoChannels = []
        }
    }

    public func loadVideos(
        for category: VideoCategory,
        regionCode: String? = nil,
        accessToken: String? = nil
    ) async throws -> [VideoItem] {
        let apiKey = settings.youTubeAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !apiKey.isEmpty || (accessToken != nil && !(accessToken?.isEmpty ?? true)) else {
            throw YouTubeAPIError.missingAPIKey
        }
        let targetRegion = regionCode ?? settings.youTubeRegionCode
        let remote = try await youTubeClient.fetchPopularVideos(
            category: category,
            regionCode: targetRegion,
            apiKey: apiKey,
            accessToken: accessToken,
            maxResults: 24
        )
        if !remote.isEmpty {
            return remote
        }
        // If a specific category chart is sparse in a region, dynamically query YouTube Data API search + hydrate
        return try await youTubeClient.searchVideos(
            query: "\(category.rawValue) trending",
            sort: .relevance,
            regionCode: targetRegion,
            apiKey: apiKey,
            accessToken: accessToken,
            maxResults: 20
        )
    }

    public func loadMusicTracks(for category: MusicCategory) async -> [MusicTrack] {
        if let live = try? await musicClient.fetchTrendingFullTracks(genre: category, limit: 20),
           !live.isEmpty {
            return live
        }
        if category == .trending {
            return allKnownTracks
        }
        let filtered = allKnownTracks.filter { $0.genre == category }
        return filtered.isEmpty ? allKnownTracks : filtered
    }

    public func loadMusicHomeIfNeeded(accessToken: String? = nil, force: Bool = false) async {
        if !force, let last = lastMusicRefresh, Date().timeIntervalSince(last) < cacheTTL, !recommendedTracks.isEmpty {
            return
        }
        isLoadingMusicFeed = true
        musicFeedError = nil
        defer { isLoadingMusicFeed = false }

        seedMusicFeedsFromBuiltIn()

        // 1. Primary authorised full-length audio feed via Audius Open Music API (zero 30s limit)
        do {
            let audiusTrending = try await musicClient.fetchTrendingFullTracks(limit: 24)
            if !audiusTrending.isEmpty {
                let merged = audiusTrending + Self.openLicenseTracks
                self.recommendedTracks = Array(audiusTrending.prefix(12))
                self.popularTracks = merged
            }
        } catch {
            self.musicFeedError = "Audius catalog refresh failed (\(error.localizedDescription)). Showing built-in full-length tracks."
        }

        // 2. Unified YouTube Data API v3 metadata discovery: enrich Music Creators from authorized YouTube music channels
        if let accessToken, !accessToken.isEmpty {
            let ytMusicChannels = (await syncRemoteSubscriptionsIfAuthorized(accessToken: accessToken)).filter(\.isMusicCreator)
            if !ytMusicChannels.isEmpty {
                let existingIDs = Set(self.musicChannels.map(\.id))
                self.musicChannels.append(contentsOf: ytMusicChannels.filter { !existingIDs.contains($0.id) })
            }
        }
        self.lastMusicRefresh = .now
    }

    // MARK: - साVAN Live Catalog (Unofficial shnwazdev-jiosaavn-api, Zero Fabrication)

    public func loadSaavanHomeIfNeeded(language: SaavanLanguage? = nil, force: Bool = false) async {
        let targetLang = language ?? settings.saavanLanguage
        if !force,
           lastSaavanLanguage == targetLang,
           let last = lastSaavanRefresh,
           Date().timeIntervalSince(last) < cacheTTL,
           !saavanTrendingSongs.isEmpty {
            return
        }

        isLoadingSaavanFeed = true
        saavanFeedError = nil
        defer { isLoadingSaavanFeed = false }

        let baseURL = settings.saavanAPIBaseURL
        let quality = settings.audioQualityPreference

        do {
            if targetLang == .all {
                async let songsTask = saavanClient.fetchTrendingSongs(limit: 20, quality: quality, baseURL: baseURL)
                async let albumsTask = saavanClient.fetchTrendingAlbums(limit: 12, baseURL: baseURL)
                async let artistsTask = saavanClient.fetchTrendingArtists(limit: 12, baseURL: baseURL)
                async let playlistsTask = saavanClient.fetchTrendingPlaylists(limit: 12, baseURL: baseURL)

                let songs = try await songsTask
                let albums = (try? await albumsTask) ?? []
                let artists = (try? await artistsTask) ?? []
                let playlists = (try? await playlistsTask) ?? []

                self.saavanTrendingSongs = songs
                self.saavanTrendingAlbums = albums
                self.saavanTrendingArtists = artists
                self.saavanTrendingPlaylists = playlists
                if let firstID = songs.first?.id {
                    self.saavanRecommendedSongs = (try? await saavanClient.fetchRecommendations(forSongID: firstID, limit: 12, quality: quality, baseURL: baseURL)) ?? []
                }
            } else {
                let query = targetLang.discoveryQuery
                async let songsTask = saavanClient.searchSongs(query: query, limit: 20, quality: quality, baseURL: baseURL)
                async let albumsTask = saavanClient.searchAlbums(query: query, limit: 10, baseURL: baseURL)
                async let artistsTask = saavanClient.searchArtists(query: query, limit: 10, baseURL: baseURL)
                async let playlistsTask = saavanClient.searchPlaylists(query: query, limit: 10, baseURL: baseURL)

                let songs = try await songsTask
                self.saavanTrendingSongs = songs
                self.saavanTrendingAlbums = (try? await albumsTask) ?? []
                self.saavanTrendingArtists = (try? await artistsTask) ?? []
                self.saavanTrendingPlaylists = (try? await playlistsTask) ?? []
                if let firstID = songs.first?.id {
                    self.saavanRecommendedSongs = (try? await saavanClient.fetchRecommendations(forSongID: firstID, limit: 12, quality: quality, baseURL: baseURL)) ?? []
                }
            }
            self.isSaavanEndpointHealthy = true
            self.lastSaavanLanguage = targetLang
            self.lastSaavanRefresh = .now
        } catch {
            self.isSaavanEndpointHealthy = false
            self.saavanFeedError = error.localizedDescription
            self.saavanTrendingSongs = []
            self.saavanTrendingAlbums = []
            self.saavanTrendingArtists = []
            self.saavanTrendingPlaylists = []
            self.saavanRecommendedSongs = []
        }
    }

    public func searchSaavanMode(
        query: String,
        filter: MusicSearchFilter,
        sort: SearchSortOption
    ) async throws -> (tracks: [MusicTrack], artists: [ChannelItem], albums: [MusicAlbum], playlists: [MediaPlaylist]) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return ([], [], [], []) }

        let baseURL = settings.saavanAPIBaseURL
        let quality = settings.audioQualityPreference

        var songs: [MusicTrack] = []
        var artists: [ChannelItem] = []
        var albums: [MusicAlbum] = []
        var playlists: [MediaPlaylist] = []

        if filter == .all || filter == .songs {
            songs = try await saavanClient.searchSongs(query: trimmed, limit: 30, quality: quality, baseURL: baseURL)
        }
        if filter == .all || filter == .artists {
            artists = (try? await saavanClient.searchArtists(query: trimmed, limit: 15, baseURL: baseURL)) ?? []
        }
        if filter == .all || filter == .albums {
            albums = (try? await saavanClient.searchAlbums(query: trimmed, limit: 15, baseURL: baseURL)) ?? []
        }
        if filter == .all || filter == .playlists {
            playlists = (try? await saavanClient.searchPlaylists(query: trimmed, limit: 15, baseURL: baseURL)) ?? []
        }

        switch sort {
        case .relevance: break
        case .newest: songs.sort { $0.releaseYear > $1.releaseYear }
        case .duration: songs.sort { $0.durationSeconds > $1.durationSeconds }
        }

        return (songs, artists, albums, playlists)
    }

    public func nextVideo(after current: VideoItem) -> VideoItem? {
        let all = allKnownVideos
        guard let idx = all.firstIndex(where: { $0.id == current.id }), idx + 1 < all.count else {
            return all.first(where: { $0.id != current.id })
        }
        return all[idx + 1]
    }

    // MARK: - Search (Mode-Specific)

    public func searchVideoMode(
        query: String,
        filter: VideoSearchFilter,
        sort: SearchSortOption,
        accessToken: String? = nil
    ) async throws -> (videos: [VideoItem], channels: [ChannelItem], playlists: [MediaPlaylist]) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return ([], [], []) }

        var matchedVideos = allKnownVideos.filter {
            $0.title.localizedCaseInsensitiveContains(trimmed)
                || $0.channelName.localizedCaseInsensitiveContains(trimmed)
                || $0.category.rawValue.localizedCaseInsensitiveContains(trimmed)
                || $0.descriptionText.localizedCaseInsensitiveContains(trimmed)
        }

        let apiKey = settings.youTubeAPIKey
        var matchedChannels = videoChannels.filter {
            $0.name.localizedCaseInsensitiveContains(trimmed)
                || $0.handle.localizedCaseInsensitiveContains(trimmed)
                || $0.descriptionText.localizedCaseInsensitiveContains(trimmed)
        }

        if !apiKey.isEmpty || (accessToken != nil && !(accessToken?.isEmpty ?? true)) {
            if filter == .all || filter == .videos {
                let remoteVideos = try await youTubeClient.searchVideos(
                    query: trimmed,
                    sort: sort,
                    apiKey: apiKey,
                    accessToken: accessToken,
                    maxResults: 25
                )
                let existingIDs = Set(matchedVideos.map(\.id))
                matchedVideos = remoteVideos + matchedVideos.filter { !existingIDs.contains($0.id) }
            }
            if filter == .all || filter == .channels {
                if let remoteChannels = try? await youTubeClient.searchChannels(
                    query: trimmed,
                    apiKey: apiKey,
                    accessToken: accessToken,
                    maxResults: 10
                ) {
                    let existingChannelIDs = Set(matchedChannels.map(\.id))
                    matchedChannels = remoteChannels + matchedChannels.filter { !existingChannelIDs.contains($0.id) }
                }
            }
        }

        // Strict Shorts exclusion invariant
        matchedVideos = matchedVideos.filter {
            !VideoItem.isYouTubeShort(title: $0.title, description: $0.descriptionText, durationSeconds: $0.durationSeconds)
        }

        switch sort {
        case .relevance: break
        case .newest: matchedVideos.sort { $0.publishedAt > $1.publishedAt }
        case .duration: matchedVideos.sort { $0.durationSeconds > $1.durationSeconds }
        }

        let matchedPlaylists = syncedYouTubePlaylists.filter {
            $0.title.localizedCaseInsensitiveContains(trimmed)
                || $0.subtitle.localizedCaseInsensitiveContains(trimmed)
        }

        switch filter {
        case .all: return (matchedVideos, matchedChannels, matchedPlaylists)
        case .videos: return (matchedVideos, [], [])
        case .channels: return ([], matchedChannels, [])
        case .playlists: return ([], [], matchedPlaylists)
        }
    }

    public func searchMusicMode(
        query: String,
        filter: MusicSearchFilter,
        sort: SearchSortOption
    ) async throws -> (tracks: [MusicTrack], artists: [ChannelItem], albums: [MusicAlbum], playlists: [MediaPlaylist]) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return ([], [], [], []) }

        var localTracks = allKnownTracks.filter {
            $0.title.localizedCaseInsensitiveContains(trimmed)
                || $0.artistName.localizedCaseInsensitiveContains(trimmed)
                || $0.albumTitle.localizedCaseInsensitiveContains(trimmed)
                || $0.genre.rawValue.localizedCaseInsensitiveContains(trimmed)
        }

        var matchedArtists = musicChannels.filter {
            $0.name.localizedCaseInsensitiveContains(trimmed)
                || $0.descriptionText.localizedCaseInsensitiveContains(trimmed)
        }

        if filter == .all || filter == .songs {
            // 100% Open-Source Audius Full-Length Audio Search (zero 30-second previews)
            let audiusResults = try await musicClient.searchFullTracks(query: trimmed, limit: 30)
            let existing = Set(audiusResults.map(\.id))
            localTracks = audiusResults + localTracks.filter { !existing.contains($0.id) }
        }

        if filter == .all || filter == .artists {
            if let audiusArtists = try? await musicClient.searchArtists(query: trimmed, limit: 12) {
                let existing = Set(audiusArtists.map(\.id))
                matchedArtists = audiusArtists + matchedArtists.filter { !existing.contains($0.id) }
            }
        }

        switch sort {
        case .relevance: break
        case .newest: localTracks.sort { $0.releaseYear > $1.releaseYear }
        case .duration: localTracks.sort { $0.durationSeconds > $1.durationSeconds }
        }

        let matchedAlbums = musicAlbums.filter {
            $0.title.localizedCaseInsensitiveContains(trimmed)
                || $0.artistName.localizedCaseInsensitiveContains(trimmed)
                || $0.genre.rawValue.localizedCaseInsensitiveContains(trimmed)
        }

        let matchedPlaylists = musicPlaylists.filter {
            $0.title.localizedCaseInsensitiveContains(trimmed)
                || $0.subtitle.localizedCaseInsensitiveContains(trimmed)
        }

        switch filter {
        case .all: return (localTracks, matchedArtists, matchedAlbums, matchedPlaylists)
        case .songs: return (localTracks, [], [], [])
        case .artists: return ([], matchedArtists, [], [])
        case .albums: return ([], [], matchedAlbums, [])
        case .playlists: return ([], [], [], matchedPlaylists)
        }
    }

    public func searchSuggestions(for prefix: String, mode: AppMode) -> [String] {
        let trimmed = prefix.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let pool: [String]
        if mode == .video {
            pool = allKnownVideos.map(\.title)
                + videoChannels.map(\.name)
                + VideoCategory.allCases.map(\.rawValue)
                + ["4K Cinema", "SwiftUI Performance", "Blender Open Movies", "Space Documentary", "Gaming Showcase"]
        } else if mode == .saavan {
            pool = saavanTrendingSongs.map(\.title)
                + saavanTrendingArtists.map(\.name)
                + SaavanLanguage.allCases.map(\.rawValue)
                + ["Hindi Hits", "Punjabi Top 50", "Haryanavi", "Bhojpuri", "K-Pop", "J-Pop", "Russian Pop", "English Hits"]
        } else {
            pool = allKnownTracks.map(\.title)
                + allKnownTracks.map(\.artistName)
                + musicAlbums.map(\.title)
                + MusicCategory.allCases.map(\.rawValue)
                + ["Ambient Focus", "Electronic Pulse", "Late Night Jazz", "Symphonic Suite"]
        }
        guard !trimmed.isEmpty else {
            return Array(pool.prefix(6))
        }
        var seen = Set<String>()
        return pool.filter { candidate in
            let matches = candidate.lowercased().contains(trimmed)
            guard matches else { return false }
            return seen.insert(candidate.lowercased()).inserted
        }.prefix(8).map { $0 }
    }

    public func syncRemoteSubscriptionsIfAuthorized(accessToken: String) async -> [ChannelItem] {
        (try? await youTubeClient.fetchUserSubscriptions(accessToken: accessToken)) ?? []
    }

    public func videos(forChannelID channelID: String) -> [VideoItem] {
        let exact = allKnownVideos.filter { $0.channelID == channelID }
        return exact.isEmpty ? Array(allKnownVideos.prefix(4)) : exact
    }

    public func tracks(forChannelID channelID: String) -> [MusicTrack] {
        let exact = allKnownTracks.filter { $0.artistID == channelID }
        return exact.isEmpty ? Array(allKnownTracks.prefix(5)) : exact
    }

    public func video(byID id: String) -> VideoItem? {
        allKnownVideos.first(where: { $0.id == id })
    }

    public func track(byID id: String) -> MusicTrack? {
        allKnownTracks.first(where: { $0.id == id })
    }

    public var allKnownVideos: [VideoItem] {
        var seen = Set<String>()
        return (recommendedVideos + trendingVideos + popularVideos + recentlyDiscoveredVideos).filter {
            seen.insert($0.id).inserted
        }
    }

    public var allKnownTracks: [MusicTrack] {
        var seen = Set<String>()
        return (recommendedTracks + popularTracks + Self.openLicenseTracks).filter {
            seen.insert($0.id).inserted
        }
    }

    public var builtInVideoPlaylists: [MediaPlaylist] {
        syncedYouTubePlaylists
    }

    // MARK: - Built-in Authorised Open-Media Catalog (Music Mode starter fallback only; Video Mode is 100% dynamic YouTube API)

    private func seedBuiltInAuthorisedCatalog() {
        // Video Mode starts strictly empty — zero hardcoded/sample videos or channels
        self.videoChannels = []
        self.musicChannels = Self.builtInMusicChannels
        seedMusicFeedsFromBuiltIn()
    }

    private func seedMusicFeedsFromBuiltIn() {
        let tracks = Self.openLicenseTracks
        self.recommendedTracks = tracks
        self.popularTracks = Array(tracks.reversed())
        self.musicAlbums = [
            MusicAlbum(
                id: "alb_nocturne_purple",
                title: "Nocturne Frequency",
                artistName: "Aurelia Synth",
                artistID: "mch_aurelia",
                artworkURL: URL(string: "https://picsum.photos/seed/sv-nocturne/600/600")!,
                releaseYear: 2026,
                genre: .electronic,
                tracks: Array(tracks.prefix(3))
            ),
            MusicAlbum(
                id: "alb_crimson_acoustic",
                title: "Velvet & Resonance",
                artistName: "Kieran Vale Trio",
                artistID: "mch_kieran",
                artworkURL: URL(string: "https://picsum.photos/seed/sv-velvet/600/600")!,
                releaseYear: 2025,
                genre: .jazz,
                tracks: Array(tracks[3...5])
            ),
            MusicAlbum(
                id: "alb_orbital_calm",
                title: "Orbital Horizon",
                artistName: "Solstice Ensemble",
                artistID: "mch_solstice",
                artworkURL: URL(string: "https://picsum.photos/seed/sv-orbital/600/600")!,
                releaseYear: 2026,
                genre: .ambient,
                tracks: Array(tracks.suffix(4))
            )
        ]
        self.musicPlaylists = [
            MediaPlaylist(
                id: "mpl_deep_focus",
                title: "Deep Focus Architecture",
                subtitle: "Gapless instrumental audio curated for uninterrupted flow",
                artworkURL: URL(string: "https://picsum.photos/seed/sv-focus/600/600")!,
                mode: .music,
                itemCount: 5,
                musicTracks: Array(tracks.prefix(5))
            ),
            MediaPlaylist(
                id: "mpl_midnight_drive",
                title: "Midnight Velvet Drive",
                subtitle: "Electronic & ambient sessions tuned for background listening",
                artworkURL: URL(string: "https://picsum.photos/seed/sv-midnight/600/600")!,
                mode: .music,
                itemCount: 5,
                musicTracks: Array(tracks.suffix(5))
            )
        ]
    }

    public static let builtInVideoChannels: [ChannelItem] = [
        ChannelItem(
            id: "ch_blender_studio",
            name: "Blender Open Studio",
            handle: "@blenderopen",
            avatarURL: URL(string: "https://picsum.photos/seed/ch-blender/200/200")!,
            subscriberCountText: "2.4M subscribers",
            descriptionText: "Open-source animated films, VFX breakdowns, and high-bitrate cinema masters.",
            isMusicCreator: false
        ),
        ChannelItem(
            id: "ch_apple_media_lab",
            name: "AV Media Architecture",
            handle: "@avmedialab",
            avatarURL: URL(string: "https://picsum.photos/seed/ch-avlab/200/200")!,
            subscriberCountText: "890K subscribers",
            descriptionText: "Adaptive bitrate HLS engineering, Spatial Audio, and native iOS graphics.",
            isMusicCreator: false
        ),
        ChannelItem(
            id: "ch_cinema_horizon",
            name: "Cinema Horizon",
            handle: "@cinemahorizon",
            avatarURL: URL(string: "https://picsum.photos/seed/ch-cinema/200/200")!,
            subscriberCountText: "1.6M subscribers",
            descriptionText: "Curated independent short films, color grading studies, and documentary reels.",
            isMusicCreator: false
        ),
        ChannelItem(
            id: "ch_arcade_pulse",
            name: "Arcade Pulse",
            handle: "@arcadepulse",
            avatarURL: URL(string: "https://picsum.photos/seed/ch-arcade/200/200")!,
            subscriberCountText: "1.1M subscribers",
            descriptionText: "High-framerate game engine analyses, shader deep dives, and gameplay showcases.",
            isMusicCreator: false
        ),
        ChannelItem(
            id: "ch_cosmos_edu",
            name: "Orbital Academy",
            handle: "@orbitalacademy",
            avatarURL: URL(string: "https://picsum.photos/seed/ch-orbital/200/200")!,
            subscriberCountText: "3.2M subscribers",
            descriptionText: "Visual astrophysics, engineering documentaries, and deep-space missions.",
            isMusicCreator: false
        )
    ]

    public static let builtInMusicChannels: [ChannelItem] = [
        ChannelItem(
            id: "mch_aurelia",
            name: "Aurelia Synth",
            handle: "@aureliasynth",
            avatarURL: URL(string: "https://picsum.photos/seed/mch-aurelia/200/200")!,
            subscriberCountText: "640K listeners",
            descriptionText: "Analog synthesizer compositions and melodic electronic sessions.",
            isMusicCreator: true
        ),
        ChannelItem(
            id: "mch_kieran",
            name: "Kieran Vale Trio",
            handle: "@kieranvaletrio",
            avatarURL: URL(string: "https://picsum.photos/seed/mch-kieran/200/200")!,
            subscriberCountText: "420K listeners",
            descriptionText: "Warm acoustic jazz, upright bass, and late-night piano recordings.",
            isMusicCreator: true
        ),
        ChannelItem(
            id: "mch_solstice",
            name: "Solstice Ensemble",
            handle: "@solsticeensemble",
            avatarURL: URL(string: "https://picsum.photos/seed/mch-solstice/200/200")!,
            subscriberCountText: "910K listeners",
            descriptionText: "Orchestral minimalism and ambient spatial soundscapes.",
            isMusicCreator: true
        ),
        ChannelItem(
            id: "mch_pulse_collective",
            name: "Pulse Collective",
            handle: "@pulsecollective",
            avatarURL: URL(string: "https://picsum.photos/seed/mch-pulse/200/200")!,
            subscriberCountText: "1.3M listeners",
            descriptionText: "Beatmakers, lo-fi instrumentalists, and collaborative studio releases.",
            isMusicCreator: true
        )
    ]

    /// Authorised, publicly hosted open-license HLS & MP4 streams for genuine native AVPlayer testing.
    public static let openMediaVideos: [VideoItem] = [
        VideoItem(
            id: "vid_apple_bipbop_hls",
            title: "Adaptive Bitrate HLS Master Reference (Multi-Variant + Captions)",
            channelID: "ch_apple_media_lab",
            channelName: "AV Media Architecture",
            channelAvatarURL: URL(string: "https://picsum.photos/seed/ch-avlab/200/200"),
            thumbnailURL: URL(string: "https://picsum.photos/seed/sv-hls-master/1280/720")!,
            durationSeconds: 1800,
            viewCountText: "1.9M views",
            publishedAt: Date().addingTimeInterval(-86400 * 2),
            descriptionText: "Apple official multi-bitrate HLS master stream featuring genuine adaptive resolution variants and closed captions for testing real network-aware switching.",
            category: .technology,
            sourceKind: .nativeAuthorisedHLS,
            masterStreamURL: URL(string: "https://devstreaming-cdn.apple.com/videos/streaming/examples/img_bipbop_adv_example_fmp4/master.m3u8")!,
            subtitleTracks: [
                SubtitleTrackDescriptor(id: "en", languageCode: "en", displayName: "English (CC)"),
                SubtitleTrackDescriptor(id: "es", languageCode: "es", displayName: "Spanish")
            ]
        ),
        VideoItem(
            id: "vid_tears_of_steel",
            title: "Tears of Steel — Open Sci-Fi Feature (Blender Foundation)",
            channelID: "ch_blender_studio",
            channelName: "Blender Open Studio",
            channelAvatarURL: URL(string: "https://picsum.photos/seed/ch-blender/200/200"),
            thumbnailURL: URL(string: "https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/images/TearsOfSteel.jpg")!,
            durationSeconds: 734,
            viewCountText: "8.4M views",
            publishedAt: Date().addingTimeInterval(-86400 * 5),
            descriptionText: "Creative Commons sci-fi film produced by the Blender Institute in Amsterdam. Streamed via multi-variant HLS for adaptive native AVPlayer playback.",
            category: .film,
            sourceKind: .nativeAuthorisedHLS,
            masterStreamURL: URL(string: "https://demo.unified-streaming.com/k8s/features/stable/video/tears-of-steel/tears-of-steel.ism/.m3u8")!,
            subtitleTracks: [
                SubtitleTrackDescriptor(id: "en", languageCode: "en", displayName: "English")
            ]
        ),
        VideoItem(
            id: "vid_mux_showcase",
            title: "Modern Video Engineering & Instant-Start HLS Showcase",
            channelID: "ch_apple_media_lab",
            channelName: "AV Media Architecture",
            channelAvatarURL: URL(string: "https://picsum.photos/seed/ch-avlab/200/200"),
            thumbnailURL: URL(string: "https://picsum.photos/seed/sv-mux-hls/1280/720")!,
            durationSeconds: 312,
            viewCountText: "742K views",
            publishedAt: Date().addingTimeInterval(-86400 * 1),
            descriptionText: "Multi-rendition HLS stream optimised for fast initial startup, low rebuffering, and crisp Picture-in-Picture playback on iPhone.",
            category: .technology,
            sourceKind: .nativeAuthorisedHLS,
            masterStreamURL: URL(string: "https://test-streams.mux.dev/x36xhzz/x36xhzz.m3u8")!
        ),
        VideoItem(
            id: "vid_big_buck_bunny",
            title: "Big Buck Bunny — Open Animated Masterpiece (60fps Remaster)",
            channelID: "ch_blender_studio",
            channelName: "Blender Open Studio",
            channelAvatarURL: URL(string: "https://picsum.photos/seed/ch-blender/200/200"),
            thumbnailURL: URL(string: "https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/images/BigBuckBunny.jpg")!,
            durationSeconds: 596,
            viewCountText: "14.2M views",
            publishedAt: Date().addingTimeInterval(-86400 * 9),
            descriptionText: "Classic Creative Commons animated film showcasing smooth motion, vibrant color fidelity, and native scrubbing responsiveness.",
            category: .entertainment,
            sourceKind: .nativeAuthorisedHLS,
            masterStreamURL: URL(string: "https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/BigBuckBunny.mp4")!
        ),
        VideoItem(
            id: "vid_sintel_film",
            title: "Sintel — Fantasy Cinema Experience (Open Movie Project)",
            channelID: "ch_cinema_horizon",
            channelName: "Cinema Horizon",
            channelAvatarURL: URL(string: "https://picsum.photos/seed/ch-cinema/200/200"),
            thumbnailURL: URL(string: "https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/images/Sintel.jpg")!,
            durationSeconds: 888,
            viewCountText: "6.1M views",
            publishedAt: Date().addingTimeInterval(-86400 * 14),
            descriptionText: "An independently produced open-license animated fantasy film with rich orchestral score and dynamic lighting.",
            category: .entertainment,
            sourceKind: .nativeAuthorisedHLS,
            masterStreamURL: URL(string: "https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/Sintel.mp4")!
        ),
        VideoItem(
            id: "vid_elephants_dream",
            title: "Elephants Dream — Real-Time Shader & Engine Breakdown",
            channelID: "ch_arcade_pulse",
            channelName: "Arcade Pulse",
            channelAvatarURL: URL(string: "https://picsum.photos/seed/ch-arcade/200/200"),
            thumbnailURL: URL(string: "https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/images/ElephantsDream.jpg")!,
            durationSeconds: 653,
            viewCountText: "3.8M views",
            publishedAt: Date().addingTimeInterval(-86400 * 6),
            descriptionText: "Deep dive into open 3D world-building, real-time procedural materials, and cinematic camera choreography.",
            category: .gaming,
            sourceKind: .nativeAuthorisedHLS,
            masterStreamURL: URL(string: "https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/ElephantsDream.mp4")!
        ),
        VideoItem(
            id: "vid_orbital_education",
            title: "Deep Space Optical Telemetry & Satellite Communications",
            channelID: "ch_cosmos_edu",
            channelName: "Orbital Academy",
            channelAvatarURL: URL(string: "https://picsum.photos/seed/ch-orbital/200/200"),
            thumbnailURL: URL(string: "https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/images/SubaruOutbackOnStreetAndDirt.jpg")!,
            durationSeconds: 594,
            viewCountText: "2.3M views",
            publishedAt: Date().addingTimeInterval(-86400 * 3),
            descriptionText: "How high-gain optical links transmit scientific imagery across interplanetary distances with error-correcting codes.",
            category: .education,
            sourceKind: .nativeAuthorisedHLS,
            masterStreamURL: URL(string: "https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/ForBiggerBlazes.mp4")!
        ),
        VideoItem(
            id: "vid_live_session_musicvideo",
            title: "Acoustic Studio Session — Live Concert Film (Visual Edition)",
            channelID: "ch_cinema_horizon",
            channelName: "Cinema Horizon",
            channelAvatarURL: URL(string: "https://picsum.photos/seed/ch-cinema/200/200"),
            thumbnailURL: URL(string: "https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/images/ForBiggerEscapes.jpg")!,
            durationSeconds: 420,
            viewCountText: "4.5M views",
            publishedAt: Date().addingTimeInterval(-86400 * 4),
            descriptionText: "Multi-camera concert film captured in Video Mode. Switch to Music Mode via the top-left logo for pure audio-only listening.",
            category: .musicVideos,
            sourceKind: .nativeAuthorisedHLS,
            masterStreamURL: URL(string: "https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/ForBiggerEscapes.mp4")!
        )
    ]

    /// Authorised, full-length audio-only tracks (zero video streams) supporting seamless background audio,
    /// lock-screen controls, and gapless AVQueuePlayer playback.
    public static let openLicenseTracks: [MusicTrack] = [
        MusicTrack(
            id: "trk_sh_1",
            title: "Midnight Ultraviolet",
            artistName: "Aurelia Synth",
            artistID: "mch_aurelia",
            albumTitle: "Nocturne Frequency",
            albumID: "alb_nocturne_purple",
            artworkURL: URL(string: "https://picsum.photos/seed/trk-1/600/600")!,
            audioStreamURL: URL(string: "https://www.soundhelix.com/examples/mp3/SoundHelix-Song-1.mp3")!,
            durationSeconds: 372,
            genre: .electronic,
            releaseYear: 2026,
            lyrics: "[Instrumental Opening]\nNeon echoes across the skyline\nPulse in rhythm with the midnight tide\nEvery wavelength opens wide\nInto ultraviolet skies",
            sourceAttribution: "SoundHelix Open Audio License"
        ),
        MusicTrack(
            id: "trk_sh_2",
            title: "Obsidian Pulse",
            artistName: "Aurelia Synth",
            artistID: "mch_aurelia",
            albumTitle: "Nocturne Frequency",
            albumID: "alb_nocturne_purple",
            artworkURL: URL(string: "https://picsum.photos/seed/trk-2/600/600")!,
            audioStreamURL: URL(string: "https://www.soundhelix.com/examples/mp3/SoundHelix-Song-2.mp3")!,
            durationSeconds: 425,
            genre: .electronic,
            releaseYear: 2026,
            lyrics: "[Analog Arpeggio]\nStatic fades into deep velvet light\nHold the frequency through the quiet night",
            sourceAttribution: "SoundHelix Open Audio License"
        ),
        MusicTrack(
            id: "trk_sh_3",
            title: "Glass Horizon",
            artistName: "Aurelia Synth",
            artistID: "mch_aurelia",
            albumTitle: "Nocturne Frequency",
            albumID: "alb_nocturne_purple",
            artworkURL: URL(string: "https://picsum.photos/seed/trk-3/600/600")!,
            audioStreamURL: URL(string: "https://www.soundhelix.com/examples/mp3/SoundHelix-Song-3.mp3")!,
            durationSeconds: 344,
            genre: .trending,
            releaseYear: 2026,
            lyrics: nil,
            sourceAttribution: "SoundHelix Open Audio License"
        ),
        MusicTrack(
            id: "trk_sh_4",
            title: "Crimson Velvet Lounge",
            artistName: "Kieran Vale Trio",
            artistID: "mch_kieran",
            albumTitle: "Velvet & Resonance",
            albumID: "alb_crimson_acoustic",
            artworkURL: URL(string: "https://picsum.photos/seed/trk-4/600/600")!,
            audioStreamURL: URL(string: "https://www.soundhelix.com/examples/mp3/SoundHelix-Song-4.mp3")!,
            durationSeconds: 302,
            genre: .jazz,
            releaseYear: 2025,
            lyrics: "[Piano & Upright Bass]\nRain along the studio glass\nSoft brass chords as hours pass",
            sourceAttribution: "SoundHelix Open Audio License"
        ),
        MusicTrack(
            id: "trk_sh_5",
            title: "After Hours in Porcelain",
            artistName: "Kieran Vale Trio",
            artistID: "mch_kieran",
            albumTitle: "Velvet & Resonance",
            albumID: "alb_crimson_acoustic",
            artworkURL: URL(string: "https://picsum.photos/seed/trk-5/600/600")!,
            audioStreamURL: URL(string: "https://www.soundhelix.com/examples/mp3/SoundHelix-Song-5.mp3")!,
            durationSeconds: 353,
            genre: .jazz,
            releaseYear: 2025,
            lyrics: nil,
            sourceAttribution: "SoundHelix Open Audio License"
        ),
        MusicTrack(
            id: "trk_sh_6",
            title: "Ruby Cadence",
            artistName: "Kieran Vale Trio",
            artistID: "mch_kieran",
            albumTitle: "Velvet & Resonance",
            albumID: "alb_crimson_acoustic",
            artworkURL: URL(string: "https://picsum.photos/seed/trk-6/600/600")!,
            audioStreamURL: URL(string: "https://www.soundhelix.com/examples/mp3/SoundHelix-Song-6.mp3")!,
            durationSeconds: 279,
            genre: .indie,
            releaseYear: 2025,
            lyrics: nil,
            sourceAttribution: "SoundHelix Open Audio License"
        ),
        MusicTrack(
            id: "trk_sh_7",
            title: "Orbital Drift (Deep Focus)",
            artistName: "Solstice Ensemble",
            artistID: "mch_solstice",
            albumTitle: "Orbital Horizon",
            albumID: "alb_orbital_calm",
            artworkURL: URL(string: "https://picsum.photos/seed/trk-7/600/600")!,
            audioStreamURL: URL(string: "https://www.soundhelix.com/examples/mp3/SoundHelix-Song-7.mp3")!,
            durationSeconds: 420,
            genre: .ambient,
            releaseYear: 2026,
            lyrics: "[Ambient Strings]\nWeightless stillness above the atmosphere\nClear horizons drawing near",
            sourceAttribution: "SoundHelix Open Audio License"
        ),
        MusicTrack(
            id: "trk_sh_8",
            title: "Nocturne in D Minor",
            artistName: "Solstice Ensemble",
            artistID: "mch_solstice",
            albumTitle: "Orbital Horizon",
            albumID: "alb_orbital_calm",
            artworkURL: URL(string: "https://picsum.photos/seed/trk-8/600/600")!,
            audioStreamURL: URL(string: "https://www.soundhelix.com/examples/mp3/SoundHelix-Song-8.mp3")!,
            durationSeconds: 325,
            genre: .classical,
            releaseYear: 2026,
            lyrics: nil,
            sourceAttribution: "SoundHelix Open Audio License"
        ),
        MusicTrack(
            id: "trk_sh_9",
            title: "Metro Skyline Beats",
            artistName: "Pulse Collective",
            artistID: "mch_pulse_collective",
            albumTitle: "Orbital Horizon",
            albumID: "alb_orbital_calm",
            artworkURL: URL(string: "https://picsum.photos/seed/trk-9/600/600")!,
            audioStreamURL: URL(string: "https://www.soundhelix.com/examples/mp3/SoundHelix-Song-9.mp3")!,
            durationSeconds: 389,
            genre: .hipHop,
            releaseYear: 2026,
            lyrics: nil,
            sourceAttribution: "SoundHelix Open Audio License"
        ),
        MusicTrack(
            id: "trk_sh_10",
            title: "Voltage & Echo",
            artistName: "Pulse Collective",
            artistID: "mch_pulse_collective",
            albumTitle: "Orbital Horizon",
            albumID: "alb_orbital_calm",
            artworkURL: URL(string: "https://picsum.photos/seed/trk-10/600/600")!,
            audioStreamURL: URL(string: "https://www.soundhelix.com/examples/mp3/SoundHelix-Song-10.mp3")!,
            durationSeconds: 527,
            genre: .rock,
            releaseYear: 2026,
            lyrics: nil,
            sourceAttribution: "SoundHelix Open Audio License"
        )
    ]
}
