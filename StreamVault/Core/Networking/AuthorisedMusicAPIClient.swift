import Foundation

/// Legally authorised audio-only music client for Music Mode:
/// 1. Primary: Audius Official Open Music API (https://api.audius.co/v1) — full-length tracks
///    uploaded by artists with zero 30-second cap and full background/lock-screen playback.
/// 2. Secondary fallback: Apple's official iTunes Search API (30s previews when a commercial
///    track is not available on Audius, transparently attributed).
/// Strictly audio-only: never loads, extracts, or renders video.
public actor AuthorisedMusicAPIClient {
    private static let audiusBaseURL = "https://api.audius.co/v1"
    private static let appName = "StreamVault"
    private let session: URLSession

    public init(session: URLSession = .shared) {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 12
        config.httpMaximumConnectionsPerHost = 6
        self.session = URLSession(configuration: config)
    }

    // MARK: - Primary: Audius Official Full-Length Audio API

    public func fetchTrendingFullTracks(limit: Int = 20) async throws -> [MusicTrack] {
        var components = URLComponents(string: "\(Self.audiusBaseURL)/tracks/trending")!
        components.queryItems = [
            URLQueryItem(name: "app_name", value: Self.appName),
            URLQueryItem(name: "limit", value: String(min(limit, 30)))
        ]
        var request = URLRequest(url: components.url!)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        return try Self.decodeAudiusTracks(from: data)
    }

    public func searchFullTracks(query: String, limit: Int = 25) async throws -> [MusicTrack] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        var components = URLComponents(string: "\(Self.audiusBaseURL)/tracks/search")!
        components.queryItems = [
            URLQueryItem(name: "query", value: trimmed),
            URLQueryItem(name: "app_name", value: Self.appName),
            URLQueryItem(name: "limit", value: String(min(limit, 30)))
        ]
        var request = URLRequest(url: components.url!)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        return try Self.decodeAudiusTracks(from: data)
    }

    public static func decodeAudiusTracks(from data: Data) throws -> [MusicTrack] {
        let decoded = try JSONDecoder().decode(AudiusTrackListResponse.self, from: data)
        var results: [MusicTrack] = []
        results.reserveCapacity(decoded.data.count)

        for item in decoded.data {
            if item.is_available == false || item.is_unlisted == true {
                continue
            }
            guard let duration = item.duration, duration > 15 else {
                continue
            }
            let streamStr = "\(Self.audiusBaseURL)/tracks/\(item.id)/stream?app_name=\(Self.appName)"
            guard let streamURL = URL(string: streamStr) else {
                continue
            }

            let artCandidate: String
            if let large = item.artwork?.large, !large.isEmpty {
                artCandidate = large
            } else if let medium = item.artwork?.medium, !medium.isEmpty {
                artCandidate = medium
            } else if let small = item.artwork?.small, !small.isEmpty {
                artCandidate = small
            } else if let avatar = item.user?.profile_picture?.medium, !avatar.isEmpty {
                artCandidate = avatar
            } else {
                artCandidate = "https://picsum.photos/seed/audius-\(item.id)/600/600"
            }
            guard let artworkURL = URL(string: artCandidate) else {
                continue
            }

            let artistName = item.user?.name ?? "Independent Artist"
            let userID = item.user?.id ?? item.id
            let artistID = "audius_user_\(userID)"
            let yearPrefix = String((item.release_date ?? "2026").prefix(4))
            let year = Int(yearPrefix) ?? 2026

            let albumTitle: String
            if let genre = item.genre, !genre.isEmpty {
                albumTitle = "\(genre) Single"
            } else {
                albumTitle = "Audius Release"
            }

            let lyricsText: String?
            if let desc = item.description, !desc.isEmpty {
                lyricsText = desc
            } else {
                lyricsText = nil
            }

            let track = MusicTrack(
                id: "audius_\(item.id)",
                title: item.title,
                artistName: artistName,
                artistID: artistID,
                albumTitle: albumTitle,
                albumID: "audius_alb_\(item.id)",
                artworkURL: artworkURL,
                audioStreamURL: streamURL,
                durationSeconds: TimeInterval(duration),
                genre: Self.mapGenre(item.genre),
                releaseYear: year,
                lyrics: lyricsText,
                sourceAttribution: "Full Track • Audius Open Audio",
                allowsBackgroundPlayback: true
            )
            results.append(track)
        }
        return results
    }

    // MARK: - Secondary Fallback: Apple Official iTunes Search API (30s Previews)

    public func searchITunesPreviews(query: String, limit: Int = 15) async throws -> [MusicTrack] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        var components = URLComponents(string: "https://itunes.apple.com/search")!
        components.queryItems = [
            URLQueryItem(name: "term", value: trimmed),
            URLQueryItem(name: "media", value: "music"),
            URLQueryItem(name: "entity", value: "song"),
            URLQueryItem(name: "limit", value: String(min(limit, 25)))
        ]

        var request = URLRequest(url: components.url!)
        request.timeoutInterval = 10

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }

        let decoded = try JSONDecoder().decode(ITunesSearchResponse.self, from: data)
        return decoded.results.compactMap { item in
            guard let trackID = item.trackId,
                  let title = item.trackName,
                  let artist = item.artistName,
                  let previewStr = item.previewUrl,
                  let audioURL = URL(string: previewStr),
                  let artStr = item.artworkUrl100?.replacingOccurrences(of: "100x100bb", with: "600x600bb"),
                  let artworkURL = URL(string: artStr) else {
                return nil
            }
            let year = Int((item.releaseDate ?? "2025").prefix(4)) ?? 2025
            return MusicTrack(
                id: "itunes_\(trackID)",
                title: title,
                artistName: artist,
                artistID: "artist_\(item.artistId ?? trackID)",
                albumTitle: item.collectionName ?? "Single",
                albumID: "album_\(item.collectionId ?? trackID)",
                artworkURL: artworkURL,
                audioStreamURL: audioURL,
                durationSeconds: 30,
                genre: Self.mapGenre(item.primaryGenreName),
                releaseYear: year,
                lyrics: nil,
                sourceAttribution: "30s Preview • Apple iTunes",
                allowsBackgroundPlayback: true
            )
        }
    }

    private static func mapGenre(_ name: String?) -> MusicCategory {
        let lower = (name ?? "").lowercased()
        if lower.contains("electronic") || lower.contains("dance") || lower.contains("house") || lower.contains("dubstep") || lower.contains("techno") { return .electronic }
        if lower.contains("ambient") || lower.contains("lo-fi") || lower.contains("lofi") || lower.contains("new age") { return .ambient }
        if lower.contains("indie") || lower.contains("alternative") || lower.contains("pop") { return .indie }
        if lower.contains("jazz") || lower.contains("soul") || lower.contains("r&b") { return .jazz }
        if lower.contains("classical") || lower.contains("soundtrack") { return .classical }
        if lower.contains("hip-hop") || lower.contains("rap") || lower.contains("trap") { return .hipHop }
        if lower.contains("rock") || lower.contains("metal") || lower.contains("punk") { return .rock }
        return .trending
    }

    // MARK: - DTOs

    private struct AudiusTrackListResponse: Decodable {
        let data: [AudiusTrackDTO]
    }

    private struct AudiusTrackDTO: Decodable {
        let id: String
        let title: String
        let duration: Int?
        let genre: String?
        let release_date: String?
        let is_unlisted: Bool?
        let is_available: Bool?
        let description: String?
        let artwork: AudiusImageSet?
        let user: AudiusUserDTO?
    }

    private struct AudiusUserDTO: Decodable {
        let id: String
        let name: String?
        let handle: String?
        let profile_picture: AudiusImageSet?
    }

    private struct AudiusImageSet: Decodable {
        let small: String?
        let medium: String?
        let large: String?

        private enum CodingKeys: String, CodingKey {
            case small = "150x150"
            case medium = "480x480"
            case large = "1000x1000"
        }
    }

    private struct ITunesSearchResponse: Decodable {
        let results: [ITunesTrackDTO]
    }

    private struct ITunesTrackDTO: Decodable {
        let trackId: Int?
        let artistId: Int?
        let collectionId: Int?
        let trackName: String?
        let artistName: String?
        let collectionName: String?
        let previewUrl: String?
        let artworkUrl100: String?
        let trackTimeMillis: Int?
        let primaryGenreName: String?
        let releaseDate: String?
    }
}
