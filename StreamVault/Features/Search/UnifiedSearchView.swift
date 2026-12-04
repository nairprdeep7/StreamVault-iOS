import SwiftUI

/// Complete mode-aware Search experience:
/// - Video Mode: Videos, Channels, Creators, Playlists (Shorts excluded)
/// - Music Mode: Songs, Artists, Albums, Music Channels, Playlists
/// Features live suggestions, profile-isolated recent search history, filters, sorting, and error recovery.
public struct UnifiedSearchView: View {
    @Environment(\.svPalette) private var palette
    @Environment(\.dismiss) private var dismiss
    @Environment(AppEnvironment.self) private var env

    @State private var queryText: String = ""
    @State private var hasSubmitted: Bool = false
    @State private var isSearching: Bool = false
    @State private var searchError: String?
    @State private var sortOption: SearchSortOption = .relevance
    @State private var videoFilter: VideoSearchFilter = .all
    @State private var musicFilter: MusicSearchFilter = .all

    @State private var videoResults: [VideoItem] = []
    @State private var videoChannels: [ChannelItem] = []
    @State private var videoPlaylists: [MediaPlaylist] = []

    @State private var musicTracks: [MusicTrack] = []
    @State private var musicArtists: [ChannelItem] = []
    @State private var musicAlbums: [MusicAlbum] = []
    @State private var musicPlaylists: [MediaPlaylist] = []

    @FocusState private var isFieldFocused: Bool

    public init() {}

    public var body: some View {
        let mode = env.playback.currentMode
        let profileID = env.accountManager.activeProfile.id
        let _ = env.profileStore.dataRevision
        let recentSearches = env.profileStore.fetchSearchHistory(for: profileID, mode: mode)
        let suggestions = env.catalog.searchSuggestions(for: queryText, mode: mode)

        NavigationStack {
            VStack(spacing: 0) {
                // Search Input Bar
                HStack(spacing: 10) {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(palette.accent)
                        TextField(
                            mode == .video ? "Search videos, channels, playlists" : "Search songs, artists, albums",
                            text: $queryText
                        )
                        .focused($isFieldFocused)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.search)
                        .foregroundStyle(palette.textPrimary)
                        .onSubmit {
                            Task { await performSearch() }
                        }

                        if !queryText.isEmpty {
                            Button {
                                queryText = ""
                                hasSubmitted = false
                                searchError = nil
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(palette.textTertiary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(palette.card)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(palette.border, lineWidth: 1)
                    )

                    Button("Cancel") { dismiss() }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(palette.accent)
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 10)

                // Filter & Sort Strip
                if hasSubmitted {
                    filterAndSortBar(mode: mode)
                }

                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 16) {
                        if let searchError {
                            ErrorRetryBanner(title: "Search Error", message: searchError) {
                                Task { await performSearch() }
                            }
                        }

                        if isSearching {
                            HStack(spacing: 10) {
                                ProgressView().tint(palette.accent)
                                Text("Searching \(mode == .video ? "Video Mode" : "Music Mode")…")
                                    .font(.subheadline)
                                    .foregroundStyle(palette.textSecondary)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 36)
                        } else if !hasSubmitted {
                            // Live suggestions
                            if !queryText.trimmingCharacters(in: .whitespaces).isEmpty && !suggestions.isEmpty {
                                SectionHeaderRow(title: "Suggestions")
                                ForEach(suggestions, id: \.self) { suggestion in
                                    Button {
                                        queryText = suggestion
                                        Task { await performSearch() }
                                    } label: {
                                        HStack(spacing: 12) {
                                            Image(systemName: "magnifyingglass")
                                                .foregroundStyle(palette.accent)
                                            Text(suggestion)
                                                .font(.subheadline)
                                                .foregroundStyle(palette.textPrimary)
                                            Spacer()
                                            Image(systemName: "arrow.up.left")
                                                .font(.caption)
                                                .foregroundStyle(palette.textTertiary)
                                        }
                                        .padding(.vertical, 8)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }

                            // Recent profile-isolated searches
                            if !recentSearches.isEmpty {
                                SectionHeaderRow(
                                    title: "Recent Searches (\(env.accountManager.activeProfile.displayName))",
                                    trailingLabel: "Clear",
                                    trailingAction: {
                                        env.profileStore.clearSearchHistory(for: profileID, mode: mode)
                                    }
                                )
                                ForEach(recentSearches.prefix(10), id: \.compositeKey) { entry in
                                    HStack(spacing: 12) {
                                        Button {
                                            queryText = entry.query
                                            Task { await performSearch() }
                                        } label: {
                                            HStack(spacing: 12) {
                                                Image(systemName: "clock")
                                                    .foregroundStyle(palette.textSecondary)
                                                Text(entry.query)
                                                    .font(.subheadline)
                                                    .foregroundStyle(palette.textPrimary)
                                                Spacer()
                                            }
                                        }
                                        .buttonStyle(.plain)

                                        Button {
                                            env.profileStore.deleteSearchHistoryEntry(compositeKey: entry.compositeKey)
                                        } label: {
                                            Image(systemName: "xmark")
                                                .font(.caption)
                                                .foregroundStyle(palette.textTertiary)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                    .padding(.vertical, 6)
                                }
                            } else if queryText.isEmpty {
                                SectionHeaderRow(title: "Popular Searches")
                                ForEach(suggestions, id: \.self) { item in
                                    Button {
                                        queryText = item
                                        Task { await performSearch() }
                                    } label: {
                                        HStack(spacing: 10) {
                                            Image(systemName: "sparkles")
                                                .foregroundStyle(palette.accent)
                                            Text(item)
                                                .font(.subheadline)
                                                .foregroundStyle(palette.textPrimary)
                                            Spacer()
                                        }
                                        .padding(.vertical, 8)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        } else if mode == .video {
                            videoSearchResultsSection()
                        } else {
                            musicSearchResultsSection()
                        }
                    }
                    .padding(16)
                }
            }
            .background(palette.canvas.ignoresSafeArea())
            .onAppear {
                isFieldFocused = true
            }
            .onChange(of: videoFilter) { _, _ in
                if hasSubmitted { Task { await performSearch(recordHistory: false) } }
            }
            .onChange(of: musicFilter) { _, _ in
                if hasSubmitted { Task { await performSearch(recordHistory: false) } }
            }
            .onChange(of: sortOption) { _, _ in
                if hasSubmitted { Task { await performSearch(recordHistory: false) } }
            }
        }
    }

    private func filterAndSortBar(mode: AppMode) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                if mode == .video {
                    ForEach(VideoSearchFilter.allCases) { filter in
                        chip(filter.rawValue, selected: videoFilter == filter) {
                            videoFilter = filter
                        }
                    }
                } else {
                    ForEach(MusicSearchFilter.allCases) { filter in
                        chip(filter.rawValue, selected: musicFilter == filter) {
                            musicFilter = filter
                        }
                    }
                }

                Divider().frame(height: 20)

                Menu {
                    ForEach(SearchSortOption.allCases) { option in
                        Button {
                            sortOption = option
                        } label: {
                            HStack {
                                Text(option.rawValue)
                                if sortOption == option {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.up.arrow.down")
                        Text(sortOption.rawValue)
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(palette.accent)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(palette.accentSubtle)
                    .clipShape(Capsule())
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 10)
        }
    }

    @ViewBuilder
    private func videoSearchResultsSection() -> some View {
        let total = videoResults.count + videoChannels.count + videoPlaylists.count
        if total == 0 {
            EmptyCollectionCard(
                icon: "magnifyingglass",
                title: "No Video Results for \"\(queryText)\"",
                subtitle: "Try different keywords or broaden your filter.",
                actionTitle: "Reset Filter"
            ) {
                videoFilter = .all
            }
        } else {
            if !videoChannels.isEmpty {
                SectionHeaderRow(title: "Channels")
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 12) {
                        ForEach(videoChannels) { ch in
                            ChannelChipCard(channel: ch) {
                                dismiss()
                                env.activeChannelSheet = ch
                            }
                        }
                    }
                }
            }

            if !videoResults.isEmpty {
                SectionHeaderRow(title: "Videos", subtitle: "\(videoResults.count) results (Shorts excluded)")
                ForEach(videoResults) { video in
                    VideoFeedCard(video: video) {
                        dismiss()
                        env.playback.playVideo(video)
                    }
                }
            }

            if !videoPlaylists.isEmpty {
                SectionHeaderRow(title: "Playlists")
                ForEach(videoPlaylists) { pl in
                    Button {
                        if let first = pl.videoItems.first {
                            dismiss()
                            env.playback.playVideo(first)
                        }
                    } label: {
                        HStack(spacing: 12) {
                            CachedAsyncImage(url: pl.artworkURL) { palette.card }
                                .frame(width: 64, height: 48)
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(pl.title).font(.subheadline.weight(.semibold)).foregroundStyle(palette.textPrimary)
                                Text(pl.subtitle).font(.caption).foregroundStyle(palette.textSecondary).lineLimit(1)
                            }
                            Spacer()
                        }
                        .padding(10)
                        .background(palette.card)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    @ViewBuilder
    private func musicSearchResultsSection() -> some View {
        let total = musicTracks.count + musicArtists.count + musicAlbums.count + musicPlaylists.count
        if total == 0 {
            EmptyCollectionCard(
                icon: "music.note",
                title: "No Music Results for \"\(queryText)\"",
                subtitle: "Try another song title, artist name, or album.",
                actionTitle: "Reset Filter"
            ) {
                musicFilter = .all
            }
        } else {
            if !musicTracks.isEmpty {
                SectionHeaderRow(title: "Songs", subtitle: "\(musicTracks.count) audio tracks")
                ForEach(musicTracks) { track in
                    MusicTrackRow(
                        track: track,
                        isCurrentTrack: env.playback.musicEngine.currentTrack?.id == track.id,
                        isPlaying: env.playback.musicEngine.isPlaying,
                        onPlay: {
                            env.playback.playMusic(track: track, inQueue: musicTracks)
                            dismiss()
                        },
                        onAddToQueue: {
                            env.playback.musicEngine.addToQueue(track)
                        }
                    )
                }
            }

            if !musicArtists.isEmpty {
                SectionHeaderRow(title: "Artists & Music Channels")
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 12) {
                        ForEach(musicArtists) { artist in
                            ChannelChipCard(channel: artist) {
                                dismiss()
                                env.activeChannelSheet = artist
                            }
                        }
                    }
                }
            }

            if !musicAlbums.isEmpty {
                SectionHeaderRow(title: "Albums")
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 14) {
                        ForEach(musicAlbums) { album in
                            MusicAlbumCard(album: album) {
                                if let first = album.tracks.first {
                                    env.playback.playMusic(track: first, inQueue: album.tracks)
                                    dismiss()
                                }
                            }
                        }
                    }
                }
            }

            if !musicPlaylists.isEmpty {
                SectionHeaderRow(title: "Music Playlists")
                ForEach(musicPlaylists) { pl in
                    Button {
                        if let first = pl.musicTracks.first {
                            env.playback.playMusic(track: first, inQueue: pl.musicTracks)
                            dismiss()
                        }
                    } label: {
                        HStack(spacing: 12) {
                            CachedAsyncImage(url: pl.artworkURL) { palette.card }
                                .frame(width: 52, height: 52)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(pl.title).font(.subheadline.weight(.semibold)).foregroundStyle(palette.textPrimary)
                                Text(pl.subtitle).font(.caption).foregroundStyle(palette.textSecondary).lineLimit(1)
                            }
                            Spacer()
                        }
                        .padding(10)
                        .background(palette.card)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func chip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(selected ? palette.accent : palette.card)
                .foregroundStyle(selected ? .white : palette.textPrimary)
                .clipShape(Capsule())
                .overlay(Capsule().stroke(selected ? palette.accent : palette.border, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func performSearch(recordHistory: Bool = true) async {
        let trimmed = queryText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let mode = env.playback.currentMode
        let profileID = env.accountManager.activeProfile.id
        if recordHistory {
            env.profileStore.recordSearchQuery(trimmed, mode: mode, for: profileID)
        }

        hasSubmitted = true
        isSearching = true
        searchError = nil
        isFieldFocused = false

        do {
            if mode == .video {
                let token = await env.accountManager.validAccessToken(for: env.accountManager.activeProfile)
                let result = try await env.catalog.searchVideoMode(
                    query: trimmed,
                    filter: videoFilter,
                    sort: sortOption,
                    accessToken: token
                )
                videoResults = result.videos
                videoChannels = result.channels
                videoPlaylists = result.playlists
            } else {
                let result = try await env.catalog.searchMusicMode(
                    query: trimmed,
                    filter: musicFilter,
                    sort: sortOption
                )
                musicTracks = result.tracks
                musicArtists = result.artists
                musicAlbums = result.albums
                musicPlaylists = result.playlists
            }
        } catch {
            searchError = error.localizedDescription
        }
        isSearching = false
    }
}
