import Foundation

/// Per-profile persisted cross-device YouTube activity imported from official Google Takeout JSON
/// (`watch-history.json` / `search-history.json`). Never accesses private/undocumented APIs.
public struct TakeoutActivitySignals: Codable, Sendable {
    public var topChannelNames: [String]
    public var topTopicKeywords: [String]
    public var recentSearchQueries: [String]
    public var importedWatchCount: Int
    public var importedSearchCount: Int
    public var lastImportedAt: Date?

    public static let empty = TakeoutActivitySignals(
        topChannelNames: [],
        topTopicKeywords: [],
        recentSearchQueries: [],
        importedWatchCount: 0,
        importedSearchCount: 0,
        lastImportedAt: nil
    )

    public var hasData: Bool {
        importedWatchCount > 0 || importedSearchCount > 0
    }
}

/// Independent, user-authorized Personalized Home Recommendation Engine for REy. Video Mode.
/// Because Google's YouTube Data API v3 does not expose the official YouTube app's private Home feed,
/// this engine combines legitimately available cross-device & in-app signals:
/// 1. Authorized YouTube Subscriptions (latest uploads across devices on the same Google account)
/// 2. Authorized YouTube Liked Videos & Channel Activities (cross-device taste signals)
/// 3. Optional User-Imported Google Takeout `watch-history.json` / `search-history.json` (all devices)
/// 4. Continuous In-App Watch History & Search History (active profile)
/// 5. Dynamic Regional Trending YouTube candidates (e.g., India "IN")
public final class YouTubeRecommendationEngine {
    public struct RecommendationResult: Sendable {
        public let recommendedVideos: [VideoItem]
        public let recommendedChannels: [ChannelItem]
        public let trendingVideos: [VideoItem]
        public let recentlyDiscoveredVideos: [VideoItem]
        public let summaryText: String
    }

    private static let stopWords: Set<String> = [
        "the", "and", "for", "with", "from", "this", "that", "your", "you", "are", "was", "were",
        "have", "has", "had", "not", "but", "all", "can", "will", "just", "how", "why", "what",
        "when", "where", "who", "video", "official", "full", "new", "2024", "2025", "2026",
        "hd", "4k", "1080p", "watched", "searched", "youtube", "live", "best", "top", "episode",
        "part", "ft", "feat", "vs", "in", "on", "of", "to", "at", "by", "or", "is", "it", "my"
    ]

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    // MARK: - Per-Profile Google Takeout Persistence & Parsing

    private func storageKey(for profileID: String) -> String {
        "streamvault.takeout.signals.\(profileID)"
    }

    public func loadTakeoutSignals(for profileID: String) -> TakeoutActivitySignals {
        guard let data = defaults.data(forKey: storageKey(for: profileID)),
              let decoded = try? JSONDecoder().decode(TakeoutActivitySignals.self, from: data) else {
            return .empty
        }
        return decoded
    }

    public func clearTakeoutSignals(for profileID: String) {
        defaults.removeObject(forKey: storageKey(for: profileID))
    }

    /// Parses official Google Takeout `watch-history.json` or `search-history.json` locally on-device.
    @discardableResult
    public func importTakeoutJSON(data: Data, for profileID: String) throws -> TakeoutActivitySignals {
        guard let entries = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            throw NSError(
                domain: "YouTubeRecommendationEngine",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Select a valid Google Takeout watch-history.json or search-history.json file."]
            )
        }

        var existing = loadTakeoutSignals(for: profileID)
        var channelFreq: [String: Int] = [:]
        var keywordFreq: [String: Int] = [:]
        var searches: [String] = existing.recentSearchQueries
        var watchCount = 0
        var searchCount = 0

        for ch in existing.topChannelNames { channelFreq[ch, default: 0] += 2 }
        for kw in existing.topTopicKeywords { keywordFreq[kw, default: 0] += 2 }

        for entry in entries.prefix(1200) {
            guard let rawTitle = entry["title"] as? String else { continue }
            if rawTitle.hasPrefix("Watched ") {
                let cleanTitle = String(rawTitle.dropFirst("Watched ".count)).trimmingCharacters(in: .whitespacesAndNewlines)
                if cleanTitle.isEmpty || cleanTitle.hasPrefix("https://") { continue }
                watchCount += 1
                for token in Self.extractKeywords(from: cleanTitle) {
                    keywordFreq[token, default: 0] += 1
                }
                if let subtitles = entry["subtitles"] as? [[String: Any]],
                   let channelName = subtitles.first?["name"] as? String,
                   !channelName.isEmpty {
                    channelFreq[channelName, default: 0] += 1
                }
            } else if rawTitle.hasPrefix("Searched for ") {
                let query = String(rawTitle.dropFirst("Searched for ".count)).trimmingCharacters(in: .whitespacesAndNewlines)
                if !query.isEmpty {
                    searchCount += 1
                    if !searches.contains(where: { $0.caseInsensitiveCompare(query) == .orderedSame }) {
                        searches.insert(query, at: 0)
                    }
                    for token in Self.extractKeywords(from: query) {
                        keywordFreq[token, default: 0] += 2
                    }
                }
            }
        }

        guard watchCount > 0 || searchCount > 0 else {
            throw NSError(
                domain: "YouTubeRecommendationEngine",
                code: 2,
                userInfo: [NSLocalizedDescriptionKey: "No YouTube watch or search entries were found in this JSON file."]
            )
        }

        existing.topChannelNames = channelFreq.sorted { $0.value > $1.value }.prefix(20).map(\.key)
        existing.topTopicKeywords = keywordFreq.sorted { $0.value > $1.value }.prefix(24).map(\.key)
        existing.recentSearchQueries = Array(searches.prefix(20))
        existing.importedWatchCount += watchCount
        existing.importedSearchCount += searchCount
        existing.lastImportedAt = .now

        if let encoded = try? JSONEncoder().encode(existing) {
            defaults.set(encoded, forKey: storageKey(for: profileID))
        }
        return existing
    }

    // MARK: - Dynamic Personalized Feed Assembly

    public func buildPersonalizedFeed(
        client: YouTubeDataAPIClient,
        apiKey: String,
        accessToken: String?,
        regionCode: String,
        profileID: String,
        inAppWatchTitles: [String],
        inAppWatchChannelIDs: [String],
        inAppWatchChannelNames: [String],
        inAppWatchVideoIDs: Set<String>,
        inAppSearchQueries: [String],
        localSubscribedChannels: [ChannelItem]
    ) async throws -> RecommendationResult {
        let takeout = loadTakeoutSignals(for: profileID)

        // 1. Always fetch fresh regional Trending from official YouTube Data API v3
        let trending = try await client.fetchPopularVideos(
            category: .trending,
            regionCode: regionCode,
            apiKey: apiKey,
            accessToken: accessToken,
            maxResults: 24
        )

        var subscriptions: [ChannelItem] = localSubscribedChannels
        var likedVideos: [VideoItem] = []
        var activityVideos: [VideoItem] = []
        var subscriptionUploads: [VideoItem] = []

        // 2. Pull authorized cross-device signals if Google OAuth token is present
        if let accessToken, !accessToken.isEmpty {
            async let subsTask = try? await client.fetchUserSubscriptions(accessToken: accessToken, maxResults: 30)
            async let likesTask = try? await client.fetchLikedVideos(accessToken: accessToken, maxResults: 20)
            async let activityIDsTask = try? await client.fetchMyActivityVideoIDs(accessToken: accessToken, maxResults: 20)

            if let remoteSubs = await subsTask, !remoteSubs.isEmpty {
                var seen = Set<String>()
                subscriptions = (remoteSubs + localSubscribedChannels).filter { seen.insert($0.id).inserted }
            }
            likedVideos = (await likesTask) ?? []
            if let actIDs = await activityIDsTask, !actIDs.isEmpty {
                activityVideos = (try? await client.hydrateVideos(
                    ids: actIDs,
                    fallbackCategory: .trending,
                    apiKey: apiKey,
                    accessToken: accessToken
                )) ?? []
            }
        }

        // 3. Fetch latest long-form uploads from subscribed YouTube channels
        let ytChannelIDs = subscriptions
            .map(\.id)
            .filter { $0.hasPrefix("UC") }
        if !ytChannelIDs.isEmpty {
            subscriptionUploads = (try? await client.fetchRecentUploads(
                forChannelIDs: ytChannelIDs,
                apiKey: apiKey,
                accessToken: accessToken,
                maxChannels: 6,
                videosPerChannel: 3
            )) ?? []
        }

        // 4. Build weighted interest profile from ALL authorized cross-device + in-app sources
        var channelWeights: [String: Double] = [:]
        var channelNameWeights: [String: Double] = [:]
        var keywordWeights: [String: Double] = [:]

        for ch in subscriptions {
            channelWeights[ch.id, default: 0] += 5.0
            channelNameWeights[ch.name.lowercased(), default: 0] += 4.0
        }
        for v in likedVideos {
            channelWeights[v.channelID, default: 0] += 4.0
            channelNameWeights[v.channelName.lowercased(), default: 0] += 3.5
            for kw in Self.extractKeywords(from: v.title) { keywordWeights[kw, default: 0] += 2.5 }
        }
        for v in activityVideos {
            channelWeights[v.channelID, default: 0] += 3.0
            for kw in Self.extractKeywords(from: v.title) { keywordWeights[kw, default: 0] += 2.0 }
        }
        for chName in takeout.topChannelNames {
            channelNameWeights[chName.lowercased(), default: 0] += 4.5
        }
        for kw in takeout.topTopicKeywords {
            keywordWeights[kw.lowercased(), default: 0] += 3.0
        }
        for cid in inAppWatchChannelIDs {
            channelWeights[cid, default: 0] += 3.5
        }
        for cname in inAppWatchChannelNames {
            channelNameWeights[cname.lowercased(), default: 0] += 3.0
        }
        for title in inAppWatchTitles.prefix(25) {
            for kw in Self.extractKeywords(from: title) { keywordWeights[kw, default: 0] += 2.0 }
        }
        for q in (inAppSearchQueries.prefix(8) + takeout.recentSearchQueries.prefix(6)) {
            for kw in Self.extractKeywords(from: q) { keywordWeights[kw, default: 0] += 3.0 }
        }

        // 5. Generate up to 3 dynamic discovery queries from user's strongest real signals
        var discoveryQueries: [String] = []
        if let recentSearch = inAppSearchQueries.first, !recentSearch.isEmpty {
            discoveryQueries.append(recentSearch)
        }
        if let takeoutSearch = takeout.recentSearchQueries.first,
           !discoveryQueries.contains(where: { $0.caseInsensitiveCompare(takeoutSearch) == .orderedSame }) {
            discoveryQueries.append(takeoutSearch)
        }
        let topKeywords = keywordWeights.sorted { $0.value > $1.value }.map(\.key)
        if topKeywords.count >= 2 {
            let topicQuery = topKeywords.prefix(2).joined(separator: " ")
            if !discoveryQueries.contains(where: { $0.caseInsensitiveCompare(topicQuery) == .orderedSame }) {
                discoveryQueries.append(topicQuery)
            }
        }
        if let topTakeoutChannel = takeout.topChannelNames.first, discoveryQueries.count < 3 {
            discoveryQueries.append(topTakeoutChannel)
        }

        var discoveredVideos: [VideoItem] = []
        for q in discoveryQueries.prefix(3) {
            if let results = try? await client.searchVideos(
                query: q,
                sort: .relevance,
                regionCode: regionCode,
                apiKey: apiKey,
                accessToken: accessToken,
                maxResults: 10
            ) {
                discoveredVideos.append(contentsOf: results)
            }
        }

        // 6. Combine, deduplicate, and rank all live candidates
        var seen = Set<String>()
        let allCandidates = (subscriptionUploads + discoveredVideos + activityVideos + trending)
            .filter { seen.insert($0.id).inserted }

        let watchedNormalized = Set(inAppWatchVideoIDs)
        let likedIDs = Set(likedVideos.map(\.id))

        let ranked = allCandidates.sorted { lhs, rhs in
            let s1 = Self.score(
                video: lhs,
                channelWeights: channelWeights,
                channelNameWeights: channelNameWeights,
                keywordWeights: keywordWeights,
                watchedIDs: watchedNormalized,
                likedIDs: likedIDs
            )
            let s2 = Self.score(
                video: rhs,
                channelWeights: channelWeights,
                channelNameWeights: channelNameWeights,
                keywordWeights: keywordWeights,
                watchedIDs: watchedNormalized,
                likedIDs: likedIDs
            )
            if abs(s1 - s2) > 0.01 { return s1 > s2 }
            return lhs.publishedAt > rhs.publishedAt
        }

        // Derive live channels from subscriptions + ranked video creators (never hardcoded)
        var channelSeen = Set<String>()
        var liveChannels: [ChannelItem] = []
        for sub in subscriptions where channelSeen.insert(sub.id).inserted {
            liveChannels.append(sub)
        }
        for v in ranked where channelSeen.insert(v.channelID).inserted {
            liveChannels.append(
                ChannelItem(
                    id: v.channelID,
                    name: v.channelName,
                    handle: "@\(v.channelName.lowercased().replacingOccurrences(of: " ", with: ""))",
                    avatarURL: v.channelAvatarURL ?? v.thumbnailURL,
                    subscriberCountText: "YouTube Creator",
                    descriptionText: "",
                    isMusicCreator: v.category == .musicVideos
                )
            )
            if liveChannels.count >= 14 { break }
        }

        // Transparently summarize which authorized signals built this Home feed
        var signalParts: [String] = []
        if !subscriptions.isEmpty { signalParts.append("\(subscriptions.count) subscriptions") }
        if !likedVideos.isEmpty { signalParts.append("\(likedVideos.count) liked videos") }
        if takeout.hasData { signalParts.append("Google Takeout history") }
        if !inAppWatchTitles.isEmpty || !inAppSearchQueries.isEmpty { signalParts.append("in-app activity") }
        let summary: String
        if signalParts.isEmpty {
            summary = "Live YouTube feed (\(regionCode)) • Sign in with Google or import Takeout history to personalise across devices"
        } else {
            summary = "Personalised from \(signalParts.joined(separator: ", "))"
        }

        return RecommendationResult(
            recommendedVideos: Array(ranked.prefix(18)),
            recommendedChannels: liveChannels,
            trendingVideos: trending,
            recentlyDiscoveredVideos: Array((discoveredVideos + subscriptionUploads).prefix(12)),
            summaryText: summary
        )
    }

    public static func score(
        video: VideoItem,
        channelWeights: [String: Double],
        channelNameWeights: [String: Double],
        keywordWeights: [String: Double],
        watchedIDs: Set<String>,
        likedIDs: Set<String>
    ) -> Double {
        var total: Double = 0
        total += channelWeights[video.channelID] ?? 0
        total += channelNameWeights[video.channelName.lowercased()] ?? 0

        let titleKeywords = extractKeywords(from: video.title)
        for kw in titleKeywords {
            total += keywordWeights[kw] ?? 0
        }

        // Recency boost (prefer fresh uploads from last 14 days)
        let ageDays = max(0, Date().timeIntervalSince(video.publishedAt) / 86_400)
        if ageDays < 3 { total += 3.5 }
        else if ageDays < 14 { total += 2.0 }
        else if ageDays < 45 { total += 0.8 }

        // Down-rank already watched or already liked videos so Home keeps surfacing fresh picks
        if watchedIDs.contains(video.id) { total -= 6.0 }
        if likedIDs.contains(video.id) { total -= 3.0 }

        return total
    }

    public static func extractKeywords(from text: String) -> [String] {
        let lower = text.lowercased()
        let cleaned = lower.components(separatedBy: CharacterSet.alphanumerics.inverted)
        var out: [String] = []
        for token in cleaned where token.count >= 3 && !stopWords.contains(token) {
            if !out.contains(token) {
                out.append(token)
            }
        }
        return out
    }
}
