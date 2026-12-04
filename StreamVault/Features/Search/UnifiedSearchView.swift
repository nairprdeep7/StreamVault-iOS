import SwiftUI

/// Native pushed Search view with 100% Search Result, Filter, Sort & Scroll Position preservation.
/// - Pushed onto each mode's independent NavigationStack (native iOS left-edge swipe back!).
/// - NEVER dismisses itself when opening a video, song, channel, album, or playlist, so
///   pressing Back or swiping from the left edge always returns to the exact preserved results
///   without re-fetching or redirecting to Home.
public struct UnifiedSearchView: View {
    @Environment(\.svPalette) private var palette
    @Environment(AppEnvironment.self) private var env

    let mode: AppMode
    @FocusState private var isFieldFocused: Bool

    public init(mode: AppMode) {
        self.mode = mode
    }

    public var body: some View {
        let state = env.searchState(for: mode)
        @Bindable var bindState = state
        let profileID = env.accountManager.activeProfile.id
        let _ = env.profileStore.dataRevision
        let recentSearches = env.profileStore.fetchSearchHistory(for: profileID, mode: mode)
        let suggestions = env.catalog.searchSuggestions(for: state.queryText, mode: mode)

        VStack(spacing: 0) {
            // Search Input Bar
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(palette.accent)
                TextField(searchPlaceholder, text: $bindState.queryText)
                    .focused($isFieldFocused)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .foregroundStyle(palette.textPrimary)
                    .onSubmit {
                        Task { await performSearch(state: state, recordHistory: true) }
                    }

                if !state.queryText.isEmpty {
                    Button {
                        state.queryText = ""
                        state.clearResults()
                        isFieldFocused = true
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
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(palette.border, lineWidth: 1))
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 10)

            if state.hasSubmitted {
                filterAndSortBar(state: state)
            }

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 16) {
                        if let searchError = state.searchError {
                            ErrorRetryBanner(title: "Search Error", message: searchError) {
                                Task { await performSearch(state: state, recordHistory: false) }
                            }
                        }

                        if state.isSearching {
                            HStack(spacing: 10) {
                                ProgressView().tint(palette.accent)
                                Text("Searching \(mode.displayName)…")
                                    .font(.subheadline)
                                    .foregroundStyle(palette.textSecondary)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 36)
                        } else if !state.hasSubmitted {
                            if !state.queryText.trimmingCharacters(in: .whitespaces).isEmpty && !suggestions.isEmpty {
                                SectionHeaderRow(title: "Suggestions")
                                ForEach(suggestions, id: \.self) { suggestion in
                                    Button {
                                        state.queryText = suggestion
                                        Task { await performSearch(state: state, recordHistory: true) }
                                    } label: {
                                        HStack(spacing: 12) {
                                            Image(systemName: "magnifyingglass").foregroundStyle(palette.accent)
                                            Text(suggestion).font(.subheadline).foregroundStyle(palette.textPrimary)
                                            Spacer()
                                            Image(systemName: "arrow.up.left").font(.caption).foregroundStyle(palette.textTertiary)
                                        }
                                        .padding(.vertical, 8)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }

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
                                            state.queryText = entry.query
                                            Task { await performSearch(state: state, recordHistory: true) }
                                        } label: {
                                            HStack(spacing: 12) {
                                                Image(systemName: "clock").foregroundStyle(palette.textSecondary)
                                                Text(entry.query).font(.subheadline).foregroundStyle(palette.textPrimary)
                                                Spacer()
                                            }
                                        }
                                        .buttonStyle(.plain)

                                        Button {
                                            env.profileStore.deleteSearchHistoryEntry(compositeKey: entry.compositeKey)
                                        } label: {
                                            Image(systemName: "xmark").font(.caption).foregroundStyle(palette.textTertiary)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                    .padding(.vertical, 6)
                                }
                            } else if state.queryText.isEmpty {
                                SectionHeaderRow(title: "Popular Searches")
                                ForEach(suggestions, id: \.self) { item in
                                    Button {
                                        state.queryText = item
                                        Task { await performSearch(state: state, recordHistory: true) }
                                    } label: {
                                        HStack(spacing: 10) {
                                            Image(systemName: "sparkles").foregroundStyle(palette.accent)
                                            Text(item).font(.subheadline).foregroundStyle(palette.textPrimary)
                                            Spacer()
                                        }
                                        .padding(.vertical, 8)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        } else if mode == .video {
                            videoSearchResultsSection(state: state)
                        } else {
                            audioSearchResultsSection(state: state)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 108)
                }
                .onAppear {
                    if !state.hasSubmitted && state.queryText.isEmpty {
                        isFieldFocused = true
                    } else if let anchor = state.lastScrolledItemID {
                        DispatchQueue.main.async {
                            proxy.scrollTo(anchor, anchor: .center)
                        }
                    }
                }
            }
        }
        .background(palette.canvas.ignoresSafeArea())
        .navigationTitle("Search \(mode.displayName)")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: state.videoFilter) { _, _ in
            if state.hasSubmitted { Task { await performSearch(state: state, recordHistory: false) } }
        }
        .onChange(of: state.musicFilter) { _, _ in
            if state.hasSubmitted { Task { await performSearch(state: state, recordHistory: false) } }
        }
        .onChange(of: state.sortOption) { _, _ in
            if state.hasSubmitted { Task { await performSearch(state: state, recordHistory: false) } }
        }
    }

    private var searchPlaceholder: String {
        switch mode {
        case .video: return "Search videos, channels, playlists"
        case .music: return "Search full-length songs, artists, albums"
        case .saavan: return "Search Hindi, Punjabi, English, Asian & global songs"
        }
    }

    private func filterAndSortBar(state: ModeSearchState) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                if mode == .video {
                    ForEach(VideoSearchFilter.allCases) { filter in
                        chip(filter.rawValue, selected: state.videoFilter == filter) {
                            state.videoFilter = filter
                        }
                    }
                } else {
                    ForEach(MusicSearchFilter.allCases) { filter in
                        chip(filter.rawValue, selected: state.musicFilter == filter) {
                            state.musicFilter = filter
                        }
                    }
                }

                Divider().frame(height: 20)

                Menu {
                    ForEach(SearchSortOption.allCases) { option in
                        Button {
                            state.sortOption = option
                        } label: {
                            HStack {
                                Text(option.rawValue)
                                if state.sortOption == option { Image(systemName: "checkmark") }
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.up.arrow.down")
                        Text(state.sortOption.rawValue)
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
    private func videoSearchResultsSection(state: ModeSearchState) -> some View {
        let total = state.videoResults.count + state.videoChannels.count + state.videoPlaylists.count
        if total == 0 {
            EmptyCollectionCard(
                icon: "magnifyingglass",
                title: "No Video Results for \"\(state.queryText)\"",
                subtitle: "Try different keywords or broaden your filter.",
                actionTitle: "Reset Filter"
            ) {
                state.videoFilter = .all
            }
        } else {
            if !state.videoChannels.isEmpty {
                SectionHeaderRow(title: "Channels")
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 12) {
                        ForEach(state.videoChannels) { ch in
                            ChannelChipCard(channel: ch) {
                                state.lastScrolledItemID = ch.id
                                env.openChannel(ch, in: .video)
                            }
                        }
                    }
                }
            }

            if !state.videoResults.isEmpty {
                SectionHeaderRow(title: "Videos", subtitle: "\(state.videoResults.count) results (Shorts excluded)")
                ForEach(state.videoResults) { video in
                    VideoFeedCard(
                        video: video,
                        onTap: {
                            // Preserve exact search results & scroll position (do NOT pop/dismiss search!)
                            state.lastScrolledItemID = video.id
                            env.playback.playVideo(video)
                        },
                        onChannelTap: {
                            state.lastScrolledItemID = video.id
                            let ch = ChannelItem(
                                id: video.channelID,
                                name: video.channelName,
                                handle: "@\(video.channelName.lowercased().replacingOccurrences(of: " ", with: ""))",
                                avatarURL: video.channelAvatarURL ?? video.thumbnailURL,
                                subscriberCountText: "Creator Channel",
                                descriptionText: "",
                                isMusicCreator: false
                            )
                            env.openChannel(ch, in: .video)
                        }
                    )
                    .id(video.id)
                }
            }

            if !state.videoPlaylists.isEmpty {
                SectionHeaderRow(title: "Playlists")
                ForEach(state.videoPlaylists) { pl in
                    Button {
                        state.lastScrolledItemID = pl.id
                        env.openPlaylist(pl, in: .video)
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
                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(palette.textTertiary)
                        }
                        .padding(10)
                        .background(palette.card)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .id(pl.id)
                }
            }
        }
    }

    @ViewBuilder
    private func audioSearchResultsSection(state: ModeSearchState) -> some View {
        let engine = mode == .saavan ? env.playback.saavanEngine : env.playback.musicEngine
        let total = state.musicTracks.count + state.musicArtists.count + state.musicAlbums.count + state.musicPlaylists.count

        if total == 0 {
            EmptyCollectionCard(
                icon: "music.note",
                title: "No Results for \"\(state.queryText)\"",
                subtitle: mode == .saavan
                    ? "No matching tracks were returned by the live साVAN API. Check spelling or endpoint settings."
                    : "Try another song title, artist name, or album.",
                actionTitle: "Reset Filter"
            ) {
                state.musicFilter = .all
            }
        } else {
            if !state.musicTracks.isEmpty {
                SectionHeaderRow(title: "Songs", subtitle: "\(state.musicTracks.count) tracks")
                ForEach(state.musicTracks) { track in
                    MusicTrackRow(
                        track: track,
                        isCurrentTrack: engine.currentTrack?.id == track.id,
                        isPlaying: engine.isPlaying,
                        onPlay: {
                            // Keep Search Results screen alive on the NavigationStack!
                            state.lastScrolledItemID = track.id
                            if mode == .saavan {
                                env.playback.playSaavan(track: track, inQueue: state.musicTracks)
                                env.playback.saavanEngine.isFullPlayerPresented = true
                            } else {
                                env.playback.playMusic(track: track, inQueue: state.musicTracks)
                                env.playback.musicEngine.isFullPlayerPresented = true
                            }
                        },
                        onAddToQueue: {
                            engine.addToQueue(track)
                        }
                    )
                    .id(track.id)
                }
            }

            if !state.musicArtists.isEmpty {
                SectionHeaderRow(title: "Artists")
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 12) {
                        ForEach(state.musicArtists) { artist in
                            ChannelChipCard(channel: artist) {
                                state.lastScrolledItemID = artist.id
                                env.openChannel(artist, in: mode)
                            }
                        }
                    }
                }
            }

            if !state.musicAlbums.isEmpty {
                SectionHeaderRow(title: "Albums")
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 14) {
                        ForEach(state.musicAlbums) { album in
                            MusicAlbumCard(album: album) {
                                state.lastScrolledItemID = album.id
                                env.openAlbum(album, in: mode)
                            }
                        }
                    }
                }
            }

            if !state.musicPlaylists.isEmpty {
                SectionHeaderRow(title: "Playlists")
                ForEach(state.musicPlaylists) { pl in
                    Button {
                        state.lastScrolledItemID = pl.id
                        env.openPlaylist(pl, in: mode)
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
                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(palette.textTertiary)
                        }
                        .padding(10)
                        .background(palette.card)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .id(pl.id)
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

    private func performSearch(state: ModeSearchState, recordHistory: Bool) async {
        let trimmed = state.queryText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let profileID = env.accountManager.activeProfile.id
        if recordHistory {
            env.profileStore.recordSearchQuery(trimmed, mode: mode, for: profileID)
        }

        state.hasSubmitted = true
        state.isSearching = true
        state.searchError = nil
        state.lastLoadedQuery = trimmed
        isFieldFocused = false

        do {
            switch mode {
            case .video:
                let token = await env.accountManager.validAccessToken(for: env.accountManager.activeProfile)
                let result = try await env.catalog.searchVideoMode(
                    query: trimmed,
                    filter: state.videoFilter,
                    sort: state.sortOption,
                    accessToken: token
                )
                state.videoResults = result.videos
                state.videoChannels = result.channels
                state.videoPlaylists = result.playlists

            case .music:
                let result = try await env.catalog.searchMusicMode(
                    query: trimmed,
                    filter: state.musicFilter,
                    sort: state.sortOption
                )
                state.musicTracks = result.tracks
                state.musicArtists = result.artists
                state.musicAlbums = result.albums
                state.musicPlaylists = result.playlists

            case .saavan:
                let result = try await env.catalog.searchSaavanMode(
                    query: trimmed,
                    filter: state.musicFilter,
                    sort: state.sortOption
                )
                state.musicTracks = result.tracks
                state.musicArtists = result.artists
                state.musicAlbums = result.albums
                state.musicPlaylists = result.playlists
            }
        } catch {
            state.searchError = error.localizedDescription
        }
        state.isSearching = false
    }
}
