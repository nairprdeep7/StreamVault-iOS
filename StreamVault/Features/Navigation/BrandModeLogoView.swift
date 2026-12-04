import SwiftUI

/// Top-left REy. Mode-Switching Brand Logo.
/// - Video Mode: Red rectangular play symbol + REy. glitch wordmark.
/// - Music Mode: Transforms smoothly into a music-note symbol + REy. glitch wordmark.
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
            HStack(spacing: 10) {
                ZStack {
                    if mode == .video {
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
                    ReyGlitchWordmark(fontSize: 20, textColor: palette.textPrimary)
                    Text(mode == .video ? "Video Mode" : "Music Audio")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(mode == .video ? palette.brandPlayRed : palette.accent)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.impact(weight: .medium), trigger: mode)
        .accessibilityLabel(mode == .video ? "REy. Video Mode Logo" : "REy. Music Mode Logo")
        .accessibilityHint(mode.accessibilitySwitchHint)
    }
}

/// Clean, razor-sharp REy. wordmark with subtle red digital-glitch chromatic offset.
public struct ReyGlitchWordmark: View {
    let fontSize: CGFloat
    let textColor: Color

    public init(fontSize: CGFloat = 20, textColor: Color = .white) {
        self.fontSize = fontSize
        self.textColor = textColor
    }

    public var body: some View {
        ZStack {
            Text("REy.")
                .font(.system(size: fontSize, weight: .black, design: .default))
                .foregroundStyle(Color(red: 1.0, green: 0.09, blue: 0.21).opacity(0.82))
                .offset(x: 1.4, y: -0.4)
            Text("REy.")
                .font(.system(size: fontSize, weight: .black, design: .default))
                .foregroundStyle(Color(red: 0.80, green: 0.04, blue: 0.15).opacity(0.55))
                .offset(x: -1.2, y: 0.4)
            Text("REy.")
                .font(.system(size: fontSize, weight: .black, design: .default))
                .foregroundStyle(textColor)
        }
        .accessibilityLabel("REy.")
    }
}
