import Foundation

/// Genuine video resolutions supported when exposed by the underlying stream manifest.
/// StreamVault never upscales lower-resolution streams or fabricates unavailable labels.
public enum VideoResolution: Int, Codable, CaseIterable, Comparable, Identifiable, Sendable {
    case p144 = 144
    case p240 = 240
    case p360 = 360
    case p480 = 480
    case p720 = 720
    case p1080 = 1080
    case p1440 = 1440
    case p2160 = 2160
    case p4320 = 4320

    public var id: Int { rawValue }

    public static func < (lhs: VideoResolution, rhs: VideoResolution) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    public var label: String {
        switch self {
        case .p144: return "144p"
        case .p240: return "240p"
        case .p360: return "360p"
        case .p480: return "480p"
        case .p720: return "720p"
        case .p1080: return "1080p"
        case .p1440: return "1440p"
        case .p2160: return "4K"
        case .p4320: return "8K"
        }
    }

    public var pixelDimensions: (width: Int, height: Int) {
        switch self {
        case .p144: return (256, 144)
        case .p240: return (426, 240)
        case .p360: return (640, 360)
        case .p480: return (854, 480)
        case .p720: return (1280, 720)
        case .p1080: return (1920, 1080)
        case .p1440: return (2560, 1440)
        case .p2160: return (3840, 2160)
        case .p4320: return (7680, 4320)
        }
    }

    public var dimensionSummary: String {
        let dims = pixelDimensions
        return "\(dims.width) × \(dims.height)"
    }

    /// Estimated sustained network bitrate (bps) required for smooth playback without stalling.
    public var recommendedMinimumBitrateBps: Double {
        switch self {
        case .p144: return 250_000
        case .p240: return 450_000
        case .p360: return 900_000
        case .p480: return 1_800_000
        case .p720: return 3_500_000
        case .p1080: return 6_500_000
        case .p1440: return 14_000_000
        case .p2160: return 28_000_000
        case .p4320: return 65_000_000
        }
    }

    public static func closestMatch(forHeight height: Int) -> VideoResolution? {
        guard height > 0 else { return nil }
        return VideoResolution.allCases.min(by: { abs($0.rawValue - height) < abs($1.rawValue - height) })
    }
}

/// Shared across all three profiles by design.
public enum VideoQualityPreference: Codable, Hashable, Sendable {
    case autoHighestSuitable
    case manual(VideoResolution)

    public var displayTitle: String {
        switch self {
        case .autoHighestSuitable:
            return "Auto — Highest Suitable Quality"
        case .manual(let resolution):
            return "\(resolution.label) (\(resolution.dimensionSummary))"
        }
    }

    public var shortLabel: String {
        switch self {
        case .autoHighestSuitable: return "Auto"
        case .manual(let resolution): return resolution.label
        }
    }
}

/// Audio quality preference for Music Mode (adapts to authorised audio provider & network tier).
public enum AudioQualityPreference: String, Codable, CaseIterable, Identifiable, Sendable {
    case autoAdaptive
    case high320
    case standard160
    case dataSaver96

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .autoAdaptive: return "Auto (Adaptive)"
        case .high320: return "High (Up to 320 kbps)"
        case .standard160: return "Standard (160 kbps)"
        case .dataSaver96: return "Data Saver (96 kbps)"
        }
    }

    public var shortLabel: String {
        switch self {
        case .autoAdaptive: return "Auto"
        case .high320: return "High"
        case .standard160: return "Standard"
        case .dataSaver96: return "Data Saver"
        }
    }

    /// Peak bitrate hint for AVPlayerItem (0 means unconstrained).
    public var preferredPeakBitRateBps: Double {
        switch self {
        case .autoAdaptive: return 0
        case .high320: return 320_000
        case .standard160: return 160_000
        case .dataSaver96: return 96_000
        }
    }

    public var forwardBufferDuration: TimeInterval {
        switch self {
        case .autoAdaptive: return 15.0
        case .high320: return 20.0
        case .standard160: return 15.0
        case .dataSaver96: return 10.0
        }
    }
}

/// Genuine stream variant discovered from an HLS master playlist or source descriptor.
public struct VideoStreamVariant: Identifiable, Hashable, Codable, Sendable {
    public let id: String
    public let resolution: VideoResolution
    public let bitrateBps: Double
    public let streamURL: URL
    public let codecs: String?

    public init(
        id: String = UUID().uuidString,
        resolution: VideoResolution,
        bitrateBps: Double,
        streamURL: URL,
        codecs: String? = nil
    ) {
        self.id = id
        self.resolution = resolution
        self.bitrateBps = bitrateBps
        self.streamURL = streamURL
        self.codecs = codecs
    }
}

public enum VideoSourceKind: String, Codable, Hashable, Sendable {
    /// Direct authorised HLS/MP4 media stream played natively via AVFoundation AVPlayer.
    case nativeAuthorisedHLS
    /// Official YouTube video ID played via compliant YouTube IFrame Player API (foreground only).
    case youTubeOfficialEmbed
}

public enum VideoCategory: String, Codable, CaseIterable, Identifiable, Sendable {
    case trending = "Trending"
    case musicVideos = "Music Videos"
    case gaming = "Gaming"
    case entertainment = "Entertainment"
    case technology = "Technology"
    case education = "Education"
    case science = "Science & Space"
    case film = "Film & Animation"

    public var id: String { rawValue }

    public var systemImage: String {
        switch self {
        case .trending: return "flame.fill"
        case .musicVideos: return "music.note.tv.fill"
        case .gaming: return "gamecontroller.fill"
        case .entertainment: return "sparkles.tv.fill"
        case .technology: return "cpu.fill"
        case .education: return "book.fill"
        case .science: return "atom"
        case .film: return "film.fill"
        }
    }

    /// Official YouTube Data API v3 videoCategoryId where applicable.
    public var youTubeCategoryID: String? {
        switch self {
        case .trending: return nil
        case .musicVideos: return "10"
        case .gaming: return "20"
        case .entertainment: return "24"
        case .technology: return "28"
        case .education: return "27"
        case .science: return "28"
        case .film: return "1"
        }
    }
}

/// Video item for Video Mode only. Shorts are excluded at ingestion time.
public struct VideoItem: Identifiable, Hashable, Codable, Sendable {
    public let id: String
    public let title: String
    public let channelID: String
    public let channelName: String
    public let channelAvatarURL: URL?
    public let thumbnailURL: URL
    public let durationSeconds: TimeInterval
    public let viewCountText: String
    public let publishedAt: Date
    public let descriptionText: String
    public let category: VideoCategory
    public let sourceKind: VideoSourceKind
    public let masterStreamURL: URL?
    public let youTubeVideoID: String?
    public let declaredVariants: [VideoStreamVariant]
    public let subtitleTracks: [SubtitleTrackDescriptor]

    public init(
        id: String,
        title: String,
        channelID: String,
        channelName: String,
        channelAvatarURL: URL? = nil,
        thumbnailURL: URL,
        durationSeconds: TimeInterval,
        viewCountText: String,
        publishedAt: Date,
        descriptionText: String,
        category: VideoCategory,
        sourceKind: VideoSourceKind,
        masterStreamURL: URL? = nil,
        youTubeVideoID: String? = nil,
        declaredVariants: [VideoStreamVariant] = [],
        subtitleTracks: [SubtitleTrackDescriptor] = []
    ) {
        self.id = id
        self.title = title
        self.channelID = channelID
        self.channelName = channelName
        self.channelAvatarURL = channelAvatarURL
        self.thumbnailURL = thumbnailURL
        self.durationSeconds = durationSeconds
        self.viewCountText = viewCountText
        self.publishedAt = publishedAt
        self.descriptionText = descriptionText
        self.category = category
        self.sourceKind = sourceKind
        self.masterStreamURL = masterStreamURL
        self.youTubeVideoID = youTubeVideoID
        self.declaredVariants = declaredVariants
        self.subtitleTracks = subtitleTracks
    }

    public var formattedDuration: String {
        MediaTimeFormatter.format(seconds: durationSeconds)
    }

    /// Strict anti-Shorts filter: rejects explicit #shorts tags or sub-61s vertical short indicators.
    public static func isYouTubeShort(title: String, description: String, durationSeconds: TimeInterval) -> Bool {
        let combined = (title + " " + description).lowercased()
        if combined.contains("#shorts") || combined.contains("#short") || combined.contains("/shorts/") {
            return true
        }
        return durationSeconds > 0 && durationSeconds <= 60 && combined.contains("short")
    }
}

public struct SubtitleTrackDescriptor: Identifiable, Hashable, Codable, Sendable {
    public let id: String
    public let languageCode: String
    public let displayName: String

    public init(id: String, languageCode: String, displayName: String) {
        self.id = id
        self.languageCode = languageCode
        self.displayName = displayName
    }
}

/// Channel model shared for browsing in Video Mode (all channels) and Music Mode (music creators).
public struct ChannelItem: Identifiable, Hashable, Codable, Sendable {
    public let id: String
    public let name: String
    public let handle: String
    public let avatarURL: URL
    public let bannerURL: URL?
    public let subscriberCountText: String
    public let descriptionText: String
    public let isMusicCreator: Bool

    public init(
        id: String,
        name: String,
        handle: String,
        avatarURL: URL,
        bannerURL: URL? = nil,
        subscriberCountText: String,
        descriptionText: String,
        isMusicCreator: Bool
    ) {
        self.id = id
        self.name = name
        self.handle = handle
        self.avatarURL = avatarURL
        self.bannerURL = bannerURL
        self.subscriberCountText = subscriberCountText
        self.descriptionText = descriptionText
        self.isMusicCreator = isMusicCreator
    }
}

/// Audio-only music track for Music Mode. Contains NO video URL and can NEVER render video.
public struct MusicTrack: Identifiable, Hashable, Codable, Sendable {
    public let id: String
    public let title: String
    public let artistName: String
    public let artistID: String
    public let albumTitle: String
    public let albumID: String
    public let artworkURL: URL
    public let audioStreamURL: URL
    public let durationSeconds: TimeInterval
    public let genre: MusicCategory
    public let releaseYear: Int
    public let lyrics: String?
    public let sourceAttribution: String
    public let allowsBackgroundPlayback: Bool

    public init(
        id: String,
        title: String,
        artistName: String,
        artistID: String,
        albumTitle: String,
        albumID: String,
        artworkURL: URL,
        audioStreamURL: URL,
        durationSeconds: TimeInterval,
        genre: MusicCategory,
        releaseYear: Int,
        lyrics: String? = nil,
        sourceAttribution: String = "Authorised Audio Stream",
        allowsBackgroundPlayback: Bool = true
    ) {
        self.id = id
        self.title = title
        self.artistName = artistName
        self.artistID = artistID
        self.albumTitle = albumTitle
        self.albumID = albumID
        self.artworkURL = artworkURL
        self.audioStreamURL = audioStreamURL
        self.durationSeconds = durationSeconds
        self.genre = genre
        self.releaseYear = releaseYear
        self.lyrics = lyrics
        self.sourceAttribution = sourceAttribution
        self.allowsBackgroundPlayback = allowsBackgroundPlayback
    }

    public var formattedDuration: String {
        MediaTimeFormatter.format(seconds: durationSeconds)
    }
}

public enum MusicCategory: String, Codable, CaseIterable, Identifiable, Sendable {
    case trending = "Trending"
    case electronic = "Electronic"
    case ambient = "Ambient & Focus"
    case indie = "Indie & Alternative"
    case jazz = "Jazz & Lounge"
    case classical = "Classical"
    case hipHop = "Hip-Hop & Beats"
    case rock = "Rock"

    public var id: String { rawValue }

    public var systemImage: String {
        switch self {
        case .trending: return "waveform.path.ecg"
        case .electronic: return "dial.medium.fill"
        case .ambient: return "moon.stars.fill"
        case .indie: return "guitars.fill"
        case .jazz: return "music.mic"
        case .classical: return "pianokeys"
        case .hipHop: return "headphones"
        case .rock: return "bolt.fill"
        }
    }
}

public struct MusicAlbum: Identifiable, Hashable, Codable, Sendable {
    public let id: String
    public let title: String
    public let artistName: String
    public let artistID: String
    public let artworkURL: URL
    public let releaseYear: Int
    public let genre: MusicCategory
    public let tracks: [MusicTrack]

    public init(
        id: String,
        title: String,
        artistName: String,
        artistID: String,
        artworkURL: URL,
        releaseYear: Int,
        genre: MusicCategory,
        tracks: [MusicTrack]
    ) {
        self.id = id
        self.title = title
        self.artistName = artistName
        self.artistID = artistID
        self.artworkURL = artworkURL
        self.releaseYear = releaseYear
        self.genre = genre
        self.tracks = tracks
    }
}

public struct MediaPlaylist: Identifiable, Hashable, Codable, Sendable {
    public let id: String
    public let title: String
    public let subtitle: String
    public let artworkURL: URL
    public let mode: AppMode
    public let itemCount: Int
    public let videoItems: [VideoItem]
    public let musicTracks: [MusicTrack]

    public init(
        id: String,
        title: String,
        subtitle: String,
        artworkURL: URL,
        mode: AppMode,
        itemCount: Int,
        videoItems: [VideoItem] = [],
        musicTracks: [MusicTrack] = []
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.artworkURL = artworkURL
        self.mode = mode
        self.itemCount = itemCount
        self.videoItems = videoItems
        self.musicTracks = musicTracks
    }
}

public enum SearchSortOption: String, CaseIterable, Identifiable, Sendable {
    case relevance = "Relevance"
    case newest = "Newest"
    case duration = "Duration"

    public var id: String { rawValue }
}

public enum VideoSearchFilter: String, CaseIterable, Identifiable, Sendable {
    case all = "All"
    case videos = "Videos"
    case channels = "Channels"
    case playlists = "Playlists"

    public var id: String { rawValue }
}

public enum MusicSearchFilter: String, CaseIterable, Identifiable, Sendable {
    case all = "All"
    case songs = "Songs"
    case artists = "Artists"
    case albums = "Albums"
    case playlists = "Playlists"

    public var id: String { rawValue }
}

public enum PlaybackRepeatMode: String, Codable, CaseIterable, Sendable {
    case off
    case all
    case one

    public var next: PlaybackRepeatMode {
        switch self {
        case .off: return .all
        case .all: return .one
        case .one: return .off
        }
    }

    public var systemImage: String {
        switch self {
        case .off: return "repeat"
        case .all: return "repeat"
        case .one: return "repeat.1"
        }
    }
}

public enum MediaTimeFormatter {
    public static func format(seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        let total = Int(seconds.rounded(.down))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%d:%02d", minutes, secs)
    }
}
