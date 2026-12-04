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
            return "YouTube Data API v3 key not configured."
        case .unauthorized:
            return "Your Google OAuth session expired. Re-authorize this profile in Profile → Accounts."
        case .quotaExceeded:
            return "YouTube Data API daily quota limit reached. Showing open-media catalog instead."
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
        apiKey: String,
        accessToken: String? = nil,
        maxResults: Int = 20
    ) async throws -> [VideoItem] {
        var items: [URLQueryItem] = [
            URLQueryItem(name: "part", value: "snippet,contentDetails,statistics"),
            URLQueryItem(name: "chart", value: "mostPopular"),
            URLQueryItem(name: "regionCode", value: Locale.current.region?.identifier ?? "US"),
            URLQueryItem(name: "maxResults", value: String(min(maxResults, 30)))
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

        let searchItems = [
            URLQueryItem(name: "part", value: "snippet"),
            URLQueryItem(name: "type", value: "video"),
            URLQueryItem(name: "videoEmbeddable", value: "true"),
            URLQueryItem(name: "order", value: order),
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "maxResults", value: String(min(maxResults, 25)))
        ]
        let searchData = try await sendGET(path: "/search", queryItems: searchItems, apiKey: apiKey, accessToken: accessToken)
        let searchResp = try decode(YTSearchListResponse.self, from: searchData)
        let ids = searchResp.items.compactMap(\.id.videoId)
        guard !ids.isEmpty else { return [] }

        let detailsItems = [
            URLQueryItem(name: "part", value: "snippet,contentDetails,statistics"),
            URLQueryItem(name: "id", value: ids.joined(separator: ","))
        ]
        let detailsData = try await sendGET(path: "/videos", queryItems: detailsItems, apiKey: apiKey, accessToken: accessToken)
        let detailsResp = try decode(YTVideosListResponse.self, from: detailsData)
        return detailsResp.items.compactMap { mapVideo($0, fallbackCategory: .trending) }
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
            URLQueryItem(name: "order", value: "alphabetical"),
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
                subscriberCountText: "YouTube Channel",
                descriptionText: sub.snippet.description,
                isMusicCreator: isMusic
            )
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
            durationSeconds: max(duration, 65),
            viewCountText: formattedViews,
            publishedAt: published,
            descriptionText: dto.snippet.description,
            category: fallbackCategory,
            sourceKind: .youTubeOfficialEmbed,
            masterStreamURL: nil,
            youTubeVideoID: dto.id,
            declaredVariants: []
        )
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
}
