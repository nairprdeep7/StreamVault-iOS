import SwiftUI
import UniformTypeIdentifiers

/// Video Mode Home:
/// - 100% dynamic personalized recommendations from user-authorized cross-device & in-app signals
///   (YouTube OAuth subscriptions, liked videos, activities, optional Google Takeout history,
///   in-app watches/searches, and regional YouTube trends).
/// - Zero hardcoded, sample, or placeholder videos.
/// - Strictly excludes YouTube Shorts.
public struct VideoHomeView: View {
    @Environment(\.svPalette) private var palette
    @Environment(AppEnvironment.self) private var env

    @State private var showTakeoutImporter: Bool = false
    @State private var takeoutNotice: String?

    public init() {}

    public var body: some View {
        let profile = env.accountManager.activeProfile
        let takeout = env.catalog.recommendationEngine.loadTakeoutSignals(for: profile.id)

        ScrollView {
            LazyVStack(alignment: .leading, spacing: 22) {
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
                        Text(profile.initials)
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

                if let takeoutNotice {
                    HStack(spacing: 10) {
                        Image(systemName: "checkmark.seal.fill")
                            .foregroundStyle(palette.success)
                        Text(takeoutNotice)
                            .font(.caption)
                            .foregroundStyle(palette.textPrimary)
                        Spacer()
                        Button {
                            self.takeoutNotice = nil
                        } label: {
                            Image(systemName: "xmark")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(palette.textTertiary)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(12)
                    .background(palette.card)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(palette.success.opacity(0.45), lineWidth: 1))
                }

                if let error = env.catalog.videoFeedError {
                    ErrorRetryBanner(title: "YouTube API Notice", message: error) {
                        Task { await refreshHome(force: true) }
                    }
                }

                if !env.catalog.isVideoFeedConfigured {
                    unconfiguredPersonalizationCard(profile: profile)
                } else if env.catalog.isLoadingVideoFeed && env.catalog.recommendedVideos.isEmpty {
                    ForEach(0..<3, id: \.self) { _ in
                        SkeletonVideoCard()
                    }
                } else if env.catalog.recommendedVideos.isEmpty && env.catalog.trendingVideos.isEmpty {
                    EmptyCollectionCard(
                        icon: "play.tv",
                        title: "No Live Videos Loaded Yet",
                        subtitle: "Pull to refresh or verify your Google sign-in / YouTube Data API v3 key in Settings.",
                        actionTitle: "Refresh Feed"
                    ) {
                        Task { await refreshHome(force: true) }
                    }
                } else {
                    // Personalisation Transparency & Cross-Device Takeout Card
                    if !env.catalog.personalizationSummary.isEmpty {
                        HStack(alignment: .center, spacing: 10) {
                            Image(systemName: "sparkles.tv.fill")
                                .foregroundStyle(palette.accent)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(env.catalog.personalizationSummary)
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(palette.textPrimary)
                                    .lineLimit(2)
                                Text(takeout.hasData
                                     ? "Cross-device Takeout imported (\(takeout.importedWatchCount) watches, \(takeout.importedSearchCount) searches)"
                                     : "Import Google Takeout JSON to include Desktop & iPhone YouTube watch history")
                                    .font(.caption2)
                                    .foregroundStyle(palette.textSecondary)
                                    .lineLimit(2)
                            }
                            Spacer(minLength: 4)
                            Button(takeout.hasData ? "Update" : "Import") {
                                showTakeoutImporter = true
                            }
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(palette.accentSubtle)
                            .foregroundStyle(palette.accent)
                            .clipShape(Capsule())
                            .buttonStyle(.plain)
                        }
                        .padding(12)
                        .background(palette.card)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(palette.border, lineWidth: 1))
                    }

                    // 1. Personalised Recommendations
                    if !env.catalog.recommendedVideos.isEmpty {
                        VStack(alignment: .leading, spacing: 14) {
                            SectionHeaderRow(
                                title: "Recommended for \(profile.displayName)",
                                subtitle: "Dynamic feed • Long-form only"
                            )
                            ForEach(env.catalog.recommendedVideos.prefix(6)) { video in
                                VideoFeedCard(
                                    video: video,
                                    savedProgressRatio: progressRatio(for: video),
                                    onTap: { env.playback.playVideo(video) },
                                    onChannelTap: { openChannel(for: video) }
                                )
                            }
                        }
                    }

                    // 2. Live Recommended Channels
                    if !env.catalog.videoChannels.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            SectionHeaderRow(
                                title: "Channels For You",
                                subtitle: "From your subscriptions & interests"
                            )
                            ScrollView(.horizontal, showsIndicators: false) {
                                LazyHStack(spacing: 12) {
                                    ForEach(env.catalog.videoChannels) { channel in
                                        let subbed = env.profileStore.isSubscribed(
                                            channelID: channel.id,
                                            for: profile.id
                                        )
                                        ChannelChipCard(channel: channel, isSubscribed: subbed) {
                                            env.openChannel(channel, in: .video)
                                        }
                                    }
                                }
                                .padding(.vertical, 2)
                            }
                        }
                    }

                    // 3. Trending Now (Regional — defaults to India "IN")
                    if !env.catalog.trendingVideos.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            SectionHeaderRow(
                                title: "Trending Now (\(env.settings.youTubeRegionCode))",
                                trailingLabel: "Explore",
                                trailingAction: { env.playback.selectedTab = .explore }
                            )
                            ScrollView(.horizontal, showsIndicators: false) {
                                LazyHStack(spacing: 14) {
                                    ForEach(env.catalog.trendingVideos.prefix(12)) { video in
                                        CompactVideoCard(video: video) {
                                            env.playback.playVideo(video)
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // 4. More Personalised Picks
                    if env.catalog.recommendedVideos.count > 6 {
                        VStack(alignment: .leading, spacing: 14) {
                            SectionHeaderRow(
                                title: "More Picks For You",
                                subtitle: "Continuously refined by your activity"
                            )
                            ForEach(env.catalog.recommendedVideos.dropFirst(6).prefix(6)) { video in
                                VideoFeedCard(
                                    video: video,
                                    savedProgressRatio: progressRatio(for: video),
                                    onTap: { env.playback.playVideo(video) },
                                    onChannelTap: { openChannel(for: video) }
                                )
                            }
                        }
                    }

                    // 5. Recently Discovered
                    if !env.catalog.recentlyDiscoveredVideos.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            SectionHeaderRow(
                                title: "Fresh From Your Interests",
                                subtitle: "Latest uploads & topic discoveries"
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
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 96)
        }
        .refreshable {
            await refreshHome(force: true)
        }
        .fileImporter(
            isPresented: $showTakeoutImporter,
            allowedContentTypes: [.json],
            allowsMultipleSelection: false
        ) { result in
            handleTakeoutImport(result: result, profileID: profile.id)
        }
    }

    private func unconfiguredPersonalizationCard(profile: AccountProfile) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "person.badge.key.fill")
                    .font(.title2)
                    .foregroundStyle(palette.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Connect Your YouTube Feed")
                        .font(.headline.weight(.bold))
                        .foregroundStyle(palette.textPrimary)
                    Text("No sample or placeholder videos are shown on Home.")
                        .font(.caption)
                        .foregroundStyle(palette.textSecondary)
                }
            }

            Text("Sign in with Google or add a YouTube Data API v3 key in Settings to load live Trending (\(env.settings.youTubeRegionCode)), Explore, and personalised recommendations built from your authorised subscriptions, liked videos, Takeout history, and in-app activity.")
                .font(.footnote)
                .foregroundStyle(palette.textSecondary)

            HStack(spacing: 10) {
                Button {
                    env.isProfilePresented = true
                } label: {
                    Text("Connect Google / API Key")
                        .font(.caption.weight(.bold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(palette.accent)
                        .foregroundStyle(.white)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)

                Button {
                    showTakeoutImporter = true
                } label: {
                    Text("Import Takeout JSON")
                        .font(.caption.weight(.bold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(palette.surface)
                        .foregroundStyle(palette.textPrimary)
                        .clipShape(Capsule())
                        .overlay(Capsule().stroke(palette.border, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(16)
        .background(palette.card)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(palette.border, lineWidth: 1))
    }

    private func refreshHome(force: Bool) async {
        let profile = env.accountManager.activeProfile
        let token = await env.accountManager.validAccessToken(for: profile)
        await env.catalog.loadVideoHomeIfNeeded(
            accessToken: token,
            profileID: profile.id,
            profileStore: env.profileStore,
            force: force
        )
    }

    private func handleTakeoutImport(result: Result<[URL], Error>, profileID: String) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            let accessed = url.startAccessingSecurityScopedResource()
            defer { if accessed { url.stopAccessingSecurityScopedResource() } }
            do {
                let data = try Data(contentsOf: url)
                let imported = try env.catalog.recommendationEngine.importTakeoutJSON(data: data, for: profileID)
                takeoutNotice = "Imported \(imported.importedWatchCount) watched videos & \(imported.importedSearchCount) searches for cross-device personalisation."
                Task { await refreshHome(force: true) }
            } catch {
                takeoutNotice = error.localizedDescription
            }
        case .failure(let error):
            takeoutNotice = error.localizedDescription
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
                subscriberCountText: "YouTube Channel",
                descriptionText: "",
                isMusicCreator: false
            ), in: .video)
        }
    }
}
