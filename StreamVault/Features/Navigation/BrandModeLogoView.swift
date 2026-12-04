import SwiftUI

/// Top-left Brand & Mode Identity View across all three independent modes:
/// - Video Mode: Red rectangular play badge + REy. glitch wordmark
/// - Music Mode: Music-note badge + REy. glitch wordmark
/// - साVAN Mode: Mint-green glitched साVAN logo + साVAN identity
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
                    switch mode {
                    case .video:
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [palette.brandPlayRed, palette.brandPlayRed.opacity(0.84)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .frame(width: 38, height: 27)
                            .shadow(color: palette.brandPlayRed.opacity(0.35), radius: 5, y: 2)
                            .overlay {
                                Image(systemName: "play.fill")
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundStyle(.white)
                                    .offset(x: 1)
                            }
                            .transition(.scale(scale: 0.75).combined(with: .opacity))

                    case .music:
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [palette.accent, palette.accentSecondary],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .frame(width: 38, height: 27)
                            .shadow(color: palette.accent.opacity(0.38), radius: 5, y: 2)
                            .overlay {
                                Image(systemName: "music.note")
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundStyle(.white)
                            }
                            .transition(.scale(scale: 0.75).combined(with: .opacity))

                    case .saavan:
                        Image("SaavanLogo")
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: 34, height: 34)
                            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .stroke(palette.accentSecondary.opacity(0.55), lineWidth: 1)
                            )
                            .shadow(color: palette.accentSecondary.opacity(0.25), radius: 6, y: 2)
                            .transition(.scale(scale: 0.75).combined(with: .opacity))
                    }
                }
                .frame(width: 38, height: 34)

                VStack(alignment: .leading, spacing: 0) {
                    if mode == .saavan {
                        SaavanGlitchWordmark(fontSize: 19)
                    } else {
                        ReyGlitchWordmark(fontSize: 19, textColor: palette.textPrimary)
                    }
                    Text(mode.subtitle)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(mode == .video ? palette.brandPlayRed : palette.accent)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.impact(weight: .medium), trigger: mode)
        .accessibilityLabel(mode == .saavan ? "साVAN Mode Logo" : "REy. \(mode.displayName) Mode Logo")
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

/// Clean, minimal साVAN wordmark with subtle emerald digital-glitch displacement.
public struct SaavanGlitchWordmark: View {
    let fontSize: CGFloat

    public init(fontSize: CGFloat = 19) {
        self.fontSize = fontSize
    }

    public var body: some View {
        ZStack {
            Text("साVAN")
                .font(.system(size: fontSize, weight: .black))
                .foregroundStyle(Color(red: 0.08, green: 0.72, blue: 0.42).opacity(0.65))
                .offset(x: 1.2, y: -0.3)
            Text("साVAN")
                .font(.system(size: fontSize, weight: .black))
                .foregroundStyle(Color(red: 0.03, green: 0.28, blue: 0.15))
        }
        .accessibilityLabel("साVAN")
    }
}
