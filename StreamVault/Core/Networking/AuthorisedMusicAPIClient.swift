import Foundation

/// 100% Open-Source, Full-Length Audio-Only Music Client for REy Music Mode.
/// Powered by the official Audius Open Music API (https://api.audius.co/v1):
/// - Full-length tracks (zero 30-second preview limits)
/// - Full artist & playlist search
/// - High-resolution 1000x1000 artwork
/// - Native AVQueuePlayer background & lock-screen audio streaming
/// Strictly audio-only: never loads, extracts, or renders video.
public actor AuthorisedMusicAPIClient {
    private static let audiusBaseURL = "https://api.audius.co/v1"
    private static let appName = "REy"
    private let session: URLSession

    public init(session: URLSession = .shared) {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 14
        config.httpMaximumConnectionsPerHost = 6
        self.session = URLSession(configuration: config)
    }

    public func fetchTrendingFullTracks(genre: MusicCategory? = nil, limit: Int = 25) async throws -> [MusicTrack] {
        var components = URLComponents(string: "\(Self.audiusBaseURL)/tracks/trending")!
        var queryItems: [URLQueryItem] = [
            URLQueryItem(name: "app_name", value: Self.appName),
            URLQueryItem(name: "limit", value: String(min(limit, 30)))
        ]
        if let genre, let audiusGenre = Self.audiusGenreQuery(for: genre) {
            queryItems.append(URLQueryItem(name: "genre", value: audiusGenre))
        }
        components.queryItems = queryItems

        var request = URLRequest(url: components.url!)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        return try Self.decodeAudiusTracks(from: data)
    }

    public func searchFullTracks(query: String, limit: Int = 30) async throws -> [MusicTrack] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        var components = URLComponents(string: "\(Self.audiusBaseURL)/tracks/search")!
        components.queryItems = [
            URLQueryItem(name: "query", value: trimmed),
            URLQueryItem(name: "app_name", value: Self.appName),
            URLQueryItem(name: "limit", value: String(min(limit, 35)))
        ]
        var request = URLRequest(url: components.url!)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        return try Self.decodeAudiusTracks(from: data)
    }

    public func searchArtists(query: String, limit: Int = 15) async throws -> [ChannelItem] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        var components = URLComponents(string: "\(Self.audiusBaseURL)/users/search")!
        components.queryItems = [
            URLQueryItem(name: "query", value: trimmed),
            URLQueryItem(name: "app_name", value: Self.appName),
            URLQueryItem(name: "limit", value: String(min(limit, 20)))
        ]
        var request = URLRequest(url: components.url!)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        let decoded = try JSONDecoder().decode(AudiusUserListResponse.self, from: data)
        var results: [ChannelItem] = []
        for user in decoded.data {
            guard let name = user.name, !name.isEmpty else { continue }
            let picStr = user.profile_picture?.medium
                ?? user.profile_picture?.small
                ?? "https://picsum.photos/seed/audius-user-\(user.id)/200/200"
            guard let avatarURL = URL(string: picStr) else { continue }
            let followers = user.follower_count ?? 0
            let followerText = followers >= 1000
                ? String(format: "%.1fK followers", Double(followers) / 1000.0)
                : "\(followers) followers"
            let handle = user.handle.map { "@\($0)" } ?? "@\(name.lowercased().replacingOccurrences(of: " ", with: ""))"
            results.append(ChannelItem(
                id: "audius_user_\(user.id)",
                name: name,
                handle: handle,
                avatarURL: avatarURL,
                subscriberCountText: followerText,
                descriptionText: user.bio ?? "Open-audio artist on Audius",
                isMusicCreator: true
            ))
        }
        return results
    }

    public static func decodeAudiusTracks(from data: Data) throws -> [MusicTrack] {
        let decoded = try JSONDecoder().decode(AudiusTrackListResponse.self, from: data)
        var results: [MusicTrack] = []
        results.reserveCapacity(decoded.data.count)

        for item in decoded.data {
            if item.is_available == false || item.is_unlisted == true || item.is_stream_gated == true {
                continue
            }
            if let access = item.access, access.stream == false {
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
                albumTitle = genre
            } else {
                albumTitle = "Audius Full Track"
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

    private static func audiusGenreQuery(for category: MusicCategory) -> String? {
        switch category {
        case .trending: return nil
        case .electronic: return "Electronic"
        case .ambient: return "Ambient"
        case .indie: return "Alternative"
        case .jazz: return "Jazz"
        case .classical: return "Classical"
        case .hipHop: return "Hip-Hop/Rap"
        case .rock: return "Rock"
        }
    }

    private static func mapGenre(_ name: String?) -> MusicCategory {
        let lower = (name ?? "").lowercased()
        if lower.contains("electronic") || lower.contains("dance") || lower.contains("house") || lower.contains("dubstep") || lower.contains("techno") || lower.contains("trance") { return .electronic }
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

    private struct AudiusUserListResponse: Decodable {
        let data: [AudiusUserDTO]
    }

    private struct AudiusAccessDTO: Decodable {
        let stream: Bool?
    }

    private struct AudiusTrackDTO: Decodable {
        let id: String
        let title: String
        let duration: Int?
        let genre: String?
        let release_date: String?
        let is_unlisted: Bool?
        let is_available: Bool?
        let is_stream_gated: Bool?
        let description: String?
        let artwork: AudiusImageSet?
        let user: AudiusUserDTO?
        let access: AudiusAccessDTO?
    }

    private struct AudiusUserDTO: Decodable {
        let id: String
        let name: String?
        let handle: String?
        let bio: String?
        let follower_count: Int?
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
}
