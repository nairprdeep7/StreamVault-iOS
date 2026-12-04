import SwiftUI

/// Native pushed Channel / Artist Detail page supporting Video Mode, Music Mode, and साVAN Mode.
/// Lives inside each mode's NavigationStack for native Apple left-edge swipe-back gestures.
public struct ChannelDetailView: View {
    @Environment(\.svPalette) private var palette
    @Environment(AppEnvironment.self) private var env

    let channel: ChannelItem
    let mode: AppMode

    @State private var saavanTracks: [MusicTrack] = []
    @State private var isLoadingSaavan: Bool = false

    public init(channel: ChannelItem, mode: AppMode) {
        self.channel = channel
        self.mode = mode
    }

    public var body: some View {
        let _ = env.profileStore.dataRevision
        let profileID = env.accountManager.activeProfile.id
        let isSubbed = env.profileStore.isSubscribed(channelID: channel.id, for: profileID)

        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(spacing: 14) {
                    CachedAsyncImage(url: channel.avatarURL) {
                        Circle().fill(palette.accentSubtle)
                    }
                    .frame(width: 84, height: 84)
                    .clipShape(Circle())
                    .overlay(Circle().stroke(palette.accent, lineWidth: 2))

                    VStack(spacing: 4) {
                        Text(channel.name)
                            .font(.title2.weight(.bold))
                            .foregroundStyle(palette.textPrimary)
                        Text("\(channel.handle) • \(channel.subscriberCountText)")
                            .font(.footnote)
                            .foregroundStyle(palette.textSecondary)
                    }

                    if !channel.descriptionText.isEmpty {
                        Text(channel.descriptionText)
                            .font(.subheadline)
                            .foregroundStyle(palette.textSecondary)
                            .multilineTextAlignment(.center)
                    }

                    Button {
                        _ = env.profileStore.toggleSubscription(channel: channel, for: profileID)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: isSubbed ? "checkmark" : "plus")
                            Text(isSubbed ? "Subscribed" : "Subscribe")
                        }
                        .font(.subheadline.weight(.bold))
                        .padding(.horizontal, 24)
                        .padding(.vertical, 10)
                        .background(isSubbed ? palette.elevatedCard : palette.accent)
                        .foregroundStyle(isSubbed ? palette.textPrimary : .white)
                        .clipShape(Capsule())
                        .overlay(Capsule().stroke(isSubbed ? palette.border : palette.accent, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
                .frame(maxWidth: .infinity)
                .padding(20)
                .background(palette.card)
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))

                if mode == .video {
                    let videos = env.catalog.videos(forChannelID: channel.id)
                    SectionHeaderRow(title: "Videos", subtitle: "\(videos.count) available uploads")
                    ForEach(videos) { video in
                        VideoFeedCard(video: video, onTap: {
                            env.playback.playVideo(video)
                        })
                    }
                } else if mode == .saavan {
                    SectionHeaderRow(title: "साVAN Tracks", subtitle: "\(saavanTracks.count) tracks")
                    if isLoadingSaavan {
                        ProgressView().tint(palette.accent).frame(maxWidth: .infinity).padding()
                    } else if saavanTracks.isEmpty {
                        EmptyCollectionCard(
                            icon: "music.note",
                            title: "No Artist Tracks Loaded",
                            subtitle: "Tracks load directly from your configured साVAN API endpoint."
                        )
                    } else {
                        ForEach(saavanTracks) { track in
                            MusicTrackRow(
                                track: track,
                                isCurrentTrack: env.playback.saavanEngine.currentTrack?.id == track.id,
                                isPlaying: env.playback.saavanEngine.isPlaying,
                                onPlay: {
                                    env.playback.playSaavan(track: track, inQueue: saavanTracks)
                                },
                                onAddToQueue: {
                                    env.playback.saavanEngine.addToQueue(track)
                                }
                            )
                        }
                    }
                } else {
                    let tracks = env.catalog.tracks(forChannelID: channel.id)
                    SectionHeaderRow(title: "Audio Releases", subtitle: "\(tracks.count) tracks • Audio-Only")
                    ForEach(tracks) { track in
                        MusicTrackRow(
                            track: track,
                            isCurrentTrack: env.playback.musicEngine.currentTrack?.id == track.id,
                            isPlaying: env.playback.musicEngine.isPlaying,
                            onPlay: {
                                env.playback.playMusic(track: track, inQueue: tracks)
                            },
                            onAddToQueue: {
                                env.playback.musicEngine.addToQueue(track)
                            }
                        )
                    }
                }
            }
            .padding(16)
            .padding(.bottom, 88)
        }
        .background(palette.canvas.ignoresSafeArea())
        .navigationTitle(channel.name)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            guard mode == .saavan else { return }
            isLoadingSaavan = true
            saavanTracks = (try? await env.catalog.saavanClient.fetchArtistSongs(
                artistID: channel.id,
                quality: env.settings.audioQualityPreference,
                baseURL: env.settings.saavanAPIBaseURL
            )) ?? []
            isLoadingSaavan = false
        }
    }
}
