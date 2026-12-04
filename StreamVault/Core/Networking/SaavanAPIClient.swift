import Foundation

public enum SaavanAPIError: LocalizedError {
    case invalidBaseURL(String)
    case endpointUnreachable(String)
    case httpError(Int)
    case unavailableStream
    case decodingFailed

    public var errorDescription: String? {
        switch self {
        case .invalidBaseURL(let url):
            return "Invalid साVAN API URL: \(url). Update it in Settings → साVAN API."
        case .endpointUnreachable(let host):
            return "The unofficial साVAN API endpoint (\(host)) is currently unreachable or DNS-offline. You can retry or configure a self-hosted shnwazdev-jiosaavn-api URL in Settings."
        case .httpError(let code):
            return "साVAN API returned HTTP \(code). Please retry shortly."
        case .unavailableStream:
            return "No playable audio stream was returned for this track."
        case .decodingFailed:
            return "Unexpected response format from the साVAN API."
        }
    }
}

/// Unofficial shnwazdev-jiosaavn-api client for साVAN Mode.
/// Implements: song/artist/album/playlist search, song details, recommendations,
/// album/artist/playlist details, lyrics, and trending charts across regional & international languages.
/// Strictly never fabricates catalog results or hardcodes demo tracks as search results.
public actor SaavanAPIClient {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 14
        config.httpMaximumConnectionsPerHost = 6
        self.session = URLSession(configuration: config)
    }

    public func checkHealth(baseURL: String) async -> Bool {
        guard let url = buildURL(base: baseURL, path: "/health", queryItems: []) else { return false }
        var req = URLRequest(url: url)
        req.timeoutInterval = 6
        guard let (_, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse else { return false }
        return (200...299).contains(http.statusCode)
    }

    public func searchSongs(
        query: String,
        limit: Int = 25,
        page: Int = 0,
        quality: AudioQualityPreference = .autoAdaptive,
        baseURL: String
    ) async throws -> [MusicTrack] {
        let data = try await sendGET(
            base: baseURL,
            path: "/api/search/songs",
            queryItems: [
                URLQueryItem(name: "query", value: query),
                URLQueryItem(name: "page", value: String(page)),
                URLQueryItem(name: "limit", value: String(min(limit, 40)))
            ]
        )
        return try Self.decodePagedSongs(from: data, quality: quality)
    }

    public func searchAlbums(
        query: String,
        limit: Int = 15,
        baseURL: String
    ) async throws -> [MusicAlbum] {
        let data = try await sendGET(
            base: baseURL,
            path: "/api/search/albums",
            queryItems: [
                URLQueryItem(name: "query", value: query),
                URLQueryItem(name: "limit", value: String(min(limit, 25)))
            ]
        )
        return try Self.decodePagedAlbums(from: data)
    }

    public func searchArtists(
        query: String,
        limit: Int = 15,
        baseURL: String
    ) async throws -> [ChannelItem] {
        let data = try await sendGET(
            base: baseURL,
            path: "/api/search/artists",
            queryItems: [
                URLQueryItem(name: "query", value: query),
                URLQueryItem(name: "limit", value: String(min(limit, 25)))
            ]
        )
        return try Self.decodePagedArtists(from: data)
    }

    public func searchPlaylists(
        query: String,
        limit: Int = 15,
        baseURL: String
    ) async throws -> [MediaPlaylist] {
        let data = try await sendGET(
            base: baseURL,
            path: "/api/search/playlists",
            queryItems: [
                URLQueryItem(name: "query", value: query),
                URLQueryItem(name: "limit", value: String(min(limit, 25)))
            ]
        )
        return try Self.decodePagedPlaylists(from: data)
    }

    public func fetchTrendingSongs(
        limit: Int = 20,
        quality: AudioQualityPreference = .autoAdaptive,
        baseURL: String
    ) async throws -> [MusicTrack] {
        let data = try await sendGET(
            base: baseURL,
            path: "/api/trending/songs",
            queryItems: [URLQueryItem(name: "limit", value: String(min(limit, 30)))]
        )
        return try Self.decodeFlexibleSongList(from: data, quality: quality)
    }

    public func fetchTrendingAlbums(limit: Int = 15, baseURL: String) async throws -> [MusicAlbum] {
        let data = try await sendGET(
            base: baseURL,
            path: "/api/trending/albums",
            queryItems: [URLQueryItem(name: "limit", value: String(min(limit, 25)))]
        )
        return try Self.decodeFlexibleAlbumList(from: data)
    }

    public func fetchTrendingArtists(limit: Int = 15, baseURL: String) async throws -> [ChannelItem] {
        let data = try await sendGET(
            base: baseURL,
            path: "/api/trending/artists",
            queryItems: [URLQueryItem(name: "limit", value: String(min(limit, 25)))]
        )
        return try Self.decodeFlexibleArtistList(from: data)
    }

    public func fetchTrendingPlaylists(limit: Int = 15, baseURL: String) async throws -> [MediaPlaylist] {
        let data = try await sendGET(
            base: baseURL,
            path: "/api/trending/playlists",
            queryItems: [URLQueryItem(name: "limit", value: String(min(limit, 25)))]
        )
        return try Self.decodeFlexiblePlaylistList(from: data)
    }

    public func fetchSongDetails(
        id: String,
        quality: AudioQualityPreference = .autoAdaptive,
        baseURL: String
    ) async throws -> MusicTrack? {
        let cleanID = Self.stripPrefix(id, prefix: "saavan_")
        let data = try await sendGET(base: baseURL, path: "/api/songs/\(cleanID)", queryItems: [])
        return try Self.decodeFlexibleSongList(from: data, quality: quality).first
    }

    public func fetchRecommendations(
        forSongID id: String,
        limit: Int = 15,
        quality: AudioQualityPreference = .autoAdaptive,
        baseURL: String
    ) async throws -> [MusicTrack] {
        let cleanID = Self.stripPrefix(id, prefix: "saavan_")
        let data = try await sendGET(
            base: baseURL,
            path: "/api/songs/\(cleanID)/suggestions",
            queryItems: [URLQueryItem(name: "limit", value: String(min(limit, 25)))]
        )
        return try Self.decodeFlexibleSongList(from: data, quality: quality)
    }

    public func fetchAlbumSongs(
        albumID: String,
        quality: AudioQualityPreference = .autoAdaptive,
        baseURL: String
    ) async throws -> [MusicTrack] {
        let cleanID = Self.stripPrefix(albumID, prefix: "saavan_alb_")
        let data = try await sendGET(
            base: baseURL,
            path: "/api/albums",
            queryItems: [URLQueryItem(name: "id", value: cleanID)]
        )
        let envelope = try JSONDecoder().decode(EnvelopeDTO<SaavanAlbumDetailDTO>.self, from: data)
        let songs = envelope.data?.songs ?? []
        return songs.compactMap { Self.mapSong($0, quality: quality) }
    }

    public func fetchPlaylistSongs(
        playlistID: String,
        quality: AudioQualityPreference = .autoAdaptive,
        baseURL: String
    ) async throws -> [MusicTrack] {
        let cleanID = Self.stripPrefix(playlistID, prefix: "saavan_pl_")
        let data = try await sendGET(
            base: baseURL,
            path: "/api/playlists",
            queryItems: [
                URLQueryItem(name: "id", value: cleanID),
                URLQueryItem(name: "limit", value: "40")
            ]
        )
        let envelope = try JSONDecoder().decode(EnvelopeDTO<SaavanPlaylistDetailDTO>.self, from: data)
        let songs = envelope.data?.songs ?? []
        return songs.compactMap { Self.mapSong($0, quality: quality) }
    }

    public func fetchArtistSongs(
        artistID: String,
        quality: AudioQualityPreference = .autoAdaptive,
        baseURL: String
    ) async throws -> [MusicTrack] {
        let cleanID = Self.stripPrefix(artistID, prefix: "saavan_art_")
        let data = try await sendGET(
            base: baseURL,
            path: "/api/artists/\(cleanID)/songs",
            queryItems: [URLQueryItem(name: "page", value: "0")]
        )
        if let envelope = try? JSONDecoder().decode(EnvelopeDTO<SaavanArtistSongsDTO>.self, from: data),
           let songs = envelope.data?.songs {
            return songs.compactMap { Self.mapSong($0, quality: quality) }
        }
        return try Self.decodeFlexibleSongList(from: data, quality: quality)
    }

    public func fetchLyrics(songID: String, baseURL: String) async -> String? {
        let cleanID = Self.stripPrefix(songID, prefix: "saavan_")
        guard let data = try? await sendGET(base: baseURL, path: "/api/lyrics/\(cleanID)", queryItems: []),
              let env = try? JSONDecoder().decode(EnvelopeDTO<SaavanLyricsDTO>.self, from: data),
              let raw = env.data?.lyrics, !raw.isEmpty else {
            return nil
        }
        return raw.replacingOccurrences(of: "<br>", with: "\n")
            .replacingOccurrences(of: "<br/>", with: "\n")
            .replacingOccurrences(of: "<br />", with: "\n")
    }

    // MARK: - Networking

    private func sendGET(base: String, path: String, queryItems: [URLQueryItem]) async throws -> Data {
        guard let url = buildURL(base: base, path: path, queryItems: queryItems) else {
            throw SaavanAPIError.invalidBaseURL(base)
        }
        var request = URLRequest(url: url)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw SaavanAPIError.endpointUnreachable(url.host ?? base)
        }
        guard let http = response as? HTTPURLResponse else {
            throw SaavanAPIError.endpointUnreachable(url.host ?? base)
        }
        guard (200...299).contains(http.statusCode) else {
            throw SaavanAPIError.httpError(http.statusCode)
        }
        return data
    }

    private func buildURL(base: String, path: String, queryItems: [URLQueryItem]) -> URL? {
        let trimmed = base.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !trimmed.isEmpty, var comps = URLComponents(string: trimmed + path) else { return nil }
        if !queryItems.isEmpty {
            comps.queryItems = queryItems
        }
        return comps.url
    }

    // MARK: - Decoders (Public for Unit Testing)

    public static func decodePagedSongs(from data: Data, quality: AudioQualityPreference = .autoAdaptive) throws -> [MusicTrack] {
        let env = try JSONDecoder().decode(EnvelopeDTO<PagedDTO<SaavanSongDTO>>.self, from: data)
        let list = env.data?.results ?? []
        return list.compactMap { mapSong($0, quality: quality) }
    }

    public static func decodeFlexibleSongList(from data: Data, quality: AudioQualityPreference = .autoAdaptive) throws -> [MusicTrack] {
        if let paged = try? JSONDecoder().decode(EnvelopeDTO<PagedDTO<SaavanSongDTO>>.self, from: data),
           let results = paged.data?.results {
            return results.compactMap { mapSong($0, quality: quality) }
        }
        if let arrayEnv = try? JSONDecoder().decode(EnvelopeDTO<[SaavanSongDTO]>.self, from: data),
           let results = arrayEnv.data {
            return results.compactMap { mapSong($0, quality: quality) }
        }
        if let single = try? JSONDecoder().decode(EnvelopeDTO<SaavanSongDTO>.self, from: data),
           let item = single.data, let mapped = mapSong(item, quality: quality) {
            return [mapped]
        }
        throw SaavanAPIError.decodingFailed
    }

    public static func decodePagedAlbums(from data: Data) throws -> [MusicAlbum] {
        let env = try JSONDecoder().decode(EnvelopeDTO<PagedDTO<SaavanAlbumDTO>>.self, from: data)
        return (env.data?.results ?? []).compactMap(mapAlbum)
    }

    public static func decodeFlexibleAlbumList(from data: Data) throws -> [MusicAlbum] {
        if let paged = try? JSONDecoder().decode(EnvelopeDTO<PagedDTO<SaavanAlbumDTO>>.self, from: data),
           let results = paged.data?.results {
            return results.compactMap(mapAlbum)
        }
        if let arrayEnv = try? JSONDecoder().decode(EnvelopeDTO<[SaavanAlbumDTO]>.self, from: data),
           let results = arrayEnv.data {
            return results.compactMap(mapAlbum)
        }
        return []
    }

    public static func decodePagedArtists(from data: Data) throws -> [ChannelItem] {
        let env = try JSONDecoder().decode(EnvelopeDTO<PagedDTO<SaavanArtistDTO>>.self, from: data)
        return (env.data?.results ?? []).compactMap(mapArtist)
    }

    public static func decodeFlexibleArtistList(from data: Data) throws -> [ChannelItem] {
        if let paged = try? JSONDecoder().decode(EnvelopeDTO<PagedDTO<SaavanArtistDTO>>.self, from: data),
           let results = paged.data?.results {
            return results.compactMap(mapArtist)
        }
        if let arrayEnv = try? JSONDecoder().decode(EnvelopeDTO<[SaavanArtistDTO]>.self, from: data),
           let results = arrayEnv.data {
            return results.compactMap(mapArtist)
        }
        return []
    }

    public static func decodePagedPlaylists(from data: Data) throws -> [MediaPlaylist] {
        let env = try JSONDecoder().decode(EnvelopeDTO<PagedDTO<SaavanPlaylistDTO>>.self, from: data)
        return (env.data?.results ?? []).compactMap(mapPlaylist)
    }

    public static func decodeFlexiblePlaylistList(from data: Data) throws -> [MediaPlaylist] {
        if let paged = try? JSONDecoder().decode(EnvelopeDTO<PagedDTO<SaavanPlaylistDTO>>.self, from: data),
           let results = paged.data?.results {
            return results.compactMap(mapPlaylist)
        }
        if let arrayEnv = try? JSONDecoder().decode(EnvelopeDTO<[SaavanPlaylistDTO]>.self, from: data),
           let results = arrayEnv.data {
            return results.compactMap(mapPlaylist)
        }
        return []
    }

    // MARK: - Mapping Helpers

    private static func mapSong(_ dto: SaavanSongDTO, quality: AudioQualityPreference) -> MusicTrack? {
        guard let streamURL = selectAudioStreamURL(from: dto.downloadUrl ?? [], preference: quality) else {
            return nil
        }
        let artworkURL = selectBestImageURL(from: dto.image ?? [])
            ?? URL(string: "https://picsum.photos/seed/saavan-\(dto.id)/500/500")!
        let primaryArtists = dto.artists?.primary ?? dto.artists?.all ?? []
        let artistNames = primaryArtists.map { decodeHTMLEntities($0.name) }.joined(separator: ", ")
        let artistName = artistNames.isEmpty ? "साVAN Artist" : artistNames
        let artistID = primaryArtists.first.map { "saavan_art_\($0.id)" } ?? "saavan_art_\(dto.id)"
        let albumTitle = decodeHTMLEntities(dto.album?.name ?? dto.language?.capitalized ?? "Single")
        let albumID = dto.album?.id.map { "saavan_alb_\($0)" } ?? "saavan_alb_\(dto.id)"
        let year = Int(dto.year ?? "") ?? 2026
        let langLabel = (dto.language ?? "Music").capitalized

        return MusicTrack(
            id: "saavan_\(dto.id)",
            title: decodeHTMLEntities(dto.name),
            artistName: artistName,
            artistID: artistID,
            albumTitle: albumTitle,
            albumID: albumID,
            artworkURL: artworkURL,
            audioStreamURL: streamURL,
            durationSeconds: TimeInterval(max(1, dto.duration ?? 210)),
            genre: .trending,
            releaseYear: year,
            lyrics: nil,
            sourceAttribution: "साVAN • \(langLabel)",
            allowsBackgroundPlayback: true
        )
    }

    private static func mapAlbum(_ dto: SaavanAlbumDTO) -> MusicAlbum? {
        let art = selectBestImageURL(from: dto.image ?? [])
            ?? URL(string: "https://picsum.photos/seed/saavan-alb-\(dto.id)/500/500")!
        let albumArtists: [SaavanArtistRefDTO]
        if let primary = dto.artists?.primary, !primary.isEmpty {
            albumArtists = primary
        } else {
            albumArtists = dto.artists?.all ?? []
        }
        let artistNames = albumArtists.map { decodeHTMLEntities($0.name) }.joined(separator: ", ")
        let year = dto.year ?? 2026
        return MusicAlbum(
            id: "saavan_alb_\(dto.id)",
            title: decodeHTMLEntities(dto.name),
            artistName: artistNames.isEmpty ? (dto.language?.capitalized ?? "साVAN") : artistNames,
            artistID: albumArtists.first.map { "saavan_art_\($0.id)" } ?? "saavan_art_\(dto.id)",
            artworkURL: art,
            releaseYear: year,
            genre: .trending,
            tracks: []
        )
    }

    private static func mapArtist(_ dto: SaavanArtistDTO) -> ChannelItem? {
        let art = selectBestImageURL(from: dto.image ?? [])
            ?? URL(string: "https://picsum.photos/seed/saavan-art-\(dto.id)/300/300")!
        let cleanName = decodeHTMLEntities(dto.name)
        let followersText: String
        if let count = dto.followerCount, count > 0 {
            followersText = count >= 1000 ? String(format: "%.1fK listeners", Double(count) / 1000.0) : "\(count) listeners"
        } else {
            followersText = dto.role?.capitalized ?? "साVAN Artist"
        }
        return ChannelItem(
            id: "saavan_art_\(dto.id)",
            name: cleanName,
            handle: "@\(cleanName.lowercased().replacingOccurrences(of: " ", with: ""))",
            avatarURL: art,
            subscriberCountText: followersText,
            descriptionText: dto.dominantLanguage.map { "Featured \($0.capitalized) artist on साVAN" } ?? "साVAN Artist",
            isMusicCreator: true
        )
    }

    private static func mapPlaylist(_ dto: SaavanPlaylistDTO) -> MediaPlaylist? {
        let art = selectBestImageURL(from: dto.image ?? [])
            ?? URL(string: "https://picsum.photos/seed/saavan-pl-\(dto.id)/500/500")!
        return MediaPlaylist(
            id: "saavan_pl_\(dto.id)",
            title: decodeHTMLEntities(dto.name),
            subtitle: dto.language.map { "\($0.capitalized) Playlist" } ?? "साVAN Playlist",
            artworkURL: art,
            mode: .saavan,
            itemCount: dto.songCount ?? 0
        )
    }

    public static func selectAudioStreamURL(from links: [QualityLinkDTO], preference: AudioQualityPreference) -> URL? {
        let targetQuality: String
        switch preference {
        case .autoAdaptive, .high320: targetQuality = "320kbps"
        case .standard160: targetQuality = "160kbps"
        case .dataSaver96: targetQuality = "96kbps"
        }
        if let exact = links.first(where: { $0.quality.lowercased() == targetQuality }),
           let url = URL(string: exact.url) {
            return url
        }
        // Highest available quality fallback
        let ranked = ["320kbps", "160kbps", "96kbps", "48kbps", "12kbps"]
        for q in ranked {
            if let found = links.first(where: { $0.quality.lowercased() == q }),
               let url = URL(string: found.url) {
                return url
            }
        }
        return links.last.flatMap { URL(string: $0.url) }
    }

    private static func selectBestImageURL(from links: [QualityLinkDTO]) -> URL? {
        for q in ["500x500", "150x150", "50x50"] {
            if let found = links.first(where: { $0.quality == q }),
               let url = URL(string: found.url) {
                return url
            }
        }
        return links.last.flatMap { URL(string: $0.url) }
    }

    private static func stripPrefix(_ value: String, prefix: String) -> String {
        value.hasPrefix(prefix) ? String(value.dropFirst(prefix.count)) : value
    }

    private static func decodeHTMLEntities(_ text: String) -> String {
        text.replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#039;", with: "'")
            .replacingOccurrences(of: "&apos;", with: "'")
    }

    // MARK: - DTOs matching shnwazdev/shnwazdev-jiosaavn-api Zod schemas

    public struct QualityLinkDTO: Decodable, Sendable {
        public let quality: String
        public let url: String
    }

    private struct EnvelopeDTO<T: Decodable>: Decodable {
        let success: Bool?
        let data: T?
    }

    private struct PagedDTO<T: Decodable>: Decodable {
        let total: Int?
        let start: Int?
        let results: [T]?
    }

    private struct SaavanArtistRefDTO: Decodable {
        let id: String
        let name: String
    }

    private struct SaavanArtistBundleDTO: Decodable {
        let primary: [SaavanArtistRefDTO]?
        let all: [SaavanArtistRefDTO]?
    }

    private struct SaavanAlbumRefDTO: Decodable {
        let id: String?
        let name: String?
    }

    private struct SaavanSongDTO: Decodable {
        let id: String
        let name: String
        let year: String?
        let duration: Int?
        let language: String?
        let hasLyrics: Bool?
        let album: SaavanAlbumRefDTO?
        let artists: SaavanArtistBundleDTO?
        let image: [QualityLinkDTO]?
        let downloadUrl: [QualityLinkDTO]?
    }

    private struct SaavanAlbumDTO: Decodable {
        let id: String
        let name: String
        let year: Int?
        let language: String?
        let artists: SaavanArtistBundleDTO?
        let image: [QualityLinkDTO]?
    }

    private struct SaavanAlbumDetailDTO: Decodable {
        let songs: [SaavanSongDTO]?
    }

    private struct SaavanPlaylistDTO: Decodable {
        let id: String
        let name: String
        let language: String?
        let songCount: Int?
        let image: [QualityLinkDTO]?
    }

    private struct SaavanPlaylistDetailDTO: Decodable {
        let songs: [SaavanSongDTO]?
    }

    private struct SaavanArtistDTO: Decodable {
        let id: String
        let name: String
        let role: String?
        let followerCount: Int?
        let dominantLanguage: String?
        let image: [QualityLinkDTO]?
    }

    private struct SaavanArtistSongsDTO: Decodable {
        let songs: [SaavanSongDTO]?
    }

    private struct SaavanLyricsDTO: Decodable {
        let lyrics: String?
    }
}
