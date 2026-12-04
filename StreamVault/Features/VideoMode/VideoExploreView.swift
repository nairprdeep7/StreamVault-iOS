import SwiftUI

/// Video Mode Explore:
/// Trending videos, popular categories (Music Videos, Gaming, Entertainment, Technology, Education, etc.),
/// and direct video & channel discovery.
public struct VideoExploreView: View {
    @Environment(\.svPalette) private var palette
    @Environment(AppEnvironment.self) private var env

    @State private var selectedCategory: VideoCategory = .trending
    @State private var categoryVideos: [VideoItem] = []
    @State private var isLoadingCategory: Bool = false

    public init() {}

    public var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 20) {
                // Direct search bar trigger
                Button {
                    env.isSearchPresented = true
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(palette.accent)
                        Text("Search videos, creators & channels…")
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

                // Category Grid
                VStack(alignment: .leading, spacing: 12) {
                    SectionHeaderRow(title: "Categories")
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

                // Channels to Explore
                VStack(alignment: .leading, spacing: 12) {
                    SectionHeaderRow(title: "Featured Creators")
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
                                    env.activeChannelSheet = channel
                                }
                            }
                        }
                    }
                }

                // Category Videos
                VStack(alignment: .leading, spacing: 14) {
                    SectionHeaderRow(
                        title: selectedCategory.rawValue,
                        subtitle: "\(categoryVideos.count) curated videos"
                    )

                    if isLoadingCategory {
                        ForEach(0..<3, id: \.self) { _ in SkeletonVideoCard() }
                    } else if categoryVideos.isEmpty {
                        EmptyCollectionCard(
                            icon: "film.stack",
                            title: "No videos in \(selectedCategory.rawValue)",
                            subtitle: "Try switching categories or searching directly.",
                            actionTitle: "Search All Videos"
                        ) {
                            env.isSearchPresented = true
                        }
                    } else {
                        ForEach(categoryVideos) { video in
                            VideoFeedCard(video: video, onTap: {
                                env.playback.playVideo(video)
                            })
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 96)
        }
        .task(id: selectedCategory) {
            await loadSelectedCategory()
        }
    }

    private func loadSelectedCategory() async {
        isLoadingCategory = true
        let token = await env.accountManager.validAccessToken(for: env.accountManager.activeProfile)
        categoryVideos = await env.catalog.loadVideos(for: selectedCategory, accessToken: token)
        isLoadingCategory = false
    }
}
