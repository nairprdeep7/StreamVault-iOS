import SwiftUI

/// Music Mode Subscriptions (Audio-Only):
/// Music-related subscribed channels, creators, latest music releases, and artist browsing.
/// Zero notification bells or Join buttons.
public struct MusicSubscriptionsView: View {
    @Environment(\.svPalette) private var palette
    @Environment(AppEnvironment.self) private var env

    @State private var selectedArtistID: String?

    public init() {}

    public var body: some View {
        let _ = env.profileStore.dataRevision
        let profileID = env.accountManager.activeProfile.id
        let subRecords = env.profileStore.fetchSubscriptions(for: profileID, musicOnly: true)
        let creators = subRecords.map { rec in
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
        let audioEngine = env.playback.musicEngine
        let latestTracks = latestMusicReleases(for: creators)

        ScrollView {
            LazyVStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Music Creators")
                        .font(.title2.weight(.bold))
                        .foregroundStyle(palette.textPrimary)
                    Text("\(creators.count) subscribed artists for \(env.accountManager.activeProfile.displayName)")
                        .font(.caption)
                        .foregroundStyle(palette.textSecondary)
                }

                if creators.isEmpty {
                    EmptyCollectionCard(
                        icon: "music.mic",
                        title: "No Subscribed Music Creators",
                        subtitle: "Follow artists below to build your audio release feed.",
                        actionTitle: "Explore Music"
                    ) {
                        env.playback.selectedTab = .explore
                    }
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(spacing: 12) {
                            ForEach(creators) { artist in
                                ChannelChipCard(channel: artist, isSubscribed: true) {
                                    env.openChannel(artist, in: .music)
                                }
                            }
                        }
                    }

                    // Filter chips
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            artistFilterChip("All Releases", selected: selectedArtistID == nil) {
                                selectedArtistID = nil
                            }
                            ForEach(creators) { artist in
                                artistFilterChip(artist.name, selected: selectedArtistID == artist.id) {
                                    selectedArtistID = (selectedArtistID == artist.id) ? nil : artist.id
                                }
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        SectionHeaderRow(title: "Latest Music Releases")
                        ForEach(latestTracks) { track in
                            MusicTrackRow(
                                track: track,
                                isCurrentTrack: audioEngine.currentTrack?.id == track.id,
                                isPlaying: audioEngine.isPlaying,
                                onPlay: {
                                    env.playback.playMusic(track: track, inQueue: latestTracks)
                                },
                                onAddToQueue: {
                                    audioEngine.addToQueue(track)
                                }
                            )
                        }
                    }
                }

                let discoverable = env.catalog.musicChannels.filter { c in
                    !creators.contains(where: { $0.id == c.id })
                }
                if !discoverable.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        SectionHeaderRow(title: "Discover Music Channels")
                        ForEach(discoverable) { artist in
                            HStack(spacing: 12) {
                                Button {
                                    env.openChannel(artist, in: .music)
                                } label: {
                                    HStack(spacing: 12) {
                                        CachedAsyncImage(url: artist.avatarURL) {
                                            Circle().fill(palette.card)
                                        }
                                        .frame(width: 44, height: 44)
                                        .clipShape(Circle())
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(artist.name)
                                                .font(.subheadline.weight(.semibold))
                                                .foregroundStyle(palette.textPrimary)
                                            Text(artist.subscriberCountText)
                                                .font(.caption)
                                                .foregroundStyle(palette.textSecondary)
                                        }
                                    }
                                }
                                .buttonStyle(.plain)

                                Spacer()

                                Button("Follow") {
                                    _ = env.profileStore.toggleSubscription(channel: artist, for: profileID)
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
            .padding(.bottom, 108)
        }
    }

    private func latestMusicReleases(for creators: [ChannelItem]) -> [MusicTrack] {
        let allowedIDs: Set<String>
        if let selectedArtistID {
            allowedIDs = [selectedArtistID]
        } else {
            allowedIDs = Set(creators.map(\.id))
        }
        let matching = env.catalog.allKnownTracks.filter { allowedIDs.contains($0.artistID) }
        return matching.isEmpty ? env.catalog.allKnownTracks : matching
    }

    private func artistFilterChip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(selected ? palette.accent : palette.card)
                .foregroundStyle(selected ? .white : palette.textPrimary)
                .clipShape(Capsule())
                .overlay(Capsule().stroke(selected ? palette.accent : palette.border, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}
