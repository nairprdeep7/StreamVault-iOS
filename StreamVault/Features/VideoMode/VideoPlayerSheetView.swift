import SwiftUI
import UIKit

/// Full-featured native iOS Video Player for Video Mode ONLY.
/// Includes Play/Pause, ±10s seek, double-tap seek, brightness & volume vertical gestures,
/// fullscreen landscape toggle, 0.25x–2.5x speeds, genuine source quality selector (144p–8K),
/// captions/subtitles, Picture-in-Picture, and playback position memory.
/// Intentionally excludes Comments, Download, Join, and Like buttons.
public struct VideoPlayerSheetView: View {
    @Environment(\.svPalette) private var palette
    @Environment(\.dismiss) private var dismiss
    @Environment(AppEnvironment.self) private var env

    @State private var showControls: Bool = true
    @State private var isScrubbing: Bool = false
    @State private var scrubPosition: Double = 0
    @State private var isLandscapeFullScreen: Bool = false
    @State private var showQualitySheet: Bool = false
    @State private var showSpeedSheet: Bool = false
    @State private var showCaptionsSheet: Bool = false
    @State private var showPlaylistPicker: Bool = false
    @State private var showPlayerSettingsSheet: Bool = false
    @State private var gestureFeedbackText: String?
    @State private var seekIndicatorDelta: Int?
    @State private var screenBrightness: CGFloat = UIScreen.main.brightness
    @State private var edgeSwipeOffset: CGFloat = 0

    public init() {}

    public var body: some View {
        let engine = env.playback.videoEngine
        let profileID = env.accountManager.activeProfile.id

        GeometryReader { geo in
            let isLandscape = geo.size.width > geo.size.height || isLandscapeFullScreen

            VStack(spacing: 0) {
                // Video viewport
                ZStack {
                    Color.black

                    if let video = engine.currentVideo {
                        if video.sourceKind == .nativeAuthorisedHLS {
                            NativeAVPlayerSurface(engine: engine)
                        } else if let ytID = video.youTubeVideoID {
                            YouTubeCompliancePlayerView(
                                host: engine.youTubeHost,
                                videoID: ytID,
                                startSeconds: Int(engine.currentTime),
                                isPlaying: engine.isPlaying,
                                pipEnabled: env.settings.videoPiPEnabled
                            )
                        }
                    }

                    // Gesture layer (double-tap left/right seek, vertical brightness/volume drag)
                    if engine.currentVideo?.sourceKind == .nativeAuthorisedHLS {
                        gestureInteractionLayer(in: geo.size)
                    }

                    // Buffering spinner
                    if engine.isBuffering {
                        ProgressView()
                            .tint(.white)
                            .scaleEffect(1.3)
                            .padding(18)
                            .background(.black.opacity(0.5))
                            .clipShape(Circle())
                    }

                    // Double-tap seek feedback
                    if let delta = seekIndicatorDelta {
                        HStack(spacing: 6) {
                            Image(systemName: delta > 0 ? "goforward.10" : "gobackward.10")
                            Text(delta > 0 ? "+10s" : "-10s")
                                .font(.headline.weight(.bold))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                        .background(.black.opacity(0.68))
                        .clipShape(Capsule())
                        .transition(.scale.combined(with: .opacity))
                    }

                    // Brightness / Volume HUD
                    if let feedback = gestureFeedbackText {
                        Text(feedback)
                            .font(.subheadline.weight(.bold).monospacedDigit())
                            .foregroundStyle(.white)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .background(.black.opacity(0.72))
                            .clipShape(Capsule())
                    }

                    // Error overlay with Retry
                    if let errorText = engine.errorMessage {
                        VStack(spacing: 12) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.title)
                                .foregroundStyle(palette.warning)
                            Text(errorText)
                                .font(.subheadline)
                                .foregroundStyle(.white)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 24)
                            Button("Retry Playback") {
                                engine.retryCurrentVideo()
                            }
                            .font(.subheadline.weight(.bold))
                            .padding(.horizontal, 18)
                            .padding(.vertical, 9)
                            .background(palette.accent)
                            .foregroundStyle(.white)
                            .clipShape(Capsule())
                        }
                        .padding(20)
                        .background(.black.opacity(0.82))
                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    }

                    // Controls Overlay
                    if showControls && engine.errorMessage == nil {
                        playerControlsOverlay(engine: engine, isLandscape: isLandscape)
                            .transition(.opacity.animation(.easeInOut(duration: 0.18)))
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: isLandscape ? geo.size.height : max(230, geo.size.width * 9 / 16))

                // Below-player video info & Up Next (portrait mode)
                if !isLandscape, let video = engine.currentVideo {
                    belowPlayerDetails(video: video, engine: engine, profileID: profileID)
                }
            }
            .background(palette.canvas.ignoresSafeArea())
            .offset(x: edgeSwipeOffset)
            .overlay(alignment: .leading) {
                // Non-intrusive Apple-style left-edge interactive swipe-back strip
                // Returns directly to Search Results or previous screen without touching scrolls/sliders
                if !isLandscape {
                    Color.clear
                        .frame(width: 22)
                        .contentShape(Rectangle())
                        .gesture(
                            DragGesture(minimumDistance: 12)
                                .onChanged { value in
                                    if value.translation.width > 0 && abs(value.translation.width) > abs(value.translation.height) {
                                        edgeSwipeOffset = value.translation.width * 0.65
                                    }
                                }
                                .onEnded { value in
                                    if value.translation.width > 90 || value.predictedEndTranslation.width > 160 {
                                        withAnimation(.easeOut(duration: 0.18)) {
                                            edgeSwipeOffset = 0
                                            engine.handlePlayerScreenDismissed()
                                            env.playback.isVideoPlayerPresented = false
                                        }
                                    } else {
                                        withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                                            edgeSwipeOffset = 0
                                        }
                                    }
                                }
                        )
                }
            }
        }
        .statusBarHidden(isLandscapeFullScreen)
        .sheet(isPresented: $showQualitySheet) {
            videoQualitySheet(engine: engine)
                .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $showSpeedSheet) {
            playbackSpeedSheet(engine: engine)
                .presentationDetents([.medium])
        }
        .sheet(isPresented: $showCaptionsSheet) {
            captionsSheet(engine: engine)
                .presentationDetents([.fraction(0.4), .medium])
        }
        .sheet(isPresented: $showPlaylistPicker) {
            if let video = engine.currentVideo {
                addToPlaylistSheet(video: video, profileID: profileID)
                    .presentationDetents([.medium])
            }
        }
        .sheet(isPresented: $showPlayerSettingsSheet) {
            videoPlayerSettingsSheet(engine: engine)
                .presentationDetents([.medium])
        }
    }

    private func gestureInteractionLayer(in size: CGSize) -> some View {
        HStack(spacing: 0) {
            // Left half: double-tap -10s, vertical drag brightness
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture(count: 2) {
                    env.playback.videoEngine.seekBy(-10)
                    flashSeekIndicator(-10)
                }
                .onTapGesture(count: 1) {
                    withAnimation { showControls.toggle() }
                }
                .gesture(
                    DragGesture(minimumDistance: 16)
                        .onChanged { value in
                            guard abs(value.translation.height) > abs(value.translation.width) else { return }
                            let delta = -value.translation.height / 240.0
                            let next = min(1.0, max(0.05, screenBrightness + delta))
                            UIScreen.main.brightness = next
                            gestureFeedbackText = "Brightness \(Int(next * 100))%"
                        }
                        .onEnded { _ in
                            screenBrightness = UIScreen.main.brightness
                            clearGestureFeedbackSoon()
                        }
                )

            // Right half: double-tap +10s, vertical drag volume
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture(count: 2) {
                    env.playback.videoEngine.seekBy(10)
                    flashSeekIndicator(10)
                }
                .onTapGesture(count: 1) {
                    withAnimation { showControls.toggle() }
                }
                .gesture(
                    DragGesture(minimumDistance: 16)
                        .onChanged { value in
                            guard abs(value.translation.height) > abs(value.translation.width) else { return }
                            let delta = Float(-value.translation.height / 240.0)
                            let next = min(1.0, max(0.0, env.playback.videoEngine.volume + delta * 0.12))
                            env.playback.videoEngine.setVolume(next)
                            gestureFeedbackText = "Volume \(Int(next * 100))%"
                        }
                        .onEnded { _ in
                            clearGestureFeedbackSoon()
                        }
                )
        }
    }

    private func playerControlsOverlay(engine: VideoPlayerEngine, isLandscape: Bool) -> some View {
        VStack {
            // Top bar
            HStack(spacing: 14) {
                Button {
                    if isLandscapeFullScreen {
                        isLandscapeFullScreen = false
                    } else {
                        engine.handlePlayerScreenDismissed()
                        env.playback.isVideoPlayerPresented = false
                    }
                } label: {
                    Image(systemName: isLandscapeFullScreen ? "arrow.down.right.and.arrow.up.left" : "chevron.down")
                        .font(.headline.weight(.bold))
                        .foregroundStyle(.white)
                        .frame(width: 36, height: 36)
                        .background(.black.opacity(0.45))
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Minimize video player")

                Spacer()

                if engine.currentVideo?.sourceKind == .nativeAuthorisedHLS {
                    // Captions toggle
                    Button {
                        showCaptionsSheet = true
                    } label: {
                        Image(systemName: engine.selectedCaptionID != nil ? "captions.bubble.fill" : "captions.bubble")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(width: 36, height: 36)
                            .background(.black.opacity(0.45))
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Captions and subtitles")

                    // Quality pill
                    Button {
                        showQualitySheet = true
                    } label: {
                        Text(qualityBadgeText(engine: engine))
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(.black.opacity(0.55))
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)

                    // Speed pill
                    Button {
                        showSpeedSheet = true
                    } label: {
                        Text(formatSpeed(engine.playbackRate))
                            .font(.caption.weight(.bold).monospacedDigit())
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(.black.opacity(0.55))
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 12)

            Spacer()

            // Center transport
            if engine.currentVideo?.sourceKind == .nativeAuthorisedHLS {
                HStack(spacing: 36) {
                    Button {
                        engine.seekBy(-10)
                        flashSeekIndicator(-10)
                    } label: {
                        Image(systemName: "gobackward.10")
                            .font(.title2.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(width: 48, height: 48)
                            .background(.black.opacity(0.45))
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)

                    Button {
                        engine.togglePlayPause()
                    } label: {
                        Image(systemName: engine.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 30, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 64, height: 64)
                            .background(palette.accent.opacity(0.92))
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)

                    Button {
                        engine.seekBy(10)
                        flashSeekIndicator(10)
                    } label: {
                        Image(systemName: "goforward.10")
                            .font(.title2.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(width: 48, height: 48)
                            .background(.black.opacity(0.45))
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                }
            }

            Spacer()

            // Bottom progress scrubber & fullscreen button
            if engine.currentVideo?.sourceKind == .nativeAuthorisedHLS {
                VStack(spacing: 6) {
                    HStack(spacing: 10) {
                        Text(MediaTimeFormatter.format(seconds: isScrubbing ? scrubPosition : engine.currentTime))
                            .font(.caption2.weight(.semibold).monospacedDigit())
                            .foregroundStyle(.white)

                        Slider(
                            value: Binding(
                                get: { isScrubbing ? scrubPosition : engine.currentTime },
                                set: { scrubPosition = $0 }
                            ),
                            in: 0...max(1, engine.duration),
                            onEditingChanged: { editing in
                                isScrubbing = editing
                                if !editing {
                                    engine.seek(to: scrubPosition)
                                }
                            }
                        )
                        .tint(palette.accent)

                        Text(MediaTimeFormatter.format(seconds: engine.duration))
                            .font(.caption2.weight(.semibold).monospacedDigit())
                            .foregroundStyle(.white.opacity(0.85))

                        Button {
                            engine.toggleMute()
                        } label: {
                            Image(systemName: engine.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.white)
                        }
                        .buttonStyle(.plain)

                        Button {
                            withAnimation(.snappy) {
                                isLandscapeFullScreen.toggle()
                            }
                        } label: {
                            Image(systemName: isLandscape ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.white)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(isLandscape ? "Exit full screen" : "Enter full screen")
                    }
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 12)
                .background(
                    LinearGradient(
                        colors: [.clear, .black.opacity(0.75)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            }
        }
    }

    private func belowPlayerDetails(video: VideoItem, engine: VideoPlayerEngine, profileID: String) -> some View {
        let _ = env.profileStore.dataRevision
        let isSubbed = env.profileStore.isSubscribed(channelID: video.channelID, for: profileID)

        return ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(video.title)
                        .font(.title3.weight(.bold))
                        .foregroundStyle(palette.textPrimary)

                    Text("\(video.viewCountText) • \(video.category.rawValue) • \(video.formattedDuration)")
                        .font(.caption)
                        .foregroundStyle(palette.textSecondary)
                }

                if let notice = engine.backgroundComplianceNotice {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "pause.circle.fill")
                            .foregroundStyle(palette.warning)
                        Text(notice)
                            .font(.caption)
                            .foregroundStyle(palette.textPrimary)
                        Spacer(minLength: 4)
                        Button {
                            engine.dismissComplianceNotice()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(palette.textTertiary)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(12)
                    .background(palette.elevatedCard)
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(palette.warning.opacity(0.45), lineWidth: 1)
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }

                // Channel bar (Subscribe only — NO Join, NO Notifications, NO Download, NO Like;
                // video description intentionally excluded from UI while preserved in VideoItem API model)
                HStack(spacing: 12) {
                    CachedAsyncImage(url: video.channelAvatarURL) {
                        Circle().fill(palette.accentSubtle)
                    }
                    .frame(width: 42, height: 42)
                    .clipShape(Circle())

                    VStack(alignment: .leading, spacing: 2) {
                        Text(video.channelName)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(palette.textPrimary)
                        Text("Creator Channel")
                            .font(.caption)
                            .foregroundStyle(palette.textSecondary)
                    }
                    Spacer()

                    Button {
                        let ch = ChannelItem(
                            id: video.channelID,
                            name: video.channelName,
                            handle: "@\(video.channelName.lowercased().replacingOccurrences(of: " ", with: ""))",
                            avatarURL: video.channelAvatarURL ?? video.thumbnailURL,
                            subscriberCountText: "Creator Channel",
                            descriptionText: "",
                            isMusicCreator: false
                        )
                        _ = env.profileStore.toggleSubscription(channel: ch, for: profileID)
                    } label: {
                        Text(isSubbed ? "Subscribed" : "Subscribe")
                            .font(.caption.weight(.bold))
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .background(isSubbed ? palette.elevatedCard : palette.accent)
                            .foregroundStyle(isSubbed ? palette.textPrimary : .white)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
                .padding(12)
                .background(palette.card)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                // Quick action pills (Lower PiP button when PiP ON, Player Settings, Auto Play, Quality, Speed, Captions, Playlist, Mode Switch)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        if engine.canShowPiPButton {
                            Button {
                                engine.togglePictureInPicture()
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: engine.isPictureInPictureActive ? "pip.exit" : "pip.enter")
                                        .font(.caption.weight(.semibold))
                                    Text(engine.isPictureInPictureActive ? "Exit PiP" : "Picture-in-Picture")
                                        .font(.caption.weight(.semibold))
                                }
                                .foregroundStyle(engine.isPictureInPictureActive ? .white : palette.textPrimary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(engine.isPictureInPictureActive ? palette.accent : palette.card)
                                .clipShape(Capsule())
                                .overlay(Capsule().stroke(engine.isPictureInPictureActive ? palette.accent : palette.border, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }

                        actionChip(icon: "gearshape.fill", title: "Player Settings") {
                            showPlayerSettingsSheet = true
                        }

                        Button {
                            env.settings.videoAutoPlayNext.toggle()
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: env.settings.videoAutoPlayNext ? "play.circle.fill" : "stop.circle")
                                    .font(.caption.weight(.semibold))
                                Text(env.settings.videoAutoPlayNext ? "Auto Play: ON" : "Auto Play: OFF")
                                    .font(.caption.weight(.semibold))
                            }
                            .foregroundStyle(env.settings.videoAutoPlayNext ? .white : palette.textPrimary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(env.settings.videoAutoPlayNext ? palette.accent : palette.card)
                            .clipShape(Capsule())
                            .overlay(Capsule().stroke(env.settings.videoAutoPlayNext ? palette.accent : palette.border, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .sensoryFeedback(.selection, trigger: env.settings.videoAutoPlayNext)

                        if video.sourceKind == .nativeAuthorisedHLS {
                            actionChip(icon: "sparkles.tv", title: "Quality: \(qualityBadgeText(engine: engine))") {
                                showQualitySheet = true
                            }
                            actionChip(icon: "gauge.with.dots.needle.67percent", title: "Speed: \(formatSpeed(engine.playbackRate))") {
                                showSpeedSheet = true
                            }
                            actionChip(icon: "captions.bubble", title: engine.selectedCaptionID == nil ? "Captions: Off" : "Captions: On") {
                                showCaptionsSheet = true
                            }
                        }
                        actionChip(icon: "text.badge.plus", title: "Save to Playlist") {
                            showPlaylistPicker = true
                        }
                        if env.settings.isModeEnabled(.music) {
                            actionChip(icon: "music.note", title: "Switch to Music") {
                                env.playback.switchMode(to: .music)
                            }
                        }
                        if env.settings.isModeEnabled(.saavan) {
                            actionChip(icon: "sparkles", title: "Switch to साVAN") {
                                env.playback.switchMode(to: .saavan)
                            }
                        }
                    }
                }

                // Video description intentionally omitted from player UI (retained in API model only).
                // Up Next
                let upNext = env.catalog.allKnownVideos.filter { $0.id != video.id }.prefix(6)
                if !upNext.isEmpty {
                    SectionHeaderRow(title: "Up Next")
                    ForEach(Array(upNext)) { nextVideo in
                        VideoFeedCard(video: nextVideo) {
                            env.playback.playVideo(nextVideo)
                        }
                    }
                }
            }
            .padding(16)
        }
    }

    private func actionChip(icon: String, title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.caption.weight(.semibold))
                Text(title)
                    .font(.caption.weight(.semibold))
            }
            .foregroundStyle(palette.textPrimary)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(palette.card)
            .clipShape(Capsule())
            .overlay(Capsule().stroke(palette.border, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func videoQualitySheet(engine: VideoPlayerEngine) -> some View {
        NavigationStack {
            List {
                Section {
                    Button {
                        engine.setSharedQualityPreference(.autoHighestSuitable)
                        showQualitySheet = false
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Auto — Highest Suitable Quality")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(palette.textPrimary)
                                Text("Adapts to \(env.networkMonitor.tier.rawValue) bandwidth to minimize buffering")
                                    .font(.caption)
                                    .foregroundStyle(palette.textSecondary)
                            }
                            Spacer()
                            if env.settings.sharedVideoQuality == .autoHighestSuitable {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(palette.accent)
                            }
                        }
                    }
                } header: {
                    Text("Recommended (Shared Across All Profiles)")
                }

                Section {
                    if engine.availableVariants.isEmpty {
                        Text("This source provides a single adaptive stream without discrete resolution tiers. StreamVault never fabricates or upscales unavailable resolutions.")
                            .font(.caption)
                            .foregroundStyle(palette.textSecondary)
                    } else {
                        ForEach(engine.availableVariants.reversed()) { variant in
                            let isSelected = env.settings.sharedVideoQuality == .manual(variant.resolution)
                            Button {
                                engine.setSharedQualityPreference(.manual(variant.resolution))
                                showQualitySheet = false
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(variant.resolution.label)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(palette.textPrimary)
                                        Text("\(variant.resolution.dimensionSummary) • \(String(format: "%.1f Mbps", variant.bitrateBps / 1_000_000))")
                                            .font(.caption)
                                            .foregroundStyle(palette.textSecondary)
                                    }
                                    Spacer()
                                    if isSelected {
                                        Image(systemName: "checkmark.circle.fill")
                                            .foregroundStyle(palette.accent)
                                    }
                                }
                            }
                        }
                    }
                } header: {
                    Text("Available Source Resolutions")
                }
            }
            .navigationTitle("Video Quality")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { showQualitySheet = false }
                }
            }
        }
    }

    private func playbackSpeedSheet(engine: VideoPlayerEngine) -> some View {
        NavigationStack {
            List {
                ForEach(GlobalSettingsStore.supportedPlaybackSpeeds, id: \.self) { speed in
                    Button {
                        engine.setPlaybackSpeed(speed)
                        showSpeedSheet = false
                    } label: {
                        HStack {
                            Text(speed == 1.0 ? "1x (Normal)" : formatSpeed(speed))
                                .foregroundStyle(palette.textPrimary)
                            Spacer()
                            if abs(engine.playbackRate - speed) < 0.01 {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(palette.accent)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Playback Speed")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private func captionsSheet(engine: VideoPlayerEngine) -> some View {
        NavigationStack {
            List {
                Button {
                    engine.selectCaptionTrack(id: nil)
                    showCaptionsSheet = false
                } label: {
                    HStack {
                        Text("Off")
                            .foregroundStyle(palette.textPrimary)
                        Spacer()
                        if engine.selectedCaptionID == nil {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(palette.accent)
                        }
                    }
                }

                ForEach(engine.availableCaptionOptions) { track in
                    Button {
                        engine.selectCaptionTrack(id: track.id)
                        showCaptionsSheet = false
                    } label: {
                        HStack {
                            Text(track.displayName)
                                .foregroundStyle(palette.textPrimary)
                            Spacer()
                            if engine.selectedCaptionID == track.id {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(palette.accent)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Captions & Subtitles")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private func videoPlayerSettingsSheet(engine: VideoPlayerEngine) -> some View {
        NavigationStack {
            List {
                Section {
                    Toggle("Picture-in-Picture (PiP)", isOn: Binding(
                        get: { env.settings.videoPiPEnabled },
                        set: { engine.setPiPEnabled($0) }
                    ))
                    .tint(palette.accent)
                } header: {
                    Text("Floating Video Window")
                } footer: {
                    Text("When ON, the lower Picture-in-Picture button is available and videos can float when switching apps. When OFF, PiP is disabled without affecting normal playback or background audio.")
                }

                Section {
                    Toggle("Background Audio Playback", isOn: Binding(
                        get: { env.settings.videoBackgroundAudioEnabled },
                        set: { engine.setBackgroundAudioEnabled($0) }
                    ))
                    .tint(palette.accent)
                } header: {
                    Text("Background Audio (Independent of PiP)")
                } footer: {
                    Text("Continues playing video audio when returning to the Home Screen, switching apps, or locking the iPhone — even when Picture-in-Picture is OFF.")
                }

                Section("Playback") {
                    Toggle("Auto Play Next Video", isOn: Binding(
                        get: { env.settings.videoAutoPlayNext },
                        set: { env.settings.videoAutoPlayNext = $0 }
                    ))
                    .tint(palette.accent)
                }
            }
            .navigationTitle("Video Player Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { showPlayerSettingsSheet = false }
                }
            }
        }
    }

    private func addToPlaylistSheet(video: VideoItem, profileID: String) -> some View {
        let playlists = env.profileStore.fetchPlaylists(for: profileID, mode: .video)
        return NavigationStack {
            List {
                if playlists.isEmpty {
                    Text("No custom playlists yet for \(env.accountManager.activeProfile.displayName). Create one from Video Library → Playlists.")
                        .font(.subheadline)
                        .foregroundStyle(palette.textSecondary)
                } else {
                    ForEach(playlists, id: \.compositeKey) { pl in
                        Button {
                            env.profileStore.addItem(video.id, toPlaylist: pl.compositeKey)
                            showPlaylistPicker = false
                        } label: {
                            HStack {
                                Text(pl.title)
                                    .foregroundStyle(palette.textPrimary)
                                Spacer()
                                Text("\(pl.itemIDs.count) items")
                                    .font(.caption)
                                    .foregroundStyle(palette.textSecondary)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Save to Playlist")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { showPlaylistPicker = false }
                }
            }
        }
    }

    private func qualityBadgeText(engine: VideoPlayerEngine) -> String {
        switch env.settings.sharedVideoQuality {
        case .autoHighestSuitable:
            if let active = engine.activeVariant {
                return "Auto (\(active.resolution.label))"
            }
            return "Auto"
        case .manual(let res):
            return res.label
        }
    }

    private func formatSpeed(_ rate: Float) -> String {
        if rate == floor(rate) {
            return "\(Int(rate))x"
        }
        return String(format: "%.2gx", rate)
    }

    private func flashSeekIndicator(_ delta: Int) {
        withAnimation(.snappy) { seekIndicatorDelta = delta }
        Task {
            try? await Task.sleep(for: .milliseconds(650))
            withAnimation { seekIndicatorDelta = nil }
        }
    }

    private func clearGestureFeedbackSoon() {
        Task {
            try? await Task.sleep(for: .milliseconds(700))
            withAnimation { gestureFeedbackText = nil }
        }
    }
}
