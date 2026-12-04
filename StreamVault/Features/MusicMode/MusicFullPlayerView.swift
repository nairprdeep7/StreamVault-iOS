import SwiftUI

/// Full-screen audio-only Music Player.
/// Features album artwork, song & artist details, scrubber, Play/Pause, Previous, Next,
/// Shuffle, Repeat, Queue reordering, Lyrics sheet, and Lock-Screen / Background audio status.
/// Strictly renders ZERO video.
public struct MusicFullPlayerView: View {
    @Environment(\.svPalette) private var palette
    @Environment(\.dismiss) private var dismiss
    @Environment(AppEnvironment.self) private var env

    private enum DetailPane: String, CaseIterable {
        case nowPlaying = "Player"
        case queue = "Queue"
        case lyrics = "Lyrics"
    }

    @State private var activePane: DetailPane = .nowPlaying
    @State private var isScrubbing: Bool = false
    @State private var scrubPosition: Double = 0

    public init() {}

    public var body: some View {
        let audio = env.playback.musicEngine

        VStack(spacing: 0) {
            // Top bar with mode/pane switcher
            HStack {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.headline.weight(.bold))
                        .foregroundStyle(palette.textPrimary)
                        .frame(width: 36, height: 36)
                        .background(palette.card)
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Dismiss music player")

                Spacer()

                Picker("View", selection: $activePane) {
                    ForEach(DetailPane.allCases, id: \.self) { pane in
                        Text(pane.rawValue).tag(pane)
                    }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 230)

                Spacer()

                // Quick switch back to Video Mode (stops music immediately)
                Button {
                    env.playback.switchToVideoMode()
                    dismiss()
                } label: {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(palette.brandPlayRed)
                        .frame(width: 34, height: 24)
                        .overlay {
                            Image(systemName: "play.fill")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.white)
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Switch to Video Mode")
            }
            .padding(.horizontal, 18)
            .padding(.top, 14)
            .padding(.bottom, 12)

            if let track = audio.currentTrack {
                switch activePane {
                case .nowPlaying:
                    nowPlayingPane(track: track, audio: audio)
                case .queue:
                    queuePane(audio: audio)
                case .lyrics:
                    lyricsPane(track: track)
                }
            } else {
                Spacer()
                EmptyCollectionCard(
                    icon: "music.note",
                    title: "Nothing Playing",
                    subtitle: "Select any song in Music Mode to start audio-only playback."
                )
                .padding(24)
                Spacer()
            }
        }
        .background(
            LinearGradient(
                colors: palette.heroGradient,
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()
        )
    }

    private func nowPlayingPane(track: MusicTrack, audio: MusicAudioEngine) -> some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 22) {
                // High-resolution album artwork
                CachedAsyncImage(url: track.artworkURL) {
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .fill(palette.card)
                        .overlay {
                            Image(systemName: "music.note")
                                .font(.system(size: 54))
                                .foregroundStyle(palette.accent)
                        }
                }
                .frame(width: 296, height: 296)
                .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .stroke(palette.border.opacity(0.8), lineWidth: 1)
                )
                .shadow(color: palette.accent.opacity(audio.isPlaying ? 0.35 : 0.12), radius: audio.isPlaying ? 26 : 12, y: 12)
                .scaleEffect(audio.isPlaying ? 1.0 : 0.94)
                .animation(.spring(response: 0.4, dampingFraction: 0.75), value: audio.isPlaying)
                .padding(.top, 8)

                // Track metadata
                VStack(spacing: 5) {
                    Text(track.title)
                        .font(.title2.weight(.bold))
                        .foregroundStyle(palette.textPrimary)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)

                    Text("\(track.artistName) • \(track.albumTitle)")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(palette.textSecondary)
                        .multilineTextAlignment(.center)

                    HStack(spacing: 6) {
                        Image(systemName: env.settings.musicBackgroundAudioEnabled ? "lock.open.display" : "speaker.wave.2")
                            .font(.caption2)
                        Text(env.settings.musicBackgroundAudioEnabled ? "Audio-Only • Background & Lock Screen Active" : "Audio-Only Playback")
                            .font(.caption2.weight(.semibold))
                    }
                    .foregroundStyle(palette.accent)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .background(palette.accentSubtle)
                    .clipShape(Capsule())
                    .padding(.top, 4)
                }
                .padding(.horizontal, 16)

                // Scrubber
                VStack(spacing: 6) {
                    Slider(
                        value: Binding(
                            get: { isScrubbing ? scrubPosition : audio.currentTime },
                            set: { scrubPosition = $0 }
                        ),
                        in: 0...max(1, audio.duration),
                        onEditingChanged: { editing in
                            isScrubbing = editing
                            if !editing {
                                audio.seek(to: scrubPosition)
                            }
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

                // Main transport controls
                HStack(spacing: 28) {
                    Button {
                        audio.toggleShuffle()
                    } label: {
                        Image(systemName: "shuffle")
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(audio.isShuffleEnabled ? palette.accent : palette.textSecondary)
                            .frame(width: 40, height: 40)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Shuffle")

                    Button {
                        audio.previousTrack()
                    } label: {
                        Image(systemName: "backward.fill")
                            .font(.title2.weight(.bold))
                            .foregroundStyle(palette.textPrimary)
                            .frame(width: 48, height: 48)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Previous track")

                    Button {
                        audio.togglePlayPause()
                    } label: {
                        ZStack {
                            Circle()
                                .fill(palette.accent)
                                .frame(width: 72, height: 72)
                                .shadow(color: palette.accent.opacity(0.4), radius: 14, y: 6)
                            if audio.isBuffering {
                                ProgressView().tint(.white)
                            } else {
                                Image(systemName: audio.isPlaying ? "pause.fill" : "play.fill")
                                    .font(.system(size: 28, weight: .bold))
                                    .foregroundStyle(.white)
                                    .offset(x: audio.isPlaying ? 0 : 2)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(audio.isPlaying ? "Pause" : "Play")

                    Button {
                        audio.nextTrack()
                    } label: {
                        Image(systemName: "forward.fill")
                            .font(.title2.weight(.bold))
                            .foregroundStyle(palette.textPrimary)
                            .frame(width: 48, height: 48)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Next track")

                    Button {
                        audio.cycleRepeatMode()
                    } label: {
                        Image(systemName: audio.repeatMode.systemImage)
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(audio.repeatMode == .off ? palette.textSecondary : palette.accent)
                            .frame(width: 40, height: 40)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Repeat mode: \(audio.repeatMode.rawValue)")
                }

                // Audio Quality selector + Attribution footnote
                HStack(spacing: 12) {
                    Menu {
                        ForEach(AudioQualityPreference.allCases) { quality in
                            Button {
                                audio.setAudioQuality(quality)
                            } label: {
                                HStack {
                                    Text(quality.title)
                                    if env.settings.audioQualityPreference == quality {
                                        Image(systemName: "checkmark")
                                    }
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "hifispeaker.fill")
                                .font(.caption2)
                            Text("Audio: \(env.settings.audioQualityPreference.shortLabel)")
                                .font(.caption2.weight(.semibold))
                        }
                        .foregroundStyle(palette.accent)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(palette.card)
                        .clipShape(Capsule())
                        .overlay(Capsule().stroke(palette.border, lineWidth: 1))
                    }
                }

                Text("\(track.sourceAttribution) • \(track.genre.rawValue) • \(String(track.releaseYear))")
                    .font(.caption2)
                    .foregroundStyle(palette.textTertiary)
                    .padding(.bottom, 24)
            }
        }
    }

    private func queuePane(audio: MusicAudioEngine) -> some View {
        List {
            Section {
                ForEach(Array(audio.queue.enumerated()), id: \.element.id) { index, item in
                    Button {
                        audio.jumpToQueueIndex(index)
                    } label: {
                        HStack(spacing: 12) {
                            CachedAsyncImage(url: item.artworkURL) { palette.card }
                                .frame(width: 44, height: 44)
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(index == audio.currentIndex ? palette.accent : palette.textPrimary)
                                Text(item.artistName)
                                    .font(.caption)
                                    .foregroundStyle(palette.textSecondary)
                            }
                            Spacer()
                            if index == audio.currentIndex {
                                Image(systemName: "waveform")
                                    .foregroundStyle(palette.accent)
                            }
                        }
                    }
                    .listRowBackground(palette.card)
                }
                .onDelete { offsets in
                    audio.removeFromQueue(at: offsets)
                }
                .onMove { source, destination in
                    audio.moveQueueItems(from: source, to: destination)
                }
            } header: {
                Text("Up Next (\(audio.queue.count) Tracks)")
            }
        }
        .scrollContentBackground(.hidden)
    }

    private func lyricsPane(track: MusicTrack) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(track.title)
                    .font(.headline)
                    .foregroundStyle(palette.textPrimary)
                Text(track.artistName)
                    .font(.subheadline)
                    .foregroundStyle(palette.accent)

                Divider().background(palette.border)

                if let lyrics = track.lyrics, !lyrics.isEmpty {
                    Text(lyrics)
                        .font(.title3.weight(.medium))
                        .lineSpacing(10)
                        .foregroundStyle(palette.textPrimary)
                } else {
                    EmptyCollectionCard(
                        icon: "quote.bubble",
                        title: "Lyrics Unavailable",
                        subtitle: "No authorised lyrics are provided for this instrumental or preview track."
                    )
                    .padding(.top, 16)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(24)
        }
    }
}
