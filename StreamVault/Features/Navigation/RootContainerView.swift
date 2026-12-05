import SwiftUI

/// Root adaptive iOS shell hosting THREE independent NavigationStacks (Video, Music, साVAN)
/// so each mode preserves its own native navigation history, search results, scroll context,
/// and Apple left-edge interactive swipe-back gestures without ever redirecting to Home.
public struct RootContainerView: View {
    @Environment(\.svPalette) private var palette
    @Environment(AppEnvironment.self) private var env

    public init() {}

    public var body: some View {
        @Bindable var appEnv = env
        @Bindable var playback = env.playback

        VStack(spacing: 0) {
            // Keep each mode's NavigationStack mounted with its own preserved NavigationPath
            ZStack(alignment: .bottom) {
                switch playback.currentMode {
                case .video:
                    modeNavigationHost(mode: .video, path: $appEnv.videoPath) {
                        videoModeRoot(tab: playback.videoTab)
                    }
                case .music:
                    modeNavigationHost(mode: .music, path: $appEnv.musicPath) {
                        musicModeRoot(tab: playback.musicTab)
                    }
                case .saavan:
                    modeNavigationHost(mode: .saavan, path: $appEnv.saavanPath) {
                        saavanModeRoot(tab: playback.saavanTab)
                    }
                }

                // Mode-isolated floating mini-player + live PiP anchor (keeps system PiP alive when navigating away)
                if playback.currentMode == .video,
                   playback.videoEngine.currentVideo != nil,
                   !playback.isVideoPlayerPresented {
                    ZStack {
                        PersistentVideoPiPAnchorView(engine: playback.videoEngine)
                            .frame(width: 1, height: 1)
                            .opacity(0.01)
                            .allowsHitTesting(false)

                        VideoMiniPlayerBar()
                            .padding(.horizontal, 12)
                            .padding(.bottom, 8)
                    }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                } else if playback.currentMode == .music,
                          playback.musicEngine.currentTrack != nil {
                    MusicMiniPlayerBar()
                        .padding(.horizontal, 12)
                        .padding(.bottom, 8)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                } else if playback.currentMode == .saavan,
                          playback.saavanEngine.currentTrack != nil {
                    SaavanMiniPlayerBar()
                        .padding(.horizontal, 12)
                        .padding(.bottom, 8)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }

            // Strictly 4 bottom navigation destinations: Home, Explore, Subscriptions, Library
            StreamVaultBottomTabBar(
                mode: playback.currentMode,
                selectedTab: Binding(
                    get: { playback.selectedTab },
                    set: { playback.selectedTab = $0 }
                )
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
        .sheet(isPresented: Binding(
            get: { playback.currentMode == .saavan && playback.saavanEngine.isFullPlayerPresented },
            set: { playback.saavanEngine.isFullPlayerPresented = $0 }
        )) {
            SaavanFullPlayerView()
                .environment(\.svPalette, palette)
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $appEnv.isProfilePresented) {
            ProfileSheetView()
                .environment(\.svPalette, palette)
                .presentationDragIndicator(.visible)
        }
    }

    /// Wraps each mode in a native NavigationStack with interactive left-edge back swipe
    /// and route destinations (Search, Channel/Artist, Album, Playlist).
    private func modeNavigationHost<Content: View>(
        mode: AppMode,
        path: Binding<[ModeRoute]>,
        @ViewBuilder root: () -> Content
    ) -> some View {
        NavigationStack(path: path) {
            VStack(spacing: 0) {
                StreamVaultTopBar()

                if !env.networkMonitor.isConnected {
                    OfflineStatusBanner()
                        .padding(.horizontal, 16)
                        .padding(.top, 8)
                }

                if mode == .video, let restoredMsg = env.playback.restoredVideoBannerMessage {
                    restoredVideoBanner(message: restoredMsg)
                        .padding(.horizontal, 16)
                        .padding(.top, 8)
                }

                root()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .background(palette.canvas.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: ModeRoute.self) { route in
                switch route {
                case .search:
                    UnifiedSearchView(mode: mode)
                        .environment(\.svPalette, palette)
                case .channel(let channel):
                    ChannelDetailView(channel: channel, mode: mode)
                        .environment(\.svPalette, palette)
                case .album(let album):
                    AlbumDetailView(album: album, mode: mode)
                        .environment(\.svPalette, palette)
                case .playlist(let playlist):
                    PlaylistDetailView(playlist: playlist, mode: mode)
                        .environment(\.svPalette, palette)
                }
            }
        }
    }

    @ViewBuilder
    private func videoModeRoot(tab: AppTab) -> some View {
        switch tab {
        case .home: VideoHomeView()
        case .explore: VideoExploreView()
        case .subscriptions: VideoSubscriptionsView()
        case .library: VideoLibraryView()
        }
    }

    @ViewBuilder
    private func musicModeRoot(tab: AppTab) -> some View {
        switch tab {
        case .home: MusicHomeView()
        case .explore: MusicExploreView()
        case .subscriptions: MusicSubscriptionsView()
        case .library: MusicLibraryView()
        }
    }

    @ViewBuilder
    private func saavanModeRoot(tab: AppTab) -> some View {
        switch tab {
        case .home: SaavanHomeView()
        case .explore: SaavanExploreView()
        case .subscriptions: SaavanSubscriptionsView()
        case .library: SaavanLibraryView()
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

/// Custom native-feeling 4-destination bottom navigation bar with safe-area padding for iPhone.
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
