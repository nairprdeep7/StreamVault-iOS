import SwiftUI

/// Persistent top navigation bar with:
/// - Top-left: Mode identity logo (cycles enabled modes on tap)
/// - Top-right: Native pushed Search button + Profile avatar button
/// - Adaptive Mode Switcher pill bar showing ONLY enabled modes (Video / Music / साVAN)
public struct StreamVaultTopBar: View {
    @Environment(\.svPalette) private var palette
    @Environment(AppEnvironment.self) private var env

    public init() {}

    public var body: some View {
        let enabledModes = env.settings.enabledModes

        VStack(spacing: 8) {
            HStack(spacing: 10) {
                BrandModeLogoView(mode: env.playback.currentMode) {
                    env.playback.toggleMode()
                }

                Spacer(minLength: 6)

                // Push native Search screen onto the active mode's NavigationStack
                Button {
                    env.openSearch()
                } label: {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(palette.textPrimary)
                        .frame(width: 38, height: 38)
                        .background(palette.card)
                        .clipShape(Circle())
                        .overlay(Circle().stroke(palette.border.opacity(0.8), lineWidth: 1))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Search \(env.playback.currentMode.displayName)")

                // Top-right Profile button (always top-right across all 3 modes)
                Button {
                    env.isProfilePresented = true
                } label: {
                    ZStack {
                        Circle()
                            .fill(
                                LinearGradient(
                                    colors: [palette.accent, palette.accentSecondary],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .frame(width: 38, height: 38)

                        Text(env.accountManager.activeProfile.initials)
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                    }
                    .overlay(Circle().stroke(palette.surface, lineWidth: 2))
                    .shadow(color: palette.accent.opacity(0.25), radius: 5, y: 2)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Profile: \(env.accountManager.activeProfile.displayName)")
            }

            // Visible 3-mode switcher pill bar (only shown when 2+ modes are enabled in Settings)
            if enabledModes.count > 1 {
                HStack(spacing: 6) {
                    ForEach(enabledModes) { mode in
                        let isSelected = env.playback.currentMode == mode
                        Button {
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.82)) {
                                env.playback.switchMode(to: mode)
                            }
                        } label: {
                            HStack(spacing: 5) {
                                if mode == .video {
                                    Image(systemName: "play.rectangle.fill")
                                        .font(.caption2.weight(.bold))
                                } else if mode == .music {
                                    Image(systemName: "music.note")
                                        .font(.caption2.weight(.bold))
                                }
                                Text(mode.displayName)
                                    .font(.caption.weight(isSelected ? .bold : .semibold))
                                    .lineLimit(1)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 7)
                            .background(isSelected ? palette.accent : palette.card)
                            .foregroundStyle(isSelected ? .white : palette.textPrimary)
                            .clipShape(Capsule())
                            .overlay(
                                Capsule().stroke(isSelected ? palette.accent : palette.border.opacity(0.8), lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                        .sensoryFeedback(.selection, trigger: isSelected)
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 10)
        .background(palette.canvas.opacity(0.95))
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(palette.border.opacity(0.55))
                .frame(height: 0.5)
        }
    }
}
