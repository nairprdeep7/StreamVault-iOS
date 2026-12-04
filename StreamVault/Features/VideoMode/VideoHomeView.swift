import SwiftUI

/// Video Mode Home:
/// - Personalised video recommendations
/// - Recommended channels
/// - Trending content
/// - Popular videos
/// - Recently discovered content
/// Strictly excludes YouTube Shorts.
public struct VideoHomeView: View {
    @Environment(\.svPalette) private var palette
    @Environment(AppEnvironment.self) private var env

    public init() {}

    public var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 24) {
                // Quick search trigger pill
                Button {
                    env.openSearch(in: .video)
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(palette.accent)
                        Text("Search videos, channels, and playlists…")
                            .font(.subheadline)
                            .foregroundStyle(palette.textSecondary)
                        Spacer()
                        Text(env.accountManager.activeProfile.initials)
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(palette.accentSubtle)
                            .foregroundStyle(palette.accent)
                            .clipShape(Capsule())
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .background(palette.card)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(palette.border, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)

                if let error = env.catalog.videoFeedError {
                    ErrorRetryBanner(title: "YouTube API Notice", message: error) {
                        Task {
                            let token = await env.accountManager.validAccessToken(for: env.accountManager.activeProfile)
                            await env.catalog.loadVideoHomeIfNeeded(accessToken: token, force: true)
                        }
                    }
                }

                if env.catalog.isLoadingVideoFeed && env.catalog.recommendedVideos.isEmpty {
                    ForEach(0..<3, id: \.self) { _ in
                        SkeletonVideoCard()
                    }
                } else {
                    // 1. Personalised Recommendations
                    VStack(alignment: .leading, spacing: 14) {
                        SectionHeaderRow(
                            title: "Recommended for \(env.accountManager.activeProfile.displayName)",
                            subtitle: "Personalised feed • Long-form only"
                        )
                        ForEach(env.catalog.recommendedVideos.prefix(3)) { video in
                            VideoFeedCard(
                                video: video,
                                savedProgressRatio: progressRatio(for: video),
                                onTap: { env.playback.playVideo(video) },
                                onChannelTap: { openChannel(for: video) }
                            )
                        }
                    }

                    // 2. Recommended Channels
                    VStack(alignment: .leading, spacing: 12) {
                        SectionHeaderRow(
                            title: "Recommended Channels",
                            subtitle: "Creators worth following"
                        )
                        ScrollView(.horizontal, showsIndicators: false) {
                            LazyHStack(spacing: 12) {
                                ForEach(env.catalog.videoChannels) { channel in
                                    let subbed = env.profileStore.isSubscribed(
                                        channelID: channel.id,
                                        for: env.accountManager.activeProfile.id
                                    )
                                    ChannelChipCard(channel: channel, isSubscribed: subbed) {
                                        env.openChannel(channel, in: .video)
                                    }
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }

                    // 3. Trending Content
                    VStack(alignment: .leading, spacing: 12) {
                        SectionHeaderRow(
                            title: "Trending Now",
                            trailingLabel: "Explore",
                            trailingAction: { env.playback.selectedTab = .explore }
                        )
                        ScrollView(.horizontal, showsIndicators: false) {
                            LazyHStack(spacing: 14) {
                                ForEach(env.catalog.trendingVideos) { video in
                                    CompactVideoCard(video: video) {
                                        env.playback.playVideo(video)
                                    }
                                }
                            }
                        }
                    }

                    // 4. Popular Videos
                    VStack(alignment: .leading, spacing: 14) {
                        SectionHeaderRow(
                            title: "Popular Videos",
                            subtitle: "High-bitrate & widely watched"
                        )
                        ForEach(env.catalog.popularVideos.prefix(3)) { video in
                            VideoFeedCard(
                                video: video,
                                savedProgressRatio: progressRatio(for: video),
                                onTap: { env.playback.playVideo(video) },
                                onChannelTap: { openChannel(for: video) }
                            )
                        }
                    }

                    // 5. Recently Discovered Content
                    VStack(alignment: .leading, spacing: 12) {
                        SectionHeaderRow(
                            title: "Recently Discovered",
                            subtitle: "Fresh picks across categories"
                        )
                        ScrollView(.horizontal, showsIndicators: false) {
                            LazyHStack(spacing: 14) {
                                ForEach(env.catalog.recentlyDiscoveredVideos) { video in
                                    CompactVideoCard(video: video) {
                                        env.playback.playVideo(video)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 96)
        }
        .refreshable {
            let token = await env.accountManager.validAccessToken(for: env.accountManager.activeProfile)
            await env.catalog.loadVideoHomeIfNeeded(accessToken: token, force: true)
        }
    }

    private func progressRatio(for video: VideoItem) -> Double {
        let _ = env.profileStore.dataRevision
        guard video.durationSeconds > 0 else { return 0 }
        let saved = env.profileStore.savedVideoPosition(
            videoID: video.id,
            for: env.accountManager.activeProfile.id
        )
        return saved / video.durationSeconds
    }

    private func openChannel(for video: VideoItem) {
        if let existing = env.catalog.videoChannels.first(where: { $0.id == video.channelID }) {
            env.openChannel(existing, in: .video)
        } else {
            env.openChannel(ChannelItem(
                id: video.channelID,
                name: video.channelName,
                handle: "@\(video.channelName.lowercased().replacingOccurrences(of: " ", with: ""))",
                avatarURL: video.channelAvatarURL ?? video.thumbnailURL,
                subscriberCountText: "Creator Channel",
                descriptionText: "Video creator channel on REy.",
                isMusicCreator: false
            ), in: .video)
        }
    }
}
