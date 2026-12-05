import SwiftUI

/// Dynamic Video Mode Trending & Explore page powered 100% by YouTube Data API v3.
/// - Zero hardcoded or static video collections.
/// - Supports regional Trending (India "IN" default + global regions) and live category discovery.
/// - Displays accurate thumbnails, titles, channel names, view counts, and durations.
public struct VideoExploreView: View {
    @Environment(\.svPalette) private var palette
    @Environment(AppEnvironment.self) private var env

    @State private var selectedCategory: VideoCategory = .trending
    @State private var categoryVideos: [VideoItem] = []
    @State private var isLoadingCategory: Bool = false
    @State private var loadError: String?

    public init() {}

    public var body: some View {
        let region = env.settings.youTubeRegionCode

        ScrollView {
            LazyVStack(alignment: .leading, spacing: 20) {
                // Direct search bar trigger
                Button {
                    env.openSearch(in: .video)
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(palette.accent)
                        Text("Search live YouTube videos & channels…")
                            .font(.subheadline)
                            .foregroundStyle(palette.textSecondary)
                        Spacer()
                        Image(systemName: "slider.horizontal.3")
                            .foregroundStyle(palette.textTertiary)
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

                // Regional Selector (India "IN" default + global regions)
                VStack(alignment: .leading, spacing: 10) {
                    SectionHeaderRow(
                        title: "Region",
                        subtitle: "Live YouTube Data API v3 charts (\(region))"
                    )
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(GlobalSettingsStore.supportedRegions, id: \.code) { item in
                                let selected = region == item.code
                                Button {
                                    env.settings.youTubeRegionCode = item.code
                                } label: {
                                    Text("\(item.name) (\(item.code))")
                                        .font(.caption.weight(.semibold))
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 7)
                                        .background(selected ? palette.accent : palette.card)
                                        .foregroundStyle(selected ? .white : palette.textPrimary)
                                        .clipShape(Capsule())
                                        .overlay(
                                            Capsule().stroke(selected ? palette.accent : palette.border, lineWidth: 1)
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                // Trending & Explore Category Grid
                VStack(alignment: .leading, spacing: 12) {
                    SectionHeaderRow(title: "Trending & Explore")
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                        ForEach(VideoCategory.allCases) { category in
                            let selected = selectedCategory == category
                            Button {
                                withAnimation(.snappy(duration: 0.2)) {
                                    selectedCategory = category
                                }
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: category.systemImage)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(selected ? .white : palette.accent)
                                        .frame(width: 30, height: 30)
                                        .background(selected ? .white.opacity(0.2) : palette.accentSubtle)
                                        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))

                                    Text(category.rawValue)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(selected ? .white : palette.textPrimary)
                                        .lineLimit(1)
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 10)
                                .background(selected ? palette.accent : palette.card)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .stroke(selected ? palette.accent : palette.border, lineWidth: 1)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                // Live Channels discovered from API (never hardcoded)
                if !env.catalog.videoChannels.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        SectionHeaderRow(title: "Active Creators")
                        ScrollView(.horizontal, showsIndicators: false) {
                            LazyHStack(spacing: 12) {
                                ForEach(env.catalog.videoChannels) { channel in
                                    ChannelChipCard(
                                        channel: channel,
                                        isSubscribed: env.profileStore.isSubscribed(
                                            channelID: channel.id,
                                            for: env.accountManager.activeProfile.id
                                        )
                                    ) {
                                        env.openChannel(channel, in: .video)
                                    }
                                }
                            }
                        }
                    }
                }

                // Dynamic Trending / Category Videos
                VStack(alignment: .leading, spacing: 14) {
                    SectionHeaderRow(
                        title: selectedCategory == .trending
                            ? "Trending in \(regionName(for: region))"
                            : "\(selectedCategory.rawValue) • \(regionName(for: region))",
                        subtitle: "\(categoryVideos.count) live YouTube videos"
                    )

                    if let loadError {
                        ErrorRetryBanner(title: "YouTube API Required", message: loadError) {
                            Task { await loadSelectedCategory() }
                        }
                    }

                    if isLoadingCategory {
                        ForEach(0..<3, id: \.self) { _ in SkeletonVideoCard() }
                    } else if categoryVideos.isEmpty {
                        EmptyCollectionCard(
                            icon: "flame.fill",
                            title: "No Live Videos Loaded",
                            subtitle: "Connect Google OAuth or add your YouTube Data API v3 key in Settings to load real-time Trending & Explore videos.",
                            actionTitle: "Open Profile & Settings"
                        ) {
                            env.isProfilePresented = true
                        }
                    } else {
                        ForEach(categoryVideos) { video in
                            VideoFeedCard(
                                video: video,
                                onTap: { env.playback.playVideo(video) },
                                onChannelTap: {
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
                            )
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 96)
        }
        .refreshable {
            await loadSelectedCategory()
        }
        .task(id: "\(selectedCategory.rawValue)-\(region)") {
            await loadSelectedCategory()
        }
    }

    private func loadSelectedCategory() async {
        isLoadingCategory = true
        loadError = nil
        defer { isLoadingCategory = false }

        let token = await env.accountManager.validAccessToken(for: env.accountManager.activeProfile)
        do {
            categoryVideos = try await env.catalog.loadVideos(
                for: selectedCategory,
                regionCode: env.settings.youTubeRegionCode,
                accessToken: token
            )
        } catch {
            categoryVideos = []
            loadError = error.localizedDescription
        }
    }

    private func regionName(for code: String) -> String {
        GlobalSettingsStore.supportedRegions.first(where: { $0.code == code })?.name ?? code
    }
}
