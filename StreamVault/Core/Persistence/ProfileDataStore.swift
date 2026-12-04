import Foundation
import SwiftData

/// Enforces strict per-profile isolation over SwiftData persistence.
/// No query or deletion can ever cross `profileID` boundaries.
@MainActor
@Observable
public final class ProfileDataStore {
    public let container: ModelContainer
    public let context: ModelContext

    /// Monotonically increasing revision counter so SwiftUI views refresh cleanly after writes.
    public private(set) var dataRevision: Int = 0
    public private(set) var lastDatabaseError: String?

    public init(container: ModelContainer) {
        self.container = container
        self.context = ModelContext(container)
        self.context.autosaveEnabled = true
    }

    private func commitChanges() {
        do {
            try context.save()
            lastDatabaseError = nil
            dataRevision &+= 1
        } catch {
            lastDatabaseError = "Storage error: \(error.localizedDescription)"
        }
    }

    // MARK: - Per-Profile Privacy & Playback Position State

    public func privacyState(for profileID: String) -> ProfilePrivacyRecord {
        let pid = profileID
        let descriptor = FetchDescriptor<ProfilePrivacyRecord>(
            predicate: #Predicate { $0.profileID == pid }
        )
        if let existing = try? context.fetch(descriptor).first {
            return existing
        }
        let created = ProfilePrivacyRecord(profileID: profileID)
        context.insert(created)
        commitChanges()
        return created
    }

    public func setPauseWatchHistory(_ paused: Bool, for profileID: String) {
        let state = privacyState(for: profileID)
        state.pauseWatchHistory = paused
        commitChanges()
    }

    public func setPauseMusicHistory(_ paused: Bool, for profileID: String) {
        let state = privacyState(for: profileID)
        state.pauseMusicHistory = paused
        commitChanges()
    }

    public func setPauseSearchHistory(_ paused: Bool, for profileID: String) {
        let state = privacyState(for: profileID)
        state.pauseSearchHistory = paused
        commitChanges()
    }

    public func saveLastVideoContext(videoID: String, position: Double, for profileID: String) {
        let state = privacyState(for: profileID)
        state.lastWatchedVideoID = videoID
        state.lastWatchedPositionSeconds = max(0, position)
        commitChanges()
    }

    public func saveLastMusicContext(trackID: String, position: Double, for profileID: String) {
        let state = privacyState(for: profileID)
        state.lastPlayedMusicTrackID = trackID
        state.lastPlayedMusicPositionSeconds = max(0, position)
        commitChanges()
    }

    // MARK: - Video Watch History

    public func fetchWatchHistory(
        for profileID: String,
        searchText: String = "",
        ascending: Bool = false
    ) -> [WatchHistoryRecord] {
        let pid = profileID
        let sort = SortDescriptor(\WatchHistoryRecord.watchedAt, order: ascending ? .forward : .reverse)
        let descriptor = FetchDescriptor<WatchHistoryRecord>(
            predicate: #Predicate { $0.profileID == pid },
            sortBy: [sort]
        )
        let rows = (try? context.fetch(descriptor)) ?? []
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return rows }
        return rows.filter {
            $0.title.localizedCaseInsensitiveContains(trimmed) ||
            $0.channelName.localizedCaseInsensitiveContains(trimmed)
        }
    }

    public func savedVideoPosition(videoID: String, for profileID: String) -> TimeInterval {
        let key = "\(profileID)::video::\(videoID)"
        let descriptor = FetchDescriptor<WatchHistoryRecord>(
            predicate: #Predicate { $0.compositeKey == key }
        )
        return (try? context.fetch(descriptor).first?.lastPositionSeconds) ?? 0
    }

    public func recordVideoWatch(
        video: VideoItem,
        positionSeconds: TimeInterval,
        for profileID: String
    ) {
        saveLastVideoContext(videoID: video.id, position: positionSeconds, for: profileID)

        let privacy = privacyState(for: profileID)
        guard !privacy.pauseWatchHistory else { return }

        let key = "\(profileID)::video::\(video.id)"
        let descriptor = FetchDescriptor<WatchHistoryRecord>(
            predicate: #Predicate { $0.compositeKey == key }
        )
        if let existing = try? context.fetch(descriptor).first {
            existing.title = video.title
            existing.channelName = video.channelName
            existing.thumbnailURLString = video.thumbnailURL.absoluteString
            existing.durationSeconds = video.durationSeconds
            existing.lastPositionSeconds = max(0, positionSeconds)
            existing.watchedAt = .now
        } else {
            let record = WatchHistoryRecord(
                profileID: profileID,
                videoID: video.id,
                title: video.title,
                channelID: video.channelID,
                channelName: video.channelName,
                thumbnailURLString: video.thumbnailURL.absoluteString,
                durationSeconds: video.durationSeconds,
                lastPositionSeconds: max(0, positionSeconds),
                watchedAt: .now,
                categoryRawValue: video.category.rawValue,
                sourceKindRawValue: video.sourceKind.rawValue,
                masterStreamURLString: video.masterStreamURL?.absoluteString,
                youTubeVideoID: video.youTubeVideoID
            )
            context.insert(record)
        }
        commitChanges()
    }

    public func deleteWatchHistoryEntry(videoID: String, for profileID: String) {
        let key = "\(profileID)::video::\(videoID)"
        let descriptor = FetchDescriptor<WatchHistoryRecord>(
            predicate: #Predicate { $0.compositeKey == key }
        )
        if let row = try? context.fetch(descriptor).first {
            context.delete(row)
            commitChanges()
        }
    }

    public func clearWatchHistory(for profileID: String, from startDate: Date? = nil, to endDate: Date? = nil) {
        let rows = fetchWatchHistory(for: profileID)
        for row in rows {
            if let start = startDate, row.watchedAt < start { continue }
            if let end = endDate, row.watchedAt > end { continue }
            context.delete(row)
        }
        commitChanges()
    }

    // MARK: - Music History

    public func fetchMusicHistory(
        for profileID: String,
        searchText: String = "",
        ascending: Bool = false
    ) -> [MusicHistoryRecord] {
        let pid = profileID
        let sort = SortDescriptor(\MusicHistoryRecord.playedAt, order: ascending ? .forward : .reverse)
        let descriptor = FetchDescriptor<MusicHistoryRecord>(
            predicate: #Predicate { $0.profileID == pid },
            sortBy: [sort]
        )
        let rows = (try? context.fetch(descriptor)) ?? []
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return rows }
        return rows.filter {
            $0.title.localizedCaseInsensitiveContains(trimmed) ||
            $0.artistName.localizedCaseInsensitiveContains(trimmed) ||
            $0.albumTitle.localizedCaseInsensitiveContains(trimmed)
        }
    }

    public func savedMusicPosition(trackID: String, for profileID: String) -> TimeInterval {
        let key = "\(profileID)::music::\(trackID)"
        let descriptor = FetchDescriptor<MusicHistoryRecord>(
            predicate: #Predicate { $0.compositeKey == key }
        )
        return (try? context.fetch(descriptor).first?.lastPositionSeconds) ?? 0
    }

    public func recordMusicPlay(
        track: MusicTrack,
        positionSeconds: TimeInterval,
        for profileID: String
    ) {
        saveLastMusicContext(trackID: track.id, position: positionSeconds, for: profileID)

        let privacy = privacyState(for: profileID)
        guard !privacy.pauseMusicHistory else { return }

        let key = "\(profileID)::music::\(track.id)"
        let descriptor = FetchDescriptor<MusicHistoryRecord>(
            predicate: #Predicate { $0.compositeKey == key }
        )
        if let existing = try? context.fetch(descriptor).first {
            existing.lastPositionSeconds = max(0, positionSeconds)
            existing.playedAt = .now
        } else {
            let record = MusicHistoryRecord(
                profileID: profileID,
                trackID: track.id,
                title: track.title,
                artistName: track.artistName,
                artistID: track.artistID,
                albumTitle: track.albumTitle,
                albumID: track.albumID,
                artworkURLString: track.artworkURL.absoluteString,
                audioStreamURLString: track.audioStreamURL.absoluteString,
                durationSeconds: track.durationSeconds,
                lastPositionSeconds: max(0, positionSeconds),
                genreRawValue: track.genre.rawValue,
                releaseYear: track.releaseYear,
                playedAt: .now,
                lyrics: track.lyrics
            )
            context.insert(record)
        }
        commitChanges()
    }

    public func deleteMusicHistoryEntry(trackID: String, for profileID: String) {
        let key = "\(profileID)::music::\(trackID)"
        let descriptor = FetchDescriptor<MusicHistoryRecord>(
            predicate: #Predicate { $0.compositeKey == key }
        )
        if let row = try? context.fetch(descriptor).first {
            context.delete(row)
            commitChanges()
        }
    }

    public func clearMusicHistory(for profileID: String, from startDate: Date? = nil, to endDate: Date? = nil) {
        let rows = fetchMusicHistory(for: profileID)
        for row in rows {
            if let start = startDate, row.playedAt < start { continue }
            if let end = endDate, row.playedAt > end { continue }
            context.delete(row)
        }
        commitChanges()
    }

    // MARK: - Search History

    public func fetchSearchHistory(
        for profileID: String,
        mode: AppMode? = nil,
        searchText: String = "",
        ascending: Bool = false
    ) -> [SearchHistoryRecord] {
        let pid = profileID
        let sort = SortDescriptor(\SearchHistoryRecord.searchedAt, order: ascending ? .forward : .reverse)
        let descriptor: FetchDescriptor<SearchHistoryRecord>
        if let mode {
            let modeRaw = mode.rawValue
            descriptor = FetchDescriptor<SearchHistoryRecord>(
                predicate: #Predicate { $0.profileID == pid && $0.modeRawValue == modeRaw },
                sortBy: [sort]
            )
        } else {
            descriptor = FetchDescriptor<SearchHistoryRecord>(
                predicate: #Predicate { $0.profileID == pid },
                sortBy: [sort]
            )
        }
        let rows = (try? context.fetch(descriptor)) ?? []
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return rows }
        return rows.filter { $0.query.localizedCaseInsensitiveContains(trimmed) }
    }

    public func recordSearchQuery(_ query: String, mode: AppMode, for profileID: String) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let privacy = privacyState(for: profileID)
        guard !privacy.pauseSearchHistory else { return }

        let key = "\(profileID)::\(mode.rawValue)::\(trimmed.lowercased())"
        let descriptor = FetchDescriptor<SearchHistoryRecord>(
            predicate: #Predicate { $0.compositeKey == key }
        )
        if let existing = try? context.fetch(descriptor).first {
            existing.query = trimmed
            existing.searchedAt = .now
        } else {
            context.insert(SearchHistoryRecord(profileID: profileID, mode: mode, query: trimmed))
        }
        commitChanges()
    }

    public func deleteSearchHistoryEntry(compositeKey: String) {
        let key = compositeKey
        let descriptor = FetchDescriptor<SearchHistoryRecord>(
            predicate: #Predicate { $0.compositeKey == key }
        )
        if let row = try? context.fetch(descriptor).first {
            context.delete(row)
            commitChanges()
        }
    }

    public func clearSearchHistory(
        for profileID: String,
        mode: AppMode? = nil,
        from startDate: Date? = nil,
        to endDate: Date? = nil
    ) {
        let rows = fetchSearchHistory(for: profileID, mode: mode)
        for row in rows {
            if let start = startDate, row.searchedAt < start { continue }
            if let end = endDate, row.searchedAt > end { continue }
            context.delete(row)
        }
        commitChanges()
    }

    // MARK: - Subscriptions

    public func fetchSubscriptions(for profileID: String, musicOnly: Bool? = nil) -> [SubscriptionRecord] {
        let pid = profileID
        let sort = SortDescriptor(\SubscriptionRecord.subscribedAt, order: .reverse)
        let descriptor = FetchDescriptor<SubscriptionRecord>(
            predicate: #Predicate { $0.profileID == pid },
            sortBy: [sort]
        )
        let rows = (try? context.fetch(descriptor)) ?? []
        guard let musicOnly else { return rows }
        return rows.filter { $0.isMusicCreator == musicOnly }
    }

    public func isSubscribed(channelID: String, for profileID: String) -> Bool {
        let key = "\(profileID)::sub::\(channelID)"
        let descriptor = FetchDescriptor<SubscriptionRecord>(
            predicate: #Predicate { $0.compositeKey == key }
        )
        return ((try? context.fetchCount(descriptor)) ?? 0) > 0
    }

    public func toggleSubscription(channel: ChannelItem, for profileID: String) -> Bool {
        let key = "\(profileID)::sub::\(channel.id)"
        let descriptor = FetchDescriptor<SubscriptionRecord>(
            predicate: #Predicate { $0.compositeKey == key }
        )
        if let existing = try? context.fetch(descriptor).first {
            context.delete(existing)
            commitChanges()
            return false
        } else {
            context.insert(SubscriptionRecord(profileID: profileID, channel: channel))
            commitChanges()
            return true
        }
    }

    public func ensureDefaultSubscriptionsIfEmpty(for profileID: String, defaults channels: [ChannelItem]) {
        guard fetchSubscriptions(for: profileID).isEmpty else { return }
        for channel in channels {
            context.insert(SubscriptionRecord(profileID: profileID, channel: channel))
        }
        commitChanges()
    }

    // MARK: - Playlists

    public func fetchPlaylists(for profileID: String, mode: AppMode) -> [ProfilePlaylistRecord] {
        let pid = profileID
        let modeRaw = mode.rawValue
        let sort = SortDescriptor(\ProfilePlaylistRecord.updatedAt, order: .reverse)
        let descriptor = FetchDescriptor<ProfilePlaylistRecord>(
            predicate: #Predicate { $0.profileID == pid && $0.modeRawValue == modeRaw },
            sortBy: [sort]
        )
        return (try? context.fetch(descriptor)) ?? []
    }

    public func createPlaylist(
        title: String,
        subtitle: String,
        mode: AppMode,
        artworkURLString: String,
        initialItemIDs: [String] = [],
        for profileID: String
    ) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let record = ProfilePlaylistRecord(
            profileID: profileID,
            mode: mode,
            title: trimmed,
            subtitle: subtitle,
            artworkURLString: artworkURLString,
            itemIDs: initialItemIDs
        )
        context.insert(record)
        commitChanges()
    }

    public func addItem(_ itemID: String, toPlaylist compositeKey: String) {
        let key = compositeKey
        let descriptor = FetchDescriptor<ProfilePlaylistRecord>(
            predicate: #Predicate { $0.compositeKey == key }
        )
        if let playlist = try? context.fetch(descriptor).first {
            if !playlist.itemIDs.contains(itemID) {
                playlist.itemIDs.append(itemID)
                playlist.updatedAt = .now
                commitChanges()
            }
        }
    }

    public func deletePlaylist(compositeKey: String) {
        let key = compositeKey
        let descriptor = FetchDescriptor<ProfilePlaylistRecord>(
            predicate: #Predicate { $0.compositeKey == key }
        )
        if let playlist = try? context.fetch(descriptor).first {
            context.delete(playlist)
            commitChanges()
        }
    }

    // MARK: - Full Profile Wipe (Isolated)

    public func clearAllData(for profileID: String) {
        clearWatchHistory(for: profileID)
        clearMusicHistory(for: profileID)
        clearSearchHistory(for: profileID)
        for sub in fetchSubscriptions(for: profileID) {
            context.delete(sub)
        }
        for pl in fetchPlaylists(for: profileID, mode: .video) + fetchPlaylists(for: profileID, mode: .music) {
            context.delete(pl)
        }
        let privacy = privacyState(for: profileID)
        privacy.lastWatchedVideoID = nil
        privacy.lastWatchedPositionSeconds = 0
        privacy.lastPlayedMusicTrackID = nil
        privacy.lastPlayedMusicPositionSeconds = 0
        commitChanges()
    }
}
