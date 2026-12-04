import Foundation
import SwiftUI

/// Navigation destinations pushed onto each mode's independent NavigationStack.
/// Enables native iOS left-edge interactive swipe-back gestures everywhere.
public enum ModeRoute: Hashable {
    case search
    case channel(ChannelItem)
    case album(MusicAlbum)
    case playlist(MediaPlaylist)
}

/// Persistent per-mode search state so opening any video, song, channel, album, or playlist
/// and pressing Back / swiping from the left edge returns to the EXACT search query,
/// loaded results, filters, sort option, and scroll anchor without re-fetching or redirecting to Home.
@MainActor
@Observable
public final class ModeSearchState {
    public let mode: AppMode
    public var queryText: String = ""
    public var hasSubmitted: Bool = false
    public var isSearching: Bool = false
    public var searchError: String?
    public var sortOption: SearchSortOption = .relevance
    public var videoFilter: VideoSearchFilter = .all
    public var musicFilter: MusicSearchFilter = .all
    public var lastLoadedQuery: String = ""
    public var lastScrolledItemID: String?

    // Video results
    public var videoResults: [VideoItem] = []
    public var videoChannels: [ChannelItem] = []
    public var videoPlaylists: [MediaPlaylist] = []

    // Music / साVAN results
    public var musicTracks: [MusicTrack] = []
    public var musicArtists: [ChannelItem] = []
    public var musicAlbums: [MusicAlbum] = []
    public var musicPlaylists: [MediaPlaylist] = []

    public init(mode: AppMode) {
        self.mode = mode
    }

    public func clearResults() {
        hasSubmitted = false
        searchError = nil
        lastLoadedQuery = ""
        lastScrolledItemID = nil
        videoResults = []
        videoChannels = []
        videoPlaylists = []
        musicTracks = []
        musicArtists = []
        musicAlbums = []
        musicPlaylists = []
    }
}
