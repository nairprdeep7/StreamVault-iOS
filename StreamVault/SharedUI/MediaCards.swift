import SwiftUI

public struct VideoFeedCard: View {
    @Environment(\.svPalette) private var palette
    let video: VideoItem
    let savedProgressRatio: Double
    let onTap: () -> Void
    let onChannelTap: (() -> Void)?

    public init(
        video: VideoItem,
        savedProgressRatio: Double = 0,
        onTap: @escaping () -> Void,
        onChannelTap: (() -> Void)? = nil
    ) {
        self.video = video
        self.savedProgressRatio = savedProgressRatio
        self.onTap = onTap
        self.onChannelTap = onChannelTap
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button(action: onTap) {
                ZStack(alignment: .bottomTrailing) {
                    CachedAsyncImage(url: video.thumbnailURL) {
                        ZStack {
                            palette.card
                            Image(systemName: "play.rectangle.fill")
                                .font(.title)
                                .foregroundStyle(palette.textTertiary)
                        }
                    }
                    .aspectRatio(16 / 9, contentMode: .fill)
                    .frame(maxWidth: .infinity)
                    .clipped()

                    // Duration & source badge
                    HStack(spacing: 6) {
                        if video.sourceKind == .nativeAuthorisedHLS {
                            Text("HLS")
                                .font(.caption2.weight(.bold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 3)
                                .background(palette.accent.opacity(0.92))
                                .foregroundStyle(.white)
                                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                        }
                        Text(video.formattedDuration)
                            .font(.caption2.weight(.semibold).monospacedDigit())
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(.black.opacity(0.78))
                            .foregroundStyle(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                    .padding(10)

                    // Saved watch progress bar
                    if savedProgressRatio > 0.02 {
                        GeometryReader { geo in
                            VStack {
                                Spacer()
                                ZStack(alignment: .leading) {
                                    Rectangle().fill(.white.opacity(0.25))
                                    Rectangle()
                                        .fill(palette.accent)
                                        .frame(width: geo.size.width * min(1, max(0, savedProgressRatio)))
                                }
                                .frame(height: 3.5)
                            }
                        }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(palette.border.opacity(0.75), lineWidth: 1)
                )
            }
            .buttonStyle(.plain)

            HStack(alignment: .top, spacing: 11) {
                Button {
                    onChannelTap?()
                } label: {
                    CachedAsyncImage(url: video.channelAvatarURL) {
                        Circle()
                            .fill(palette.accentSubtle)
                            .overlay(
                                Text(String(video.channelName.prefix(1)).uppercased())
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(palette.accent)
                            )
                    }
                    .frame(width: 38, height: 38)
                    .clipShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Open channel \(video.channelName)")

                Button(action: onTap) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(video.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(palette.textPrimary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)

                        Text("\(video.channelName) • \(video.viewCountText) • \(video.category.rawValue)")
                            .font(.caption)
                            .foregroundStyle(palette.textSecondary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
            }
        }
        .accessibilityElement(children: .contain)
    }
}

public struct CompactVideoCard: View {
    @Environment(\.svPalette) private var palette
    let video: VideoItem
    let onTap: () -> Void

    public init(video: VideoItem, onTap: @escaping () -> Void) {
        self.video = video
        self.onTap = onTap
    }

    public var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 8) {
                ZStack(alignment: .bottomTrailing) {
                    CachedAsyncImage(url: video.thumbnailURL) {
                        palette.card
                    }
                    .frame(width: 244, height: 138)
                    .clipped()

                    Text(video.formattedDuration)
                        .font(.caption2.weight(.semibold).monospacedDigit())
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(.black.opacity(0.78))
                        .foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .padding(8)
                }
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(palette.border.opacity(0.75), lineWidth: 1)
                )

                Text(video.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(palette.textPrimary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                Text("\(video.channelName) • \(video.viewCountText)")
                    .font(.caption)
                    .foregroundStyle(palette.textSecondary)
                    .lineLimit(1)
            }
            .frame(width: 244, alignment: .leading)
        }
        .buttonStyle(.plain)
    }
}

public struct ChannelChipCard: View {
    @Environment(\.svPalette) private var palette
    let channel: ChannelItem
    let isSubscribed: Bool
    let onTap: () -> Void

    public init(channel: ChannelItem, isSubscribed: Bool = false, onTap: @escaping () -> Void) {
        self.channel = channel
        self.isSubscribed = isSubscribed
        self.onTap = onTap
    }

    public var body: some View {
        Button(action: onTap) {
            VStack(spacing: 8) {
                CachedAsyncImage(url: channel.avatarURL) {
                    Circle().fill(palette.accentSubtle)
                }
                .frame(width: 64, height: 64)
                .clipShape(Circle())
                .overlay(
                    Circle()
                        .stroke(isSubscribed ? palette.accent : palette.border, lineWidth: isSubscribed ? 2 : 1)
                )

                Text(channel.name)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(palette.textPrimary)
                    .lineLimit(1)

                Text(channel.subscriberCountText)
                    .font(.caption2)
                    .foregroundStyle(palette.textSecondary)
                    .lineLimit(1)
            }
            .frame(width: 102)
            .padding(.vertical, 10)
            .padding(.horizontal, 6)
            .background(palette.card)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(palette.border.opacity(0.6), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }
}

public struct MusicTrackRow: View {
    @Environment(\.svPalette) private var palette
    let track: MusicTrack
    let isCurrentTrack: Bool
    let isPlaying: Bool
    let onPlay: () -> Void
    let onAddToQueue: (() -> Void)?

    public init(
        track: MusicTrack,
        isCurrentTrack: Bool = false,
        isPlaying: Bool = false,
        onPlay: @escaping () -> Void,
        onAddToQueue: (() -> Void)? = nil
    ) {
        self.track = track
        self.isCurrentTrack = isCurrentTrack
        self.isPlaying = isPlaying
        self.onPlay = onPlay
        self.onAddToQueue = onAddToQueue
    }

    public var body: some View {
        HStack(spacing: 12) {
            Button(action: onPlay) {
                HStack(spacing: 12) {
                    ZStack {
                        CachedAsyncImage(url: track.artworkURL) {
                            palette.card
                        }
                        .frame(width: 54, height: 54)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                        if isCurrentTrack {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(.black.opacity(0.45))
                                .frame(width: 54, height: 54)
                            Image(systemName: isPlaying ? "waveform" : "pause.fill")
                                .font(.headline)
                                .foregroundStyle(.white)
                        }
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        Text(track.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(isCurrentTrack ? palette.accent : palette.textPrimary)
                            .lineLimit(1)

                        Text("\(track.artistName) • \(track.albumTitle)")
                            .font(.caption)
                            .foregroundStyle(palette.textSecondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)

                    Text(track.formattedDuration)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(palette.textTertiary)
                }
            }
            .buttonStyle(.plain)

            if let onAddToQueue {
                Button(action: onAddToQueue) {
                    Image(systemName: "text.badge.plus")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(palette.textSecondary)
                        .frame(width: 34, height: 34)
                        .background(palette.elevatedCard)
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Add \(track.title) to music queue")
            }
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 10)
        .background(isCurrentTrack ? palette.accentSubtle : palette.card.opacity(0.55))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

public struct MusicAlbumCard: View {
    @Environment(\.svPalette) private var palette
    let album: MusicAlbum
    let onTap: () -> Void

    public init(album: MusicAlbum, onTap: @escaping () -> Void) {
        self.album = album
        self.onTap = onTap
    }

    public var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 8) {
                CachedAsyncImage(url: album.artworkURL) {
                    palette.card
                }
                .frame(width: 156, height: 156)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke(palette.border.opacity(0.8), lineWidth: 1)
                )

                Text(album.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(palette.textPrimary)
                    .lineLimit(1)

                Text("\(album.artistName) • \(String(album.releaseYear))")
                    .font(.caption)
                    .foregroundStyle(palette.textSecondary)
                    .lineLimit(1)
            }
            .frame(width: 156, alignment: .leading)
        }
        .buttonStyle(.plain)
    }
}
