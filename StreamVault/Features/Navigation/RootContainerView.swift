import SwiftUI

/// Root adaptive iOS shell hosting the two completely isolated operating modes
/// (Video Mode & Music Mode) with exactly four bottom navigation destinations.
public struct RootContainerView: View {
    @Environment(\.svPalette) private var palette
    @Environment(AppEnvironment.self) private var env

    public init() {}

    public var body: some View {
        @Bindable var appEnv = env
        @Bindable var playback = env.playback

        VStack(spacing: 0) {
            StreamVaultTopBar()

            if !env.networkMonitor.isConnected {
                OfflineStatusBanner()
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
            }

            if playback.currentMode == .video, let restoredMsg = playback.restoredVideoBannerMessage {
                restoredVideoBanner(message: restoredMsg)
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
            }

            // Strictly isolated content area per mode
            ZStack(alignment: .bottom) {
                Group {
                    if playback.currentMode == .video {
                        videoModeContent(tab: playback.selectedTab)
                            .transition(.opacity.animation(.easeInOut(duration: 0.2)))
                    } else {
                        musicModeContent(tab: playback.selectedTab)
                            .transition(.opacity.animation(.easeInOut(duration: 0.2)))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                // Mode-specific floating mini-player (strictly never cross-mode)
                if playback.currentMode == .video,
                   playback.videoEngine.currentVideo != nil,
                   !playback.isVideoPlayerPresented {
                    VideoMiniPlayerBar()
                        .padding(.horizontal, 12)
                        .padding(.bottom, 8)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                } else if playback.currentMode == .music,
                          playback.musicEngine.currentTrack != nil {
                    MusicMiniPlayerBar()
                        .padding(.horizontal, 12)
                        .padding(.bottom, 8)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }

            // Strictly 4 bottom navigation destinations: Home, Explore, Subscriptions, Library
            StreamVaultBottomTabBar(
                mode: playback.currentMode,
                selectedTab: $playback.selectedTab
            )
        }
        .background(palette.canvas.ignoresSafeArea())
        .task(id: playback.currentMode) {
            await env.bootstrapActiveModeData()
        }
        .fullScreenCover(isPresented: $playback.isVideoPlayerPresented) {
            if playback.currentMode == .video {
                VideoPlayerSheetView()
                    .environment(\.svPalette, palette)
            }
        }
        .sheet(isPresented: Binding(
            get: { playback.currentMode == .music && playback.musicEngine.isFullPlayerPresented },
            set: { playback.musicEngine.isFullPlayerPresented = $0 }
        )) {
            MusicFullPlayerView()
                .environment(\.svPalette, palette)
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $appEnv.isSearchPresented) {
            UnifiedSearchView()
                .environment(\.svPalette, palette)
        }
        .sheet(isPresented: $appEnv.isProfilePresented) {
            ProfileSheetView()
                .environment(\.svPalette, palette)
        }
        .sheet(item: $appEnv.activeChannelSheet) { channel in
            ChannelDetailView(channel: channel, mode: playback.currentMode)
                .environment(\.svPalette, palette)
        }
    }

    @ViewBuilder
    private func videoModeContent(tab: AppTab) -> some View {
        switch tab {
        case .home:
            VideoHomeView()
        case .explore:
            VideoExploreView()
        case .subscriptions:
            VideoSubscriptionsView()
        case .library:
            VideoLibraryView()
        }
    }

    @ViewBuilder
    private func musicModeContent(tab: AppTab) -> some View {
        switch tab {
        case .home:
            MusicHomeView()
        case .explore:
            MusicExploreView()
        case .subscriptions:
            MusicSubscriptionsView()
        case .library:
            MusicLibraryView()
        }
    }

    private func restoredVideoBanner(message: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "arrow.counterclockwise.circle.fill")
                .foregroundStyle(palette.accent)
            Text(message)
                .font(.caption.weight(.medium))
                .foregroundStyle(palette.textPrimary)
                .lineLimit(2)
            Spacer()
            Button("Resume") {
                env.playback.isVideoPlayerPresented = true
                env.playback.videoEngine.play()
                env.playback.dismissRestoredBanner()
            }
            .font(.caption.weight(.bold))
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(palette.accent)
            .foregroundStyle(.white)
            .clipShape(Capsule())

            Button {
                env.playback.dismissRestoredBanner()
            } label: {
                Image(systemName: "xmark")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(palette.textTertiary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss restored video banner")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(palette.card)
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(palette.accent.opacity(0.45), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

/// Custom native-feeling 4-destination bottom navigation bar with safe-area padding for iPhone 18 Pro Max.
private struct StreamVaultBottomTabBar: View {
    @Environment(\.svPalette) private var palette
    let mode: AppMode
    @Binding var selectedTab: AppTab

    var body: some View {
        HStack(spacing: 4) {
            ForEach(AppTab.allCases) { tab in
                let isSelected = selectedTab == tab
                Button {
                    withAnimation(.snappy(duration: 0.2)) {
                        selectedTab = tab
                    }
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: tab.systemImage(for: mode, selected: isSelected))
                            .font(.system(size: 20, weight: isSelected ? .semibold : .regular))
                            .symbolEffect(.bounce, value: isSelected)
                        Text(tab.title)
                            .font(.caption2.weight(isSelected ? .bold : .medium))
                            .lineLimit(1)
                    }
                    .foregroundStyle(isSelected ? palette.accent : palette.textSecondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(isSelected ? palette.accentSubtle : .clear)
                    )
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tab.title)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(.horizontal, 10)
        .padding(.top, 6)
        .padding(.bottom, 6)
        .background(palette.surface.opacity(0.96))
        .overlay(alignment: .top) {
            Rectangle()
                .fill(palette.border.opacity(0.7))
                .frame(height: 0.5)
        }
    }
}
