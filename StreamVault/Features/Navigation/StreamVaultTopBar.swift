import SwiftUI

/// Persistent top navigation bar with:
/// - Top-left: Mode-switching brand logo (Red play rectangle <-> Music note)
/// - Top-right: Search access and Profile avatar button (never a bottom tab)
public struct StreamVaultTopBar: View {
    @Environment(\.svPalette) private var palette
    @Environment(AppEnvironment.self) private var env

    public init() {}

    public var body: some View {
        HStack(spacing: 12) {
            BrandModeLogoView(mode: env.playback.currentMode) {
                env.playback.toggleMode()
            }

            Spacer(minLength: 8)

            // Quick Search button
            Button {
                env.isSearchPresented = true
            } label: {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(palette.textPrimary)
                    .frame(width: 38, height: 38)
                    .background(palette.card)
                    .clipShape(Circle())
                    .overlay(
                        Circle()
                            .stroke(palette.border.opacity(0.8), lineWidth: 1)
                    )
            }
            .buttonStyle(.plain)
            .accessibilityLabel(env.playback.currentMode == .video ? "Search videos and channels" : "Search songs, artists, and albums")

            // Top-right Profile button (always top-right in both Video and Music modes)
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
                .overlay(
                    Circle()
                        .stroke(palette.surface, lineWidth: 2)
                )
                .shadow(color: palette.accent.opacity(0.25), radius: 5, y: 2)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Profile: \(env.accountManager.activeProfile.displayName)")
            .accessibilityHint("Switch accounts or open settings")
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 10)
        .background(palette.canvas.opacity(0.94))
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(palette.border.opacity(0.55))
                .frame(height: 0.5)
        }
    }
}
