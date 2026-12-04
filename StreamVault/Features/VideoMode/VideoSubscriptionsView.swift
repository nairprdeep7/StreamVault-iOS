import SwiftUI

/// Video Mode Subscriptions:
/// Profile-isolated subscribed channels, latest uploads, channel browsing, and subscription management.
/// Intentionally contains NO notification bell or notification settings.
public struct VideoSubscriptionsView: View {
    @Environment(\.svPalette) private var palette
    @Environment(AppEnvironment.self) private var env

    @State private var selectedChannelFilterID: String?
    @State private var isSyncingRemote: Bool = false

    public init() {}

    public var body: some View {
        let _ = env.profileStore.dataRevision
        let profileID = env.accountManager.activeProfile.id
        let subscriptions = env.profileStore.fetchSubscriptions(for: profileID, musicOnly: false)
        let channels = subscriptions.map { record in
            ChannelItem(
                id: record.channelID,
                name: record.channelName,
                handle: record.handle,
                avatarURL: URL(string: record.avatarURLString) ?? URL(string: "https://picsum.photos/200")!,
                subscriberCountText: record.subscriberCountText,
                descriptionText: record.descriptionText,
                isMusicCreator: record.isMusicCreator
            )
        }
        let latestUploads = filteredUploads(for: channels)

        ScrollView {
            LazyVStack(alignment: .leading, spacing: 20) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Subscriptions")
                            .font(.title2.weight(.bold))
                            .foregroundStyle(palette.textPrimary)
                        Text("\(channels.count) channels for \(env.accountManager.activeProfile.displayName)")
                            .font(.caption)
                            .foregroundStyle(palette.textSecondary)
                    }
                    Spacer()

                    if !env.accountManager.activeProfile.isGuest,
                       env.accountManager.authState(for: env.accountManager.activeProfile).isAuthorized {
                        Button {
                            Task { await syncRemoteSubscriptions() }
                        } label: {
                            HStack(spacing: 6) {
                                if isSyncingRemote {
                                    ProgressView().controlSize(.mini)
                                } else {
                                    Image(systemName: "arrow.triangle.2.circlepath")
                                }
                                Text("Sync")
                            }
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(palette.accentSubtle)
                            .foregroundStyle(palette.accent)
                            .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }

                if channels.isEmpty {
                    EmptyCollectionCard(
                        icon: "rectangle.stack.badge.plus",
                        title: "No Subscribed Channels Yet",
                        subtitle: "Browse channels below to follow creators in this profile.",
                        actionTitle: "Browse Explore"
                    ) {
                        env.playback.selectedTab = .explore
                    }
                } else {
                    // Horizontal channel filter bar
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            filterPill(title: "All", isSelected: selectedChannelFilterID == nil) {
                                selectedChannelFilterID = nil
                            }
                            ForEach(channels) { channel in
                                filterPill(
                                    title: channel.name,
                                    isSelected: selectedChannelFilterID == channel.id
                                ) {
                                    selectedChannelFilterID = (selectedChannelFilterID == channel.id) ? nil : channel.id
                                }
                            }
                        }
                    }

                    // Channel cards (tap to view individual channel page)
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(spacing: 12) {
                            ForEach(channels) { channel in
                                ChannelChipCard(channel: channel, isSubscribed: true) {
                                    env.openChannel(channel, in: .video)
                                }
                            }
                        }
                    }

                    // Latest channel uploads
                    VStack(alignment: .leading, spacing: 14) {
                        SectionHeaderRow(
                            title: "Latest Uploads",
                            subtitle: selectedChannelFilterID == nil ? "From your subscribed channels" : "Filtered by selected channel"
                        )
                        ForEach(latestUploads) { video in
                            VideoFeedCard(video: video, onTap: {
                                env.playback.playVideo(video)
                            }, onChannelTap: {
                                if let ch = channels.first(where: { $0.id == video.channelID }) {
                                    env.openChannel(ch, in: .video)
                                }
                            })
                        }
                    }
                }

                // Discover more channels to subscribe
                let unsubscribed = env.catalog.videoChannels.filter { ch in
                    !channels.contains(where: { $0.id == ch.id })
                }
                if !unsubscribed.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        SectionHeaderRow(title: "Discover More Channels")
                        ForEach(unsubscribed) { channel in
                            HStack(spacing: 12) {
                                Button {
                                    env.openChannel(channel, in: .video)
                                } label: {
                                    HStack(spacing: 12) {
                                        CachedAsyncImage(url: channel.avatarURL) {
                                            Circle().fill(palette.card)
                                        }
                                        .frame(width: 44, height: 44)
                                        .clipShape(Circle())

                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(channel.name)
                                                .font(.subheadline.weight(.semibold))
                                                .foregroundStyle(palette.textPrimary)
                                            Text(channel.subscriberCountText)
                                                .font(.caption)
                                                .foregroundStyle(palette.textSecondary)
                                        }
                                    }
                                }
                                .buttonStyle(.plain)

                                Spacer()

                                Button("Subscribe") {
                                    _ = env.profileStore.toggleSubscription(channel: channel, for: profileID)
                                }
                                .font(.caption.weight(.bold))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 7)
                                .background(palette.accent)
                                .foregroundStyle(.white)
                                .clipShape(Capsule())
                            }
                            .padding(12)
                            .background(palette.card)
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 96)
        }
    }

    private func filteredUploads(for channels: [ChannelItem]) -> [VideoItem] {
        let allowedIDs: Set<String>
        if let selectedChannelFilterID {
            allowedIDs = [selectedChannelFilterID]
        } else {
            allowedIDs = Set(channels.map(\.id))
        }
        let matching = env.catalog.allKnownVideos.filter { allowedIDs.contains($0.channelID) }
        return matching.sorted { $0.publishedAt > $1.publishedAt }
    }

    private func filterPill(title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(isSelected ? palette.accent : palette.card)
                .foregroundStyle(isSelected ? .white : palette.textPrimary)
                .clipShape(Capsule())
                .overlay(
                    Capsule()
                        .stroke(isSelected ? palette.accent : palette.border, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
    }

    private func syncRemoteSubscriptions() async {
        isSyncingRemote = true
        defer { isSyncingRemote = false }
        let profile = env.accountManager.activeProfile
        guard let token = await env.accountManager.validAccessToken(for: profile) else { return }
        let remote = await env.catalog.syncRemoteSubscriptionsIfAuthorized(accessToken: token)
        for channel in remote {
            if !env.profileStore.isSubscribed(channelID: channel.id, for: profile.id) {
                _ = env.profileStore.toggleSubscription(channel: channel, for: profile.id)
            }
        }
    }
}
