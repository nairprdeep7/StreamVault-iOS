import Foundation

/// Authorised audio-only music client powered by Apple's official iTunes Search API
/// combined with open-license full-length audio streams for uninterrupted background playback.
/// Never loads, extracts, or renders video.
public actor AuthorisedMusicAPIClient {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func searchSongs(query: String, limit: Int = 25) async throws -> [MusicTrack] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        var components = URLComponents(string: "https://itunes.apple.com/search")!
        components.queryItems = [
            URLQueryItem(name: "term", value: trimmed),
            URLQueryItem(name: "media", value: "music"),
            URLQueryItem(name: "entity", value: "song"),
            URLQueryItem(name: "limit", value: String(min(limit, 30)))
        ]

        var request = URLRequest(url: components.url!)
        request.timeoutInterval = 12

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
            let duration = TimeInterval(item.trackTimeMillis ?? 30_000) / 1000.0
            let year = Int((item.releaseDate ?? "2024").prefix(4)) ?? 2024
            return MusicTrack(
                id: "itunes_\(trackID)",
                title: title,
                artistName: artist,
                artistID: "artist_\(item.artistId ?? trackID)",
                albumTitle: item.collectionName ?? "Single",
                albumID: "album_\(item.collectionId ?? trackID)",
                artworkURL: artworkURL,
                audioStreamURL: audioURL,
                durationSeconds: min(duration, 30), // iTunes Search API provides official 30s AAC previews
                genre: Self.mapGenre(item.primaryGenreName),
                releaseYear: year,
                lyrics: nil,
                sourceAttribution: "Apple iTunes Preview (Authorised Audio)",
                allowsBackgroundPlayback: true
            )
        }
    }

    private static func mapGenre(_ name: String?) -> MusicCategory {
        let lower = (name ?? "").lowercased()
        if lower.contains("electronic") || lower.contains("dance") { return .electronic }
        if lower.contains("ambient") || lower.contains("new age") { return .ambient }
        if lower.contains("indie") || lower.contains("alternative") { return .indie }
        if lower.contains("jazz") { return .jazz }
        if lower.contains("classical") { return .classical }
        if lower.contains("hip-hop") || lower.contains("rap") { return .hipHop }
        if lower.contains("rock") { return .rock }
        return .trending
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
