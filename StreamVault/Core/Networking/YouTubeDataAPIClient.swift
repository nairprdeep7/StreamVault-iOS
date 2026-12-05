import Foundation

public enum YouTubeAPIError: LocalizedError {
    case missingAPIKey
    case unauthorized
    case quotaExceeded
    case networkUnavailable
    case serverError(Int, String)
    case decodingError

    public var errorDescription: String? {
        switch self {
        case .missingAPIKey:
            return "Sign in with Google or add a YouTube Data API v3 key in Settings to load live YouTube videos."
        case .unauthorized:
            return "Your Google OAuth session expired. Re-authorize this profile in Profile → Accounts."
        case .quotaExceeded:
            return "YouTube Data API daily quota limit reached. Please retry later."
        case .networkUnavailable:
            return "No internet connection available."
        case .serverError(let code, let message):
            return "YouTube API error (\(code)): \(message)"
        case .decodingError:
            return "Could not decode YouTube API response."
        }
    }
}

/// Official, ToS-compliant YouTube Data API v3 client.
/// Uses only documented Google APIs; never scrapes HTML, never uses undocumented endpoints,
/// and strictly filters out YouTube Shorts.
public actor YouTubeDataAPIClient {
    private static let baseURL = "https://www.googleapis.com/youtube/v3"
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func fetchPopularVideos(
        category: VideoCategory,
        regionCode: String = "IN",
        apiKey: String,
        accessToken: String? = nil,
        maxResults: Int = 25
    ) async throws -> [VideoItem] {
        let safeRegion = regionCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        var items: [URLQueryItem] = [
            URLQueryItem(name: "part", value: "snippet,contentDetails,statistics"),
            URLQueryItem(name: "chart", value: "mostPopular"),
            URLQueryItem(name: "regionCode", value: safeRegion.count == 2 ? safeRegion : "IN"),
            URLQueryItem(name: "maxResults", value: String(min(maxResults, 35)))
        ]
        if let catID = category.youTubeCategoryID {
            items.append(URLQueryItem(name: "videoCategoryId", value: catID))
        }
        let data = try await sendGET(path: "/videos", queryItems: items, apiKey: apiKey, accessToken: accessToken)
        let response = try decode(YTVideosListResponse.self, from: data)
        return response.items.compactMap { mapVideo($0, fallbackCategory: category) }
    }

    public func searchVideos(
        query: String,
        sort: SearchSortOption,
        regionCode: String? = nil,
        apiKey: String,
        accessToken: String? = nil,
        maxResults: Int = 25
    ) async throws -> [VideoItem] {
        let order: String
        switch sort {
        case .relevance: order = "relevance"
        case .newest: order = "date"
        case .duration: order = "viewCount"
        }

        var searchItems = [
            URLQueryItem(name: "part", value: "snippet"),
            URLQueryItem(name: "type", value: "video"),
            URLQueryItem(name: "videoEmbeddable", value: "true"),
            URLQueryItem(name: "order", value: order),
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "maxResults", value: String(min(maxResults, 25)))
        ]
        if let regionCode, regionCode.count == 2 {
            searchItems.append(URLQueryItem(name: "regionCode", value: regionCode.uppercased()))
        }
        let searchData = try await sendGET(path: "/search", queryItems: searchItems, apiKey: apiKey, accessToken: accessToken)
        let searchResp = try decode(YTSearchListResponse.self, from: searchData)
        let ids = searchResp.items.compactMap(\.id.videoId)
        guard !ids.isEmpty else { return [] }

        return try await hydrateVideos(ids: ids, fallbackCategory: .trending, apiKey: apiKey, accessToken: accessToken)
    }

    public func hydrateVideos(
        ids: [String],
        fallbackCategory: VideoCategory,
        apiKey: String,
        accessToken: String? = nil
    ) async throws -> [VideoItem] {
        let uniqueIDs = Array(NSOrderedSet(array: ids).compactMap { $0 as? String }.prefix(50))
        guard !uniqueIDs.isEmpty else { return [] }
        let detailsItems = [
            URLQueryItem(name: "part", value: "snippet,contentDetails,statistics"),
            URLQueryItem(name: "id", value: uniqueIDs.joined(separator: ","))
        ]
        let detailsData = try await sendGET(path: "/videos", queryItems: detailsItems, apiKey: apiKey, accessToken: accessToken)
        let detailsResp = try decode(YTVideosListResponse.self, from: detailsData)
        return detailsResp.items.compactMap { mapVideo($0, fallbackCategory: fallbackCategory) }
    }

    public func searchChannels(
        query: String,
        apiKey: String,
        accessToken: String? = nil,
        maxResults: Int = 10
    ) async throws -> [ChannelItem] {
        let items = [
            URLQueryItem(name: "part", value: "snippet"),
            URLQueryItem(name: "type", value: "channel"),
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "maxResults", value: String(min(maxResults, 15)))
        ]
        let data = try await sendGET(path: "/search", queryItems: items, apiKey: apiKey, accessToken: accessToken)
        let resp = try decode(YTSearchChannelListResponse.self, from: data)
        return resp.items.compactMap { item in
            guard let cid = item.id.channelId,
                  let thumbStr = item.snippet.thumbnails.high?.url ?? item.snippet.thumbnails.medium?.url ?? item.snippet.thumbnails.default?.url,
                  let avatarURL = URL(string: thumbStr) else {
                return nil
            }
            let title = item.snippet.title
            let isMusic = title.localizedCaseInsensitiveContains("music") || title.localizedCaseInsensitiveContains("vevo")
            return ChannelItem(
                id: cid,
                name: title,
                handle: "@\(title.lowercased().replacingOccurrences(of: " ", with: ""))",
                avatarURL: avatarURL,
                subscriberCountText: "YouTube Channel",
                descriptionText: item.snippet.description,
                isMusicCreator: isMusic
            )
        }
    }

    public func fetchUserSubscriptions(
        accessToken: String,
        maxResults: Int = 30
    ) async throws -> [ChannelItem] {
        let items = [
            URLQueryItem(name: "part", value: "snippet"),
            URLQueryItem(name: "mine", value: "true"),
            URLQueryItem(name: "order", value: "relevance"),
            URLQueryItem(name: "maxResults", value: String(min(maxResults, 50)))
        ]
        let data = try await sendGET(path: "/subscriptions", queryItems: items, apiKey: "", accessToken: accessToken)
        let resp = try decode(YTSubscriptionListResponse.self, from: data)
        return resp.items.compactMap { sub in
            guard let channelID = sub.snippet.resourceId.channelId,
                  let thumbStr = sub.snippet.thumbnails.high?.url ?? sub.snippet.thumbnails.medium?.url ?? sub.snippet.thumbnails.default?.url,
                  let avatarURL = URL(string: thumbStr) else { return nil }
            let isMusic = sub.snippet.title.localizedCaseInsensitiveContains("music")
                || sub.snippet.title.localizedCaseInsensitiveContains("vevo")
                || sub.snippet.title.localizedCaseInsensitiveContains("records")
                || sub.snippet.description.localizedCaseInsensitiveContains("official music")
            return ChannelItem(
                id: channelID,
                name: sub.snippet.title,
                handle: "@\(sub.snippet.title.lowercased().replacingOccurrences(of: " ", with: ""))",
                avatarURL: avatarURL,
                subscriberCountText: "Subscribed Channel",
                descriptionText: sub.snippet.description,
                isMusicCreator: isMusic
            )
        }
    }

    /// Official cross-device liked videos signal for the signed-in Google account.
    public func fetchLikedVideos(
        accessToken: String,
        maxResults: Int = 25
    ) async throws -> [VideoItem] {
        let items = [
            URLQueryItem(name: "part", value: "snippet,contentDetails,statistics"),
            URLQueryItem(name: "myRating", value: "like"),
            URLQueryItem(name: "maxResults", value: String(min(maxResults, 30)))
        ]
        let data = try await sendGET(path: "/videos", queryItems: items, apiKey: "", accessToken: accessToken)
        let resp = try decode(YTVideosListResponse.self, from: data)
        return resp.items.compactMap { mapVideo($0, fallbackCategory: .trending) }
    }

    /// Official cross-device activity signal (`activities?mine=true`) capturing recent channel/video engagement.
    public func fetchMyActivityVideoIDs(
        accessToken: String,
        maxResults: Int = 25
    ) async throws -> [String] {
        let items = [
            URLQueryItem(name: "part", value: "contentDetails"),
            URLQueryItem(name: "mine", value: "true"),
            URLQueryItem(name: "maxResults", value: String(min(maxResults, 30)))
        ]
        let data = try await sendGET(path: "/activities", queryItems: items, apiKey: "", accessToken: accessToken)
        let resp = try decode(YTActivityListResponse.self, from: data)
        var ids: [String] = []
        for item in resp.items {
            if let v = item.contentDetails?.like?.resourceId?.videoId { ids.append(v) }
            if let v = item.contentDetails?.upload?.videoId { ids.append(v) }
            if let v = item.contentDetails?.playlistItem?.resourceId?.videoId { ids.append(v) }
            if let v = item.contentDetails?.recommendation?.resourceId?.videoId { ids.append(v) }
        }
        return ids
    }

    /// Fetches recent long-form uploads from subscribed channels using official `channels` + `playlistItems` + `videos`.
    public func fetchRecentUploads(
        forChannelIDs channelIDs: [String],
        apiKey: String,
        accessToken: String? = nil,
        maxChannels: Int = 6,
        videosPerChannel: Int = 4
    ) async throws -> [VideoItem] {
        let chosen = Array(channelIDs.prefix(maxChannels))
        guard !chosen.isEmpty else { return [] }

        let chItems = [
            URLQueryItem(name: "part", value: "contentDetails,snippet"),
            URLQueryItem(name: "id", value: chosen.joined(separator: ","))
        ]
        let chData = try await sendGET(path: "/channels", queryItems: chItems, apiKey: apiKey, accessToken: accessToken)
        let chResp = try decode(YTChannelListResponse.self, from: chData)

        var uploadVideoIDs: [String] = []
        var avatarByChannelID: [String: URL] = [:]

        for ch in chResp.items {
            if let thumb = ch.snippet?.thumbnails.high?.url ?? ch.snippet?.thumbnails.medium?.url ?? ch.snippet?.thumbnails.default?.url,
               let url = URL(string: thumb) {
                avatarByChannelID[ch.id] = url
            }
            guard let uploadsID = ch.contentDetails?.relatedPlaylists?.uploads else { continue }
            let plItems = [
                URLQueryItem(name: "part", value: "contentDetails"),
                URLQueryItem(name: "playlistId", value: uploadsID),
                URLQueryItem(name: "maxResults", value: String(videosPerChannel))
            ]
            if let plData = try? await sendGET(path: "/playlistItems", queryItems: plItems, apiKey: apiKey, accessToken: accessToken),
               let plResp = try? decode(YTPlaylistItemsListResponse.self, from: plData) {
                uploadVideoIDs.append(contentsOf: plResp.items.compactMap(\.contentDetails?.videoId))
            }
        }

        guard !uploadVideoIDs.isEmpty else { return [] }
        let hydrated = try await hydrateVideos(ids: uploadVideoIDs, fallbackCategory: .trending, apiKey: apiKey, accessToken: accessToken)
        return hydrated.map { v in
            if let avatar = avatarByChannelID[v.channelID] {
                return VideoItem(
                    id: v.id,
                    title: v.title,
                    channelID: v.channelID,
                    channelName: v.channelName,
                    channelAvatarURL: avatar,
                    thumbnailURL: v.thumbnailURL,
                    durationSeconds: v.durationSeconds,
                    viewCountText: v.viewCountText,
                    publishedAt: v.publishedAt,
                    descriptionText: v.descriptionText,
                    category: v.category,
                    sourceKind: v.sourceKind,
                    masterStreamURL: v.masterStreamURL,
                    youTubeVideoID: v.youTubeVideoID,
                    declaredVariants: v.declaredVariants,
                    subtitleTracks: v.subtitleTracks
                )
            }
            return v
        }
    }

    public func fetchUserPlaylists(accessToken: String, maxResults: Int = 25) async throws -> [MediaPlaylist] {
        let items = [
            URLQueryItem(name: "part", value: "snippet,contentDetails"),
            URLQueryItem(name: "mine", value: "true"),
            URLQueryItem(name: "maxResults", value: String(min(maxResults, 50)))
        ]
        let data = try await sendGET(path: "/playlists", queryItems: items, apiKey: "", accessToken: accessToken)
        let resp = try decode(YTPlaylistListResponse.self, from: data)
        return resp.items.compactMap { pl in
            let urlStr = pl.snippet.thumbnails.high?.url ?? pl.snippet.thumbnails.medium?.url ?? pl.snippet.thumbnails.default?.url ?? ""
            guard let artURL = URL(string: urlStr) else { return nil }
            return MediaPlaylist(
                id: pl.id,
                title: pl.snippet.title,
                subtitle: pl.snippet.description.isEmpty ? "Synced YouTube Playlist" : pl.snippet.description,
                artworkURL: artURL,
                mode: .video,
                itemCount: pl.contentDetails?.itemCount ?? 0
            )
        }
    }

    private func sendGET(
        path: String,
        queryItems: [URLQueryItem],
        apiKey: String,
        accessToken: String?
    ) async throws -> Data {
        guard !apiKey.isEmpty || (accessToken != nil && !(accessToken?.isEmpty ?? true)) else {
            throw YouTubeAPIError.missingAPIKey
        }
        var components = URLComponents(string: Self.baseURL + path)!
        var allItems = queryItems
        if !apiKey.isEmpty {
            allItems.append(URLQueryItem(name: "key", value: apiKey))
        }
        components.queryItems = allItems

        var request = URLRequest(url: components.url!)
        request.timeoutInterval = 15
        if let accessToken, !accessToken.isEmpty {
            request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw YouTubeAPIError.networkUnavailable
        }

        guard let http = response as? HTTPURLResponse else {
            throw YouTubeAPIError.networkUnavailable
        }
        switch http.statusCode {
        case 200...299:
            return data
        case 401:
            throw YouTubeAPIError.unauthorized
        case 403, 429:
            let body = String(data: data, encoding: .utf8) ?? ""
            if body.localizedCaseInsensitiveContains("quota") || http.statusCode == 429 {
                throw YouTubeAPIError.quotaExceeded
            }
            throw YouTubeAPIError.serverError(http.statusCode, body)
        default:
            let body = String(data: data, encoding: .utf8) ?? "Request failed"
            throw YouTubeAPIError.serverError(http.statusCode, body)
        }
    }

    private func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw YouTubeAPIError.decodingError
        }
    }

    private func mapVideo(_ dto: YTVideoDTO, fallbackCategory: VideoCategory) -> VideoItem? {
        let duration = Self.parseISO8601Duration(dto.contentDetails?.duration ?? "")
        if VideoItem.isYouTubeShort(
            title: dto.snippet.title,
            description: dto.snippet.description,
            durationSeconds: duration
        ) {
            return nil
        }

        let thumbStr = dto.snippet.thumbnails.maxres?.url
            ?? dto.snippet.thumbnails.high?.url
            ?? dto.snippet.thumbnails.medium?.url
            ?? dto.snippet.thumbnails.default?.url
            ?? ""
        guard let thumbURL = URL(string: thumbStr) else { return nil }

        let views = Int(dto.statistics?.viewCount ?? "") ?? 0
        let formattedViews = Self.formatViewCount(views)
        let published = ISO8601DateFormatter().date(from: dto.snippet.publishedAt ?? "") ?? .now

        return VideoItem(
            id: "yt_\(dto.id)",
            title: dto.snippet.title,
            channelID: dto.snippet.channelId ?? "yt_ch_\(dto.id)",
            channelName: dto.snippet.channelTitle ?? "YouTube Creator",
            thumbnailURL: thumbURL,
            durationSeconds: duration,
            viewCountText: formattedViews,
            publishedAt: published,
            descriptionText: dto.snippet.description,
            category: Self.mapCategory(id: dto.snippet.categoryId, fallback: fallbackCategory),
            sourceKind: .youTubeOfficialEmbed,
            masterStreamURL: nil,
            youTubeVideoID: dto.id,
            declaredVariants: []
        )
    }

    private static func mapCategory(id: String?, fallback: VideoCategory) -> VideoCategory {
        guard let id else { return fallback }
        switch id {
        case "10": return .musicVideos
        case "20": return .gaming
        case "24", "23": return .entertainment
        case "28": return .technology
        case "27": return .education
        case "1": return .film
        default: return fallback
        }
    }

    public static func parseISO8601Duration(_ iso: String) -> TimeInterval {
        guard iso.hasPrefix("PT") || iso.hasPrefix("P") else { return 0 }
        var total: TimeInterval = 0
        var numberBuffer = ""
        for ch in iso {
            if ch.isNumber {
                numberBuffer.append(ch)
            } else if !numberBuffer.isEmpty, let value = Double(numberBuffer) {
                switch ch {
                case "H": total += value * 3600
                case "M": total += value * 60
                case "S": total += value
                default: break
                }
                numberBuffer = ""
            }
        }
        return total
    }

    private static func formatViewCount(_ count: Int) -> String {
        switch count {
        case 1_000_000_000...:
            return String(format: "%.1fB views", Double(count) / 1_000_000_000)
        case 1_000_000...:
            return String(format: "%.1fM views", Double(count) / 1_000_000)
        case 1_000...:
            return String(format: "%.1fK views", Double(count) / 1_000)
        case 1...:
            return "\(count) views"
        default:
            return "YouTube"
        }
    }

    // MARK: - DTOs

    private struct YTVideosListResponse: Decodable { let items: [YTVideoDTO] }
    private struct YTVideoDTO: Decodable {
        let id: String
        let snippet: YTSnippetDTO
        let contentDetails: YTContentDetailsDTO?
        let statistics: YTStatisticsDTO?
    }
    private struct YTSearchListResponse: Decodable { let items: [YTSearchItemDTO] }
    private struct YTSearchItemDTO: Decodable { let id: YTSearchIDDTO }
    private struct YTSearchIDDTO: Decodable { let videoId: String? }
    private struct YTSearchChannelListResponse: Decodable { let items: [YTSearchChannelItemDTO] }
    private struct YTSearchChannelItemDTO: Decodable {
        let id: YTSearchChannelIDDTO
        let snippet: YTSnippetDTO
    }
    private struct YTSearchChannelIDDTO: Decodable { let channelId: String? }
    private struct YTSnippetDTO: Decodable {
        let title: String
        let description: String
        let channelId: String?
        let channelTitle: String?
        let publishedAt: String?
        let categoryId: String?
        let thumbnails: YTThumbnailsDTO
    }
    private struct YTThumbnailsDTO: Decodable {
        let `default`: YTThumbDTO?
        let medium: YTThumbDTO?
        let high: YTThumbDTO?
        let maxres: YTThumbDTO?
    }
    private struct YTThumbDTO: Decodable { let url: String }
    private struct YTContentDetailsDTO: Decodable { let duration: String? }
    private struct YTStatisticsDTO: Decodable { let viewCount: String? }

    private struct YTSubscriptionListResponse: Decodable { let items: [YTSubItemDTO] }
    private struct YTSubItemDTO: Decodable { let snippet: YTSubSnippetDTO }
    private struct YTSubSnippetDTO: Decodable {
        let title: String
        let description: String
        let thumbnails: YTThumbnailsDTO
        let resourceId: YTResourceIDDTO
    }
    private struct YTResourceIDDTO: Decodable { let channelId: String? }

    private struct YTPlaylistListResponse: Decodable { let items: [YTPlaylistDTO] }
    private struct YTPlaylistDTO: Decodable {
        let id: String
        let snippet: YTSnippetDTO
        let contentDetails: YTPlaylistContentDetailsDTO?
    }
    private struct YTPlaylistContentDetailsDTO: Decodable { let itemCount: Int? }

    private struct YTActivityListResponse: Decodable { let items: [YTActivityItemDTO] }
    private struct YTActivityItemDTO: Decodable { let contentDetails: YTActivityContentDTO? }
    private struct YTActivityContentDTO: Decodable {
        let like: YTActivityResourceWrapper?
        let upload: YTActivityUploadDTO?
        let playlistItem: YTActivityResourceWrapper?
        let recommendation: YTActivityResourceWrapper?
    }
    private struct YTActivityResourceWrapper: Decodable { let resourceId: YTVideoResourceIDDTO? }
    private struct YTVideoResourceIDDTO: Decodable { let videoId: String? }
    private struct YTActivityUploadDTO: Decodable { let videoId: String? }

    private struct YTChannelListResponse: Decodable { let items: [YTChannelDTO] }
    private struct YTChannelDTO: Decodable {
        let id: String
        let snippet: YTSnippetDTO?
        let contentDetails: YTChannelContentDetailsDTO?
    }
    private struct YTChannelContentDetailsDTO: Decodable {
        let relatedPlaylists: YTRelatedPlaylistsDTO?
    }
    private struct YTRelatedPlaylistsDTO: Decodable {
        let uploads: String?
    }

    private struct YTPlaylistItemsListResponse: Decodable { let items: [YTPlaylistItemDTO] }
    private struct YTPlaylistItemDTO: Decodable {
        let contentDetails: YTPlaylistItemContentDTO?
    }
    private struct YTPlaylistItemContentDTO: Decodable {
        let videoId: String?
    }
}
