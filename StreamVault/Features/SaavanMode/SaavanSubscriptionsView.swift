import SwiftUI

/// साVAN Mode Subscriptions: Followed साVAN artists and live artist discovery.
public struct SaavanSubscriptionsView: View {
    @Environment(\.svPalette) private var palette
    @Environment(AppEnvironment.self) private var env

    public init() {}

    public var body: some View {
        let _ = env.profileStore.dataRevision
        let profileID = env.accountManager.activeProfile.id
        let followed = env.profileStore.fetchSubscriptions(for: profileID, musicOnly: true)
            .filter { $0.channelID.hasPrefix("saavan_art_") }
            .map { rec in
                ChannelItem(
                    id: rec.channelID,
                    name: rec.channelName,
                    handle: rec.handle,
                    avatarURL: URL(string: rec.avatarURLString) ?? URL(string: "https://picsum.photos/200")!,
                    subscriberCountText: rec.subscriberCountText,
                    descriptionText: rec.descriptionText,
                    isMusicCreator: true
                )
            }

        ScrollView {
            LazyVStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("साVAN Artists")
                        .font(.title2.weight(.bold))
                        .foregroundStyle(palette.textPrimary)
                    Text("\(followed.count) followed artists for \(env.accountManager.activeProfile.displayName)")
                        .font(.caption)
                        .foregroundStyle(palette.textSecondary)
                }

                if followed.isEmpty {
                    EmptyCollectionCard(
                        icon: "person.2.wave.2",
                        title: "No Followed साVAN Artists Yet",
                        subtitle: "Search or browse trending artists on साVAN to follow them in this profile.",
                        actionTitle: "Search Artists"
                    ) {
                        env.openSearch(in: .saavan)
                    }
                } else {
                    ForEach(followed) { artist in
                        Button {
                            env.openChannel(artist, in: .saavan)
                        } label: {
                            HStack(spacing: 12) {
                                CachedAsyncImage(url: artist.avatarURL) { Circle().fill(palette.card) }
                                    .frame(width: 48, height: 48)
                                    .clipShape(Circle())
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(artist.name)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(palette.textPrimary)
                                    Text(artist.subscriberCountText)
                                        .font(.caption)
                                        .foregroundStyle(palette.textSecondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption)
                                    .foregroundStyle(palette.textTertiary)
                            }
                            .padding(12)
                            .background(palette.surface)
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(palette.border, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }

                if !env.catalog.saavanTrendingArtists.isEmpty {
                    SectionHeaderRow(title: "Trending Artists on साVAN")
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(spacing: 12) {
                            ForEach(env.catalog.saavanTrendingArtists) { artist in
                                ChannelChipCard(
                                    channel: artist,
                                    isSubscribed: env.profileStore.isSubscribed(channelID: artist.id, for: profileID)
                                ) {
                                    env.openChannel(artist, in: .saavan)
                                }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 108)
        }
    }
}
