import Foundation
import SwiftData

/// Watch History record isolated strictly by `profileID`.
/// Serves as the single source of truth for watched videos and saved playback positions.
@Model
public final class WatchHistoryRecord {
    @Attribute(.unique) public var compositeKey: String
    public var profileID: String
    public var videoID: String
    public var title: String
    public var channelID: String
    public var channelName: String
    public var thumbnailURLString: String
    public var durationSeconds: Double
    public var lastPositionSeconds: Double
    public var watchedAt: Date
    public var categoryRawValue: String
    public var sourceKindRawValue: String
    public var masterStreamURLString: String?
    public var youTubeVideoID: String?

    public init(
        profileID: String,
        videoID: String,
        title: String,
        channelID: String,
        channelName: String,
        thumbnailURLString: String,
        durationSeconds: Double,
        lastPositionSeconds: Double,
        watchedAt: Date = .now,
        categoryRawValue: String = VideoCategory.trending.rawValue,
        sourceKindRawValue: String = VideoSourceKind.nativeAuthorisedHLS.rawValue,
        masterStreamURLString: String? = nil,
        youTubeVideoID: String? = nil
    ) {
        self.compositeKey = "\(profileID)::video::\(videoID)"
        self.profileID = profileID
        self.videoID = videoID
        self.title = title
        self.channelID = channelID
        self.channelName = channelName
        self.thumbnailURLString = thumbnailURLString
        self.durationSeconds = durationSeconds
        self.lastPositionSeconds = lastPositionSeconds
        self.watchedAt = watchedAt
        self.categoryRawValue = categoryRawValue
        self.sourceKindRawValue = sourceKindRawValue
        self.masterStreamURLString = masterStreamURLString
        self.youTubeVideoID = youTubeVideoID
    }
}

/// Music listening history record isolated strictly by `profileID`.
@Model
public final class MusicHistoryRecord {
    @Attribute(.unique) public var compositeKey: String
    public var profileID: String
    public var trackID: String
    public var title: String
    public var artistName: String
    public var artistID: String
    public var albumTitle: String
    public var albumID: String
    public var artworkURLString: String
    public var audioStreamURLString: String
    public var durationSeconds: Double
    public var lastPositionSeconds: Double
    public var genreRawValue: String
    public var releaseYear: Int
    public var playedAt: Date
    public var lyrics: String?

    public init(
        profileID: String,
        trackID: String,
        title: String,
        artistName: String,
        artistID: String,
        albumTitle: String,
        albumID: String,
        artworkURLString: String,
        audioStreamURLString: String,
        durationSeconds: Double,
        lastPositionSeconds: Double,
        genreRawValue: String = MusicCategory.trending.rawValue,
        releaseYear: Int = 2025,
        playedAt: Date = .now,
        lyrics: String? = nil
    ) {
        self.compositeKey = "\(profileID)::music::\(trackID)"
        self.profileID = profileID
        self.trackID = trackID
        self.title = title
        self.artistName = artistName
        self.artistID = artistID
        self.albumTitle = albumTitle
        self.albumID = albumID
        self.artworkURLString = artworkURLString
        self.audioStreamURLString = audioStreamURLString
        self.durationSeconds = durationSeconds
        self.lastPositionSeconds = lastPositionSeconds
        self.genreRawValue = genreRawValue
        self.releaseYear = releaseYear
        self.playedAt = playedAt
        self.lyrics = lyrics
    }
}

/// Search history record isolated strictly by `profileID` and `modeRawValue`.
@Model
public final class SearchHistoryRecord {
    @Attribute(.unique) public var compositeKey: String
    public var profileID: String
    public var modeRawValue: String
    public var query: String
    public var searchedAt: Date

    public init(
        profileID: String,
        mode: AppMode,
        query: String,
        searchedAt: Date = .now
    ) {
        let normalized = query.trimmingCharacters(in: .whitespacesAndNewlines)
        self.compositeKey = "\(profileID)::\(mode.rawValue)::\(normalized.lowercased())"
        self.profileID = profileID
        self.modeRawValue = mode.rawValue
        self.query = normalized
        self.searchedAt = searchedAt
    }
}

/// Channel subscription record isolated strictly by `profileID`.
@Model
public final class SubscriptionRecord {
    @Attribute(.unique) public var compositeKey: String
    public var profileID: String
    public var channelID: String
    public var channelName: String
    public var handle: String
    public var avatarURLString: String
    public var subscriberCountText: String
    public var descriptionText: String
    public var isMusicCreator: Bool
    public var subscribedAt: Date

    public init(
        profileID: String,
        channel: ChannelItem,
        subscribedAt: Date = .now
    ) {
        self.compositeKey = "\(profileID)::sub::\(channel.id)"
        self.profileID = profileID
        self.channelID = channel.id
        self.channelName = channel.name
        self.handle = channel.handle
        self.avatarURLString = channel.avatarURL.absoluteString
        self.subscriberCountText = channel.subscriberCountText
        self.descriptionText = channel.descriptionText
        self.isMusicCreator = channel.isMusicCreator
        self.subscribedAt = subscribedAt
    }
}

/// User-created or synced playlist record isolated strictly by `profileID`.
@Model
public final class ProfilePlaylistRecord {
    @Attribute(.unique) public var compositeKey: String
    public var profileID: String
    public var playlistID: String
    public var modeRawValue: String
    public var title: String
    public var subtitle: String
    public var artworkURLString: String
    public var itemIDs: [String]
    public var updatedAt: Date

    public init(
        profileID: String,
        playlistID: String = UUID().uuidString,
        mode: AppMode,
        title: String,
        subtitle: String,
        artworkURLString: String,
        itemIDs: [String] = [],
        updatedAt: Date = .now
    ) {
        self.compositeKey = "\(profileID)::pl::\(playlistID)"
        self.profileID = profileID
        self.playlistID = playlistID
        self.modeRawValue = mode.rawValue
        self.title = title
        self.subtitle = subtitle
        self.artworkURLString = artworkURLString
        self.itemIDs = itemIDs
        self.updatedAt = updatedAt
    }
}

/// Per-profile privacy & history pause flags (independent across Primary, Secondary, and Guest).
@Model
public final class ProfilePrivacyRecord {
    @Attribute(.unique) public var profileID: String
    public var pauseWatchHistory: Bool
    public var pauseMusicHistory: Bool
    public var pauseSearchHistory: Bool
    public var lastWatchedVideoID: String?
    public var lastWatchedPositionSeconds: Double
    public var lastPlayedMusicTrackID: String?
    public var lastPlayedMusicPositionSeconds: Double

    public init(
        profileID: String,
        pauseWatchHistory: Bool = false,
        pauseMusicHistory: Bool = false,
        pauseSearchHistory: Bool = false,
        lastWatchedVideoID: String? = nil,
        lastWatchedPositionSeconds: Double = 0,
        lastPlayedMusicTrackID: String? = nil,
        lastPlayedMusicPositionSeconds: Double = 0
    ) {
        self.profileID = profileID
        self.pauseWatchHistory = pauseWatchHistory
        self.pauseMusicHistory = pauseMusicHistory
        self.pauseSearchHistory = pauseSearchHistory
        self.lastWatchedVideoID = lastWatchedVideoID
        self.lastWatchedPositionSeconds = lastWatchedPositionSeconds
        self.lastPlayedMusicTrackID = lastPlayedMusicTrackID
        self.lastPlayedMusicPositionSeconds = lastPlayedMusicPositionSeconds
    }
}

public enum StreamVaultSchema {
    public static var allModelTypes: [any PersistentModel.Type] {
        [
            WatchHistoryRecord.self,
            MusicHistoryRecord.self,
            SearchHistoryRecord.self,
            SubscriptionRecord.self,
            ProfilePlaylistRecord.self,
            ProfilePrivacyRecord.self
        ]
    }

    public static func makeContainer(inMemory: Bool = false) throws -> ModelContainer {
        let schema = Schema(allModelTypes)
        let config = ModelConfiguration(
            "StreamVaultIsolatedStore",
            schema: schema,
            isStoredInMemoryOnly: inMemory,
            allowsSave: true
        )
        return try ModelContainer(for: schema, configurations: [config])
    }
}
