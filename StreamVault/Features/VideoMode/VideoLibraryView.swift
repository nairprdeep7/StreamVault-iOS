import SwiftUI

/// Video Mode Library:
/// - Watch History (CENTRAL location for previously watched videos)
/// - Search History
/// - Playlists
/// Intentionally omits Liked Videos, Watch Later, and Recently Watched.
public struct VideoLibraryView: View {
    @Environment(\.svPalette) private var palette
    @Environment(AppEnvironment.self) private var env

    @State private var isHistoryManagerPresented: Bool = false
    @State private var isNewPlaylistAlertPresented: Bool = false
    @State private var newPlaylistTitle: String = ""

    public init() {}

    public var body: some View {
        let _ = env.profileStore.dataRevision
        let profileID = env.accountManager.activeProfile.id
        let watchHistory = env.profileStore.fetchWatchHistory(for: profileID)
        let searchHistory = env.profileStore.fetchSearchHistory(for: profileID, mode: .video)
        let userPlaylists = env.profileStore.fetchPlaylists(for: profileID, mode: .video)

        ScrollView {
            LazyVStack(alignment: .leading, spacing: 24) {
                // Central Watch History Section
                VStack(alignment: .leading, spacing: 12) {
                    SectionHeaderRow(
                        title: "Watch History",
                        subtitle: "\(watchHistory.count) watched videos • \(env.accountManager.activeProfile.displayName)",
                        trailingLabel: "Manage",
                        trailingAction: { isHistoryManagerPresented = true }
                    )

                    if watchHistory.isEmpty {
                        EmptyCollectionCard(
                            icon: "clock.arrow.circlepath",
                            title: "Your Watch History is Empty",
                            subtitle: "Videos you play in this profile appear here with saved playback positions.",
                            actionTitle: "Browse Videos"
                        ) {
                            env.playback.selectedTab = .home
                        }
                    } else {
                        ForEach(watchHistory.prefix(6), id: \.compositeKey) { entry in
                            watchHistoryRow(entry, profileID: profileID)
                        }
                    }
                }

                // Video Search History Section
                VStack(alignment: .leading, spacing: 12) {
                    SectionHeaderRow(
                        title: "Search History",
                        subtitle: "Recent Video Mode searches for this profile",
                        trailingLabel: searchHistory.isEmpty ? nil : "Clear",
                        trailingAction: searchHistory.isEmpty ? nil : {
                            env.profileStore.clearSearchHistory(for: profileID, mode: .video)
                        }
                    )

                    if searchHistory.isEmpty {
                        Text("No recent video searches recorded for this profile.")
                            .font(.subheadline)
                            .foregroundStyle(palette.textSecondary)
                            .padding(14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(palette.card)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    } else {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(searchHistory.prefix(12), id: \.compositeKey) { item in
                                    HStack(spacing: 6) {
                                        Image(systemName: "magnifyingglass")
                                            .font(.caption2)
                                            .foregroundStyle(palette.accent)
                                        Text(item.query)
                                            .font(.caption.weight(.medium))
                                            .foregroundStyle(palette.textPrimary)
                                        Button {
                                            env.profileStore.deleteSearchHistoryEntry(compositeKey: item.compositeKey)
                                        } label: {
                                            Image(systemName: "xmark")
                                                .font(.caption2)
                                                .foregroundStyle(palette.textTertiary)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .background(palette.card)
                                    .clipShape(Capsule())
                                    .overlay(Capsule().stroke(palette.border, lineWidth: 1))
                                }
                            }
                        }
                    }
                }

                // Playlists Section
                VStack(alignment: .leading, spacing: 12) {
                    SectionHeaderRow(
                        title: "Playlists",
                        subtitle: "Profile playlists & curated collections",
                        trailingLabel: "+ New Playlist",
                        trailingAction: { isNewPlaylistAlertPresented = true }
                    )

                    ForEach(userPlaylists, id: \.compositeKey) { playlist in
                        HStack(spacing: 12) {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(palette.accentSubtle)
                                .frame(width: 58, height: 58)
                                .overlay {
                                    Image(systemName: "list.and.film")
                                        .font(.title3)
                                        .foregroundStyle(palette.accent)
                                }

                            VStack(alignment: .leading, spacing: 3) {
                                Text(playlist.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(palette.textPrimary)
                                Text("\(playlist.itemIDs.count) videos • \(playlist.subtitle)")
                                    .font(.caption)
                                    .foregroundStyle(palette.textSecondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Button {
                                env.profileStore.deletePlaylist(compositeKey: playlist.compositeKey)
                            } label: {
                                Image(systemName: "trash")
                                    .font(.caption)
                                    .foregroundStyle(palette.textTertiary)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(12)
                        .background(palette.card)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }

                    ForEach(env.catalog.builtInVideoPlaylists) { playlist in
                        Button {
                            if let first = playlist.videoItems.first {
                                env.playback.playVideo(first)
                            }
                        } label: {
                            HStack(spacing: 12) {
                                CachedAsyncImage(url: playlist.artworkURL) {
                                    palette.elevatedCard
                                }
                                .frame(width: 72, height: 52)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                                VStack(alignment: .leading, spacing: 3) {
                                    Text(playlist.title)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(palette.textPrimary)
                                    Text("\(playlist.itemCount) videos • \(playlist.subtitle)")
                                        .font(.caption)
                                        .foregroundStyle(palette.textSecondary)
                                        .lineLimit(2)
                                }
                                Spacer()
                                Image(systemName: "play.circle.fill")
                                    .font(.title2)
                                    .foregroundStyle(palette.accent)
                            }
                            .padding(12)
                            .background(palette.card)
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 96)
        }
        .sheet(isPresented: $isHistoryManagerPresented) {
            HistoryManagementView(initialTab: .video)
                .environment(\.svPalette, palette)
        }
        .alert("New Video Playlist", isPresented: $isNewPlaylistAlertPresented) {
            TextField("Playlist name", text: $newPlaylistTitle)
            Button("Create") {
                env.profileStore.createPlaylist(
                    title: newPlaylistTitle,
                    subtitle: "Custom Video Playlist",
                    mode: .video,
                    artworkURLString: "",
                    for: profileID
                )
                newPlaylistTitle = ""
            }
            Button("Cancel", role: .cancel) { newPlaylistTitle = "" }
        }
    }

    private func watchHistoryRow(_ entry: WatchHistoryRecord, profileID: String) -> some View {
        let progress = entry.durationSeconds > 0 ? min(1, entry.lastPositionSeconds / entry.durationSeconds) : 0
        return HStack(spacing: 12) {
            Button {
                let video = env.catalog.video(byID: entry.videoID) ?? VideoItem(
                    id: entry.videoID,
                    title: entry.title,
                    channelID: entry.channelID,
                    channelName: entry.channelName,
                    thumbnailURL: URL(string: entry.thumbnailURLString) ?? URL(string: "https://picsum.photos/320/180")!,
                    durationSeconds: entry.durationSeconds,
                    viewCountText: "Watch History",
                    publishedAt: entry.watchedAt,
                    descriptionText: "",
                    category: VideoCategory(rawValue: entry.categoryRawValue) ?? .trending,
                    sourceKind: VideoSourceKind(rawValue: entry.sourceKindRawValue) ?? .nativeAuthorisedHLS,
                    masterStreamURL: entry.masterStreamURLString.flatMap(URL.init(string:)),
                    youTubeVideoID: entry.youTubeVideoID
                )
                env.playback.playVideo(video, fromSavedPosition: true)
            } label: {
                HStack(spacing: 12) {
                    ZStack(alignment: .bottom) {
                        CachedAsyncImage(url: URL(string: entry.thumbnailURLString)) {
                            palette.elevatedCard
                        }
                        .frame(width: 112, height: 64)
                        .clipped()

                        if progress > 0.02 {
                            GeometryReader { geo in
                                VStack {
                                    Spacer()
                                    Rectangle()
                                        .fill(palette.accent)
                                        .frame(width: geo.size.width * progress, height: 3)
                                }
                            }
                        }
                    }
                    .frame(width: 112, height: 64)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                    VStack(alignment: .leading, spacing: 4) {
                        Text(entry.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(palette.textPrimary)
                            .lineLimit(2)
                        Text(entry.channelName)
                            .font(.caption)
                            .foregroundStyle(palette.textSecondary)
                        Text("Resume at \(MediaTimeFormatter.format(seconds: entry.lastPositionSeconds))")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(palette.accent)
                    }
                    Spacer(minLength: 4)
                }
            }
            .buttonStyle(.plain)

            Button {
                env.profileStore.deleteWatchHistoryEntry(videoID: entry.videoID, for: profileID)
            } label: {
                Image(systemName: "trash")
                    .font(.caption)
                    .foregroundStyle(palette.textTertiary)
                    .frame(width: 30, height: 30)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Remove \(entry.title) from Watch History")
        }
        .padding(10)
        .background(palette.card)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}
