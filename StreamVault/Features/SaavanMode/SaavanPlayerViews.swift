import SwiftUI

/// Floating audio-only mini-player for साVAN Mode.
public struct SaavanMiniPlayerBar: View {
    @Environment(\.svPalette) private var palette
    @Environment(AppEnvironment.self) private var env

    public init() {}

    public var body: some View {
        let audio = env.playback.saavanEngine
        if let track = audio.currentTrack {
            let progress = audio.duration > 0 ? min(1, max(0, audio.currentTime / audio.duration)) : 0

            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    Button {
                        audio.isFullPlayerPresented = true
                    } label: {
                        HStack(spacing: 12) {
                            CachedAsyncImage(url: track.artworkURL) { palette.card }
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
                        ProgressView().controlSize(.small).tint(palette.accent).frame(width: 34, height: 34)
                    } else {
                        Button {
                            audio.togglePlayPause()
                        } label: {
                            Image(systemName: audio.isPlaying ? "pause.fill" : "play.fill")
                                .font(.title3.weight(.semibold))
                                .foregroundStyle(palette.accent)
                                .frame(width: 36, height: 36)
                        }
                        .buttonStyle(.plain)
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
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)

                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Rectangle().fill(palette.border.opacity(0.6))
                        Rectangle().fill(palette.accent).frame(width: geo.size.width * progress)
                    }
                }
                .frame(height: 2.5)
            }
            .background(palette.surface.opacity(0.98))
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(palette.accentSecondary.opacity(0.45), lineWidth: 1))
            .shadow(color: palette.accentSecondary.opacity(0.18), radius: 12, y: 5)
        }
    }
}

/// Full-screen audio-only player for साVAN Mode featuring live lyrics & recommendations from the API.
public struct SaavanFullPlayerView: View {
    @Environment(\.svPalette) private var palette
    @Environment(\.dismiss) private var dismiss
    @Environment(AppEnvironment.self) private var env

    private enum Pane: String, CaseIterable {
        case player = "Player"
        case queue = "Queue"
        case lyrics = "Lyrics"
    }

    @State private var activePane: Pane = .player
    @State private var isScrubbing: Bool = false
    @State private var scrubPosition: Double = 0
    @State private var fetchedLyrics: String?
    @State private var isLoadingLyrics: Bool = false
    @State private var recommendations: [MusicTrack] = []

    public init() {}

    public var body: some View {
        let audio = env.playback.saavanEngine

        VStack(spacing: 0) {
            HStack {
                Button { dismiss() } label: {
                    Image(systemName: "chevron.down")
                        .font(.headline.weight(.bold))
                        .foregroundStyle(palette.textPrimary)
                        .frame(width: 36, height: 36)
                        .background(palette.surface)
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)

                Spacer()

                Picker("View", selection: $activePane) {
                    ForEach(Pane.allCases, id: \.self) { pane in
                        Text(pane.rawValue).tag(pane)
                    }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 230)

                Spacer()

                Text("साVAN")
                    .font(.caption.weight(.black))
                    .foregroundStyle(palette.accent)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(palette.surface)
                    .clipShape(Capsule())
            }
            .padding(.horizontal, 18)
            .padding(.top, 14)
            .padding(.bottom, 12)

            if let track = audio.currentTrack {
                switch activePane {
                case .player:
                    playerPane(track: track, audio: audio)
                case .queue:
                    queuePane(audio: audio)
                case .lyrics:
                    lyricsPane(track: track)
                }
            }
        }
        .background(
            LinearGradient(colors: palette.heroGradient, startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
        )
        .task(id: audio.currentTrack?.id) {
            guard let track = audio.currentTrack else { return }
            isLoadingLyrics = true
            fetchedLyrics = await env.catalog.saavanClient.fetchLyrics(
                songID: track.id,
                baseURL: env.settings.saavanAPIBaseURL
            )
            isLoadingLyrics = false
            recommendations = (try? await env.catalog.saavanClient.fetchRecommendations(
                forSongID: track.id,
                limit: 8,
                quality: env.settings.audioQualityPreference,
                baseURL: env.settings.saavanAPIBaseURL
            )) ?? []
        }
    }

    private func playerPane(track: MusicTrack, audio: MusicAudioEngine) -> some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 20) {
                CachedAsyncImage(url: track.artworkURL) { palette.card }
                    .frame(width: 288, height: 288)
                    .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).stroke(palette.border, lineWidth: 1))
                    .shadow(color: palette.accentSecondary.opacity(0.25), radius: 20, y: 10)
                    .padding(.top, 6)

                VStack(spacing: 4) {
                    Text(track.title)
                        .font(.title2.weight(.bold))
                        .foregroundStyle(palette.textPrimary)
                        .multilineTextAlignment(.center)
                    Text("\(track.artistName) • \(track.albumTitle)")
                        .font(.subheadline)
                        .foregroundStyle(palette.textSecondary)
                        .multilineTextAlignment(.center)
                }
                .padding(.horizontal, 16)

                VStack(spacing: 6) {
                    Slider(
                        value: Binding(
                            get: { isScrubbing ? scrubPosition : audio.currentTime },
                            set: { scrubPosition = $0 }
                        ),
                        in: 0...max(1, audio.duration),
                        onEditingChanged: { editing in
                            isScrubbing = editing
                            if !editing { audio.seek(to: scrubPosition) }
                        }
                    )
                    .tint(palette.accent)

                    HStack {
                        Text(MediaTimeFormatter.format(seconds: isScrubbing ? scrubPosition : audio.currentTime))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(palette.textSecondary)
                        Spacer()
                        Text("-\(MediaTimeFormatter.format(seconds: max(0, audio.duration - (isScrubbing ? scrubPosition : audio.currentTime))))")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(palette.textSecondary)
                    }
                }
                .padding(.horizontal, 24)

                HStack(spacing: 26) {
                    Button { audio.toggleShuffle() } label: {
                        Image(systemName: "shuffle")
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(audio.isShuffleEnabled ? palette.accent : palette.textSecondary)
                    }
                    .buttonStyle(.plain)

                    Button { audio.previousTrack() } label: {
                        Image(systemName: "backward.fill")
                            .font(.title2.weight(.bold))
                            .foregroundStyle(palette.textPrimary)
                    }
                    .buttonStyle(.plain)

                    Button { audio.togglePlayPause() } label: {
                        ZStack {
                            Circle()
                                .fill(palette.accent)
                                .frame(width: 70, height: 70)
                                .shadow(color: palette.accentSecondary.opacity(0.35), radius: 14, y: 6)
                            if audio.isBuffering {
                                ProgressView().tint(.white)
                            } else {
                                Image(systemName: audio.isPlaying ? "pause.fill" : "play.fill")
                                    .font(.system(size: 26, weight: .bold))
                                    .foregroundStyle(.white)
                            }
                        }
                    }
                    .buttonStyle(.plain)

                    Button { audio.nextTrack() } label: {
                        Image(systemName: "forward.fill")
                            .font(.title2.weight(.bold))
                            .foregroundStyle(palette.textPrimary)
                    }
                    .buttonStyle(.plain)

                    Button { audio.cycleRepeatMode() } label: {
                        Image(systemName: audio.repeatMode.systemImage)
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(audio.repeatMode == .off ? palette.textSecondary : palette.accent)
                    }
                    .buttonStyle(.plain)
                }

                Menu {
                    ForEach(AudioQualityPreference.allCases) { q in
                        Button { audio.setAudioQuality(q) } label: {
                            HStack {
                                Text(q.title)
                                if env.settings.audioQualityPreference == q { Image(systemName: "checkmark") }
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "hifispeaker.fill").font(.caption2)
                        Text("Audio: \(env.settings.audioQualityPreference.shortLabel)").font(.caption2.weight(.semibold))
                    }
                    .foregroundStyle(palette.accent)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(palette.surface)
                    .clipShape(Capsule())
                    .overlay(Capsule().stroke(palette.border, lineWidth: 1))
                }

                if !recommendations.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        SectionHeaderRow(title: "Up Next Recommendations")
                        ForEach(recommendations.prefix(5)) { rec in
                            MusicTrackRow(
                                track: rec,
                                isCurrentTrack: false,
                                isPlaying: false,
                                onPlay: { env.playback.playSaavan(track: rec, inQueue: recommendations) },
                                onAddToQueue: { audio.addToQueue(rec) }
                            )
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 24)
                }
            }
        }
    }

    private func queuePane(audio: MusicAudioEngine) -> some View {
        List {
            ForEach(Array(audio.queue.enumerated()), id: \.element.id) { idx, item in
                Button { audio.jumpToQueueIndex(idx) } label: {
                    HStack(spacing: 12) {
                        CachedAsyncImage(url: item.artworkURL) { palette.card }
                            .frame(width: 44, height: 44)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(idx == audio.currentIndex ? palette.accent : palette.textPrimary)
                            Text(item.artistName)
                                .font(.caption)
                                .foregroundStyle(palette.textSecondary)
                        }
                        Spacer()
                    }
                }
                .listRowBackground(palette.surface)
            }
            .onDelete { audio.removeFromQueue(at: $0) }
            .onMove { audio.moveQueueItems(from: $0, to: $1) }
        }
        .scrollContentBackground(.hidden)
    }

    private func lyricsPane(track: MusicTrack) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(track.title).font(.headline).foregroundStyle(palette.textPrimary)
                Text(track.artistName).font(.subheadline).foregroundStyle(palette.accent)
                Divider()
                if isLoadingLyrics {
                    ProgressView().tint(palette.accent)
                } else if let text = fetchedLyrics ?? track.lyrics, !text.isEmpty {
                    Text(text)
                        .font(.title3.weight(.medium))
                        .lineSpacing(10)
                        .foregroundStyle(palette.textPrimary)
                } else {
                    EmptyCollectionCard(
                        icon: "quote.bubble",
                        title: "Lyrics Unavailable",
                        subtitle: "Lyrics were not provided for this song by the साVAN API."
                    )
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(24)
        }
    }
}

/// Pushed Album & Playlist Detail Views for native iOS left-edge swipe back in Music & साVAN modes.
public struct AlbumDetailView: View {
    @Environment(\.svPalette) private var palette
    @Environment(AppEnvironment.self) private var env

    let album: MusicAlbum
    let mode: AppMode
    @State private var tracks: [MusicTrack] = []
    @State private var isLoading: Bool = false

    public init(album: MusicAlbum, mode: AppMode) {
        self.album = album
        self.mode = mode
    }

    public var body: some View {
        let engine = mode == .saavan ? env.playback.saavanEngine : env.playback.musicEngine

        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 14) {
                    CachedAsyncImage(url: album.artworkURL) { palette.card }
                        .frame(width: 108, height: 108)
                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    VStack(alignment: .leading, spacing: 5) {
                        Text(album.title).font(.title3.weight(.bold)).foregroundStyle(palette.textPrimary)
                        Text(album.artistName).font(.subheadline).foregroundStyle(palette.textSecondary)
                        Text(String(album.releaseYear)).font(.caption).foregroundStyle(palette.textTertiary)
                    }
                    Spacer()
                }
                .padding(14)
                .background(palette.card)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))

                if isLoading {
                    ProgressView().tint(palette.accent).frame(maxWidth: .infinity).padding()
                } else {
                    let list = tracks.isEmpty ? album.tracks : tracks
                    ForEach(list) { track in
                        MusicTrackRow(
                            track: track,
                            isCurrentTrack: engine.currentTrack?.id == track.id,
                            isPlaying: engine.isPlaying,
                            onPlay: {
                                if mode == .saavan {
                                    env.playback.playSaavan(track: track, inQueue: list)
                                } else {
                                    env.playback.playMusic(track: track, inQueue: list)
                                }
                            },
                            onAddToQueue: { engine.addToQueue(track) }
                        )
                    }
                }
            }
            .padding(16)
        }
        .background(palette.canvas.ignoresSafeArea())
        .navigationTitle(album.title)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            guard album.tracks.isEmpty && mode == .saavan else { return }
            isLoading = true
            tracks = (try? await env.catalog.saavanClient.fetchAlbumSongs(
                albumID: album.id,
                quality: env.settings.audioQualityPreference,
                baseURL: env.settings.saavanAPIBaseURL
            )) ?? []
            isLoading = false
        }
    }
}

public struct PlaylistDetailView: View {
    @Environment(\.svPalette) private var palette
    @Environment(AppEnvironment.self) private var env

    let playlist: MediaPlaylist
    let mode: AppMode
    @State private var tracks: [MusicTrack] = []
    @State private var isLoading: Bool = false

    public init(playlist: MediaPlaylist, mode: AppMode) {
        self.playlist = playlist
        self.mode = mode
    }

    public var body: some View {
        let engine = mode == .saavan ? env.playback.saavanEngine : env.playback.musicEngine

        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 14) {
                    CachedAsyncImage(url: playlist.artworkURL) { palette.card }
                        .frame(width: 96, height: 96)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    VStack(alignment: .leading, spacing: 5) {
                        Text(playlist.title).font(.title3.weight(.bold)).foregroundStyle(palette.textPrimary)
                        Text(playlist.subtitle).font(.subheadline).foregroundStyle(palette.textSecondary)
                    }
                    Spacer()
                }
                .padding(14)
                .background(palette.card)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))

                if isLoading {
                    ProgressView().tint(palette.accent).frame(maxWidth: .infinity).padding()
                } else if mode == .video {
                    ForEach(playlist.videoItems) { video in
                        VideoFeedCard(video: video) {
                            env.playback.playVideo(video)
                        }
                    }
                } else {
                    let list = tracks.isEmpty ? playlist.musicTracks : tracks
                    ForEach(list) { track in
                        MusicTrackRow(
                            track: track,
                            isCurrentTrack: engine.currentTrack?.id == track.id,
                            isPlaying: engine.isPlaying,
                            onPlay: {
                                if mode == .saavan {
                                    env.playback.playSaavan(track: track, inQueue: list)
                                } else {
                                    env.playback.playMusic(track: track, inQueue: list)
                                }
                            },
                            onAddToQueue: { engine.addToQueue(track) }
                        )
                    }
                }
            }
            .padding(16)
        }
        .background(palette.canvas.ignoresSafeArea())
        .navigationTitle(playlist.title)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            guard playlist.musicTracks.isEmpty && mode == .saavan else { return }
            isLoading = true
            tracks = (try? await env.catalog.saavanClient.fetchPlaylistSongs(
                playlistID: playlist.id,
                quality: env.settings.audioQualityPreference,
                baseURL: env.settings.saavanAPIBaseURL
            )) ?? []
            isLoading = false
        }
    }
}
