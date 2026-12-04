import SwiftUI

/// Individual Channel page usable in both Video Mode (videos) and Music Mode (audio tracks).
/// Intentionally contains NO Join button, NO notification bell, and NO Comments.
public struct ChannelDetailView: View {
    @Environment(\.svPalette) private var palette
    @Environment(\.dismiss) private var dismiss
    @Environment(AppEnvironment.self) private var env

    let channel: ChannelItem
    let mode: AppMode

    public init(channel: ChannelItem, mode: AppMode) {
        self.channel = channel
        self.mode = mode
    }

    public var body: some View {
        let _ = env.profileStore.dataRevision
        let profileID = env.accountManager.activeProfile.id
        let isSubbed = env.profileStore.isSubscribed(channelID: channel.id, for: profileID)

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    // Header card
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
                            .overlay(
                                Capsule().stroke(isSubbed ? palette.border : palette.accent, lineWidth: 1)
                            )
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
                                dismiss()
                                env.playback.playVideo(video)
                            })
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
            }
            .background(palette.canvas.ignoresSafeArea())
            .navigationTitle(channel.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .foregroundStyle(palette.accent)
                }
            }
        }
    }
}
