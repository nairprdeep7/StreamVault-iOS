import SwiftUI

/// Persistent audio-only mini-player displayed across all screens inside Music Mode.
/// Never displays video; tapping expands into MusicFullPlayerView.
public struct MusicMiniPlayerBar: View {
    @Environment(\.svPalette) private var palette
    @Environment(AppEnvironment.self) private var env

    public init() {}

    public var body: some View {
        let audio = env.playback.musicEngine
        if let track = audio.currentTrack {
            let progress = audio.duration > 0 ? min(1, max(0, audio.currentTime / audio.duration)) : 0

            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    Button {
                        audio.isFullPlayerPresented = true
                    } label: {
                        HStack(spacing: 12) {
                            CachedAsyncImage(url: track.artworkURL) {
                                palette.card
                            }
                            .frame(width: 44, height: 44)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                            VStack(alignment: .leading, spacing: 2) {
                                Text(track.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(palette.textPrimary)
                                    .lineLimit(1)
                                Text(track.artistName)
                                    .font(.caption)
                                    .foregroundStyle(palette.textSecondary)
                                    .lineLimit(1)
                            }
                        }
                    }
                    .buttonStyle(.plain)

                    Spacer(minLength: 4)

                    if audio.isBuffering {
                        ProgressView()
                            .controlSize(.small)
                            .tint(palette.accent)
                            .frame(width: 34, height: 34)
                    } else {
                        Button {
                            audio.togglePlayPause()
                        } label: {
                            Image(systemName: audio.isPlaying ? "pause.fill" : "play.fill")
                                .font(.title3.weight(.semibold))
                                .foregroundStyle(palette.textPrimary)
                                .frame(width: 36, height: 36)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(audio.isPlaying ? "Pause music" : "Play music")
                    }

                    Button {
                        audio.nextTrack()
                    } label: {
                        Image(systemName: "forward.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(palette.textSecondary)
                            .frame(width: 32, height: 32)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Next track")
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)

                // Thin live progress bar
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Rectangle().fill(palette.border.opacity(0.5))
                        Rectangle()
                            .fill(palette.accent)
                            .frame(width: geo.size.width * progress)
                    }
                }
                .frame(height: 2.5)
            }
            .background(palette.elevatedCard.opacity(0.97))
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(palette.accent.opacity(0.35), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.24), radius: 12, y: 5)
        }
    }
}
