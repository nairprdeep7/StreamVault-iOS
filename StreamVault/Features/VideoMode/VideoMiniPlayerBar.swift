import SwiftUI

/// Docked floating mini-player displayed ONLY inside Video Mode when a video is minimized.
public struct VideoMiniPlayerBar: View {
    @Environment(\.svPalette) private var palette
    @Environment(AppEnvironment.self) private var env

    public init() {}

    public var body: some View {
        let engine = env.playback.videoEngine
        if let video = engine.currentVideo {
            HStack(spacing: 10) {
                Button {
                    env.playback.isVideoPlayerPresented = true
                } label: {
                    HStack(spacing: 10) {
                        CachedAsyncImage(url: video.thumbnailURL) {
                            palette.elevatedCard
                        }
                        .frame(width: 68, height: 40)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                        VStack(alignment: .leading, spacing: 2) {
                            Text(video.title)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(palette.textPrimary)
                                .lineLimit(1)
                            Text("\(video.channelName) • \(MediaTimeFormatter.format(seconds: engine.currentTime))")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(palette.textSecondary)
                                .lineLimit(1)
                        }
                    }
                }
                .buttonStyle(.plain)

                Spacer(minLength: 4)

                Button {
                    engine.togglePlayPause()
                } label: {
                    Image(systemName: engine.isPlaying ? "pause.fill" : "play.fill")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(palette.textPrimary)
                        .frame(width: 34, height: 34)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(engine.isPlaying ? "Pause video" : "Play video")

                Button {
                    engine.teardownImmediately()
                } label: {
                    Image(systemName: "xmark")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(palette.textSecondary)
                        .frame(width: 30, height: 30)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close video player")
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(palette.elevatedCard.opacity(0.97))
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(palette.border, lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.22), radius: 10, y: 4)
        }
    }
}
