import SwiftUI

/// Top-left StreamVault Mode-Switching Brand Logo.
/// - Video Mode: Red rectangular play symbol.
/// - Music Mode: Transforms smoothly into a music-note symbol.
public struct BrandModeLogoView: View {
    @Environment(\.svPalette) private var palette
    let mode: AppMode
    let onToggle: () -> Void

    public init(mode: AppMode, onToggle: @escaping () -> Void) {
        self.mode = mode
        self.onToggle = onToggle
    }

    public var body: some View {
        Button {
            withAnimation(.spring(response: 0.34, dampingFraction: 0.78)) {
                onToggle()
            }
        } label: {
            HStack(spacing: 9) {
                ZStack {
                    if mode == .video {
                        // Video Mode: Red rectangular play symbol
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [palette.brandPlayRed, palette.brandPlayRed.opacity(0.84)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .frame(width: 40, height: 28)
                            .shadow(color: palette.brandPlayRed.opacity(0.35), radius: 6, y: 2)
                            .overlay {
                                Image(systemName: "play.fill")
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundStyle(.white)
                                    .offset(x: 1)
                            }
                            .transition(.scale(scale: 0.72).combined(with: .opacity))
                    } else {
                        // Music Mode: Music-note symbol
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [palette.accent, palette.accentSecondary],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .frame(width: 40, height: 28)
                            .shadow(color: palette.accent.opacity(0.4), radius: 6, y: 2)
                            .overlay {
                                Image(systemName: "music.note")
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundStyle(.white)
                            }
                            .transition(.scale(scale: 0.72).combined(with: .opacity))
                    }
                }
                .frame(width: 40, height: 28)

                VStack(alignment: .leading, spacing: 0) {
                    Text("StreamVault")
                        .font(.system(.headline, design: .rounded).weight(.bold))
                        .foregroundStyle(palette.textPrimary)
                    Text(mode == .video ? "Video Mode" : "Music Audio")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(mode == .video ? palette.brandPlayRed : palette.accent)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.impact(weight: .medium), trigger: mode)
        .accessibilityLabel(mode == .video ? "StreamVault Video Mode Logo" : "StreamVault Music Mode Logo")
        .accessibilityHint(mode.accessibilitySwitchHint)
    }
}
