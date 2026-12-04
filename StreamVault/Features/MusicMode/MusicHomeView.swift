import SwiftUI

/// Music Mode Home (Audio-Only — zero video rendering):
/// Recommended music, popular songs, recommended artists, albums, playlists, and recently played tracks.
public struct MusicHomeView: View {
    @Environment(\.svPalette) private var palette
    @Environment(AppEnvironment.self) private var env

    public init() {}

    public var body: some View {
        let _ = env.profileStore.dataRevision
        let profileID = env.accountManager.activeProfile.id
        let recentMusic = env.profileStore.fetchMusicHistory(for: profileID)
        let audioEngine = env.playback.musicEngine

        ScrollView {
            LazyVStack(alignment: .leading, spacing: 24) {
                // Audio-only search bar
                Button {
                    env.openSearch(in: .music)
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(palette.accent)
                        Text("Search songs, artists, albums & playlists…")
                            .font(.subheadline)
                            .foregroundStyle(palette.textSecondary)
                        Spacer()
                        Image(systemName: "waveform")
                            .foregroundStyle(palette.accent)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .background(palette.card)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(palette.border, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)

                // Hero Quick-Play Banner
                if let featuredAlbum = env.catalog.musicAlbums.first {
                    Button {
                        if let first = featuredAlbum.tracks.first {
                            env.playback.playMusic(track: first, inQueue: featuredAlbum.tracks)
                            audioEngine.isFullPlayerPresented = true
                        }
                    } label: {
                        HStack(spacing: 16) {
                            CachedAsyncImage(url: featuredAlbum.artworkURL) {
                                palette.elevatedCard
                            }
                            .frame(width: 88, height: 88)
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                            VStack(alignment: .leading, spacing: 5) {
                                Text("AUDIO-ONLY LISTENING")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(palette.accentSecondary)
                                Text(featuredAlbum.title)
                                    .font(.title3.weight(.bold))
                                    .foregroundStyle(palette.textPrimary)
                                Text("\(featuredAlbum.artistName) • Background & Lock-Screen Ready")
                                    .font(.caption)
                                    .foregroundStyle(palette.textSecondary)
                                    .lineLimit(2)
                            }
                            Spacer(minLength: 4)
                            Image(systemName: "play.circle.fill")
                                .font(.system(size: 38))
                                .foregroundStyle(palette.accent)
                        }
                        .padding(14)
                        .background(
                            LinearGradient(
                                colors: palette.heroGradient,
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 22, style: .continuous)
                                .stroke(palette.accent.opacity(0.35), lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }

                // Recently Played Music (profile isolated)
                if !recentMusic.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        SectionHeaderRow(
                            title: "Recently Played",
                            subtitle: "Resumes for \(env.accountManager.activeProfile.displayName)"
                        )
                        ScrollView(.horizontal, showsIndicators: false) {
                            LazyHStack(spacing: 12) {
                                ForEach(recentMusic.prefix(8), id: \.compositeKey) { record in
                                    Button {
                                        if let track = resolveTrack(from: record) {
                                            env.playback.playMusic(track: track, inQueue: env.catalog.allKnownTracks, resumeSavedPosition: true)
                                        }
                                    } label: {
                                        VStack(alignment: .leading, spacing: 6) {
                                            CachedAsyncImage(url: URL(string: record.artworkURLString)) {
                                                palette.card
                                            }
                                            .frame(width: 118, height: 118)
                                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                                            Text(record.title)
                                                .font(.caption.weight(.semibold))
                                                .foregroundStyle(palette.textPrimary)
                                                .lineLimit(1)
                                            Text(record.artistName)
                                                .font(.caption2)
                                                .foregroundStyle(palette.textSecondary)
                                                .lineLimit(1)
                                        }
                                        .frame(width: 118)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }

                // Recommended Music
                VStack(alignment: .leading, spacing: 10) {
                    SectionHeaderRow(
                        title: "Recommended Songs",
                        subtitle: "Gapless audio-only streams"
                    )
                    ForEach(env.catalog.recommendedTracks.prefix(5)) { track in
                        MusicTrackRow(
                            track: track,
                            isCurrentTrack: audioEngine.currentTrack?.id == track.id,
                            isPlaying: audioEngine.isPlaying,
                            onPlay: {
                                env.playback.playMusic(track: track, inQueue: env.catalog.recommendedTracks)
                            },
                            onAddToQueue: {
                                audioEngine.addToQueue(track)
                            }
                        )
                    }
                }

                // Albums
                VStack(alignment: .leading, spacing: 12) {
                    SectionHeaderRow(title: "Featured Albums")
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(spacing: 14) {
                            ForEach(env.catalog.musicAlbums) { album in
                                MusicAlbumCard(album: album) {
                                    if let first = album.tracks.first {
                                        env.playback.playMusic(track: first, inQueue: album.tracks)
                                        audioEngine.isFullPlayerPresented = true
                                    }
                                }
                            }
                        }
                    }
                }

                // Recommended Artists
                VStack(alignment: .leading, spacing: 12) {
                    SectionHeaderRow(title: "Recommended Artists")
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(spacing: 12) {
                            ForEach(env.catalog.musicChannels) { artist in
                                ChannelChipCard(
                                    channel: artist,
                                    isSubscribed: env.profileStore.isSubscribed(channelID: artist.id, for: profileID)
                                ) {
                                    env.openChannel(artist, in: .music)
                                }
                            }
                        }
                    }
                }

                // Curated Music Playlists
                VStack(alignment: .leading, spacing: 12) {
                    SectionHeaderRow(title: "Curated Playlists")
                    ForEach(env.catalog.musicPlaylists) { playlist in
                        Button {
                            if let first = playlist.musicTracks.first {
                                env.playback.playMusic(track: first, inQueue: playlist.musicTracks)
                            }
                        } label: {
                            HStack(spacing: 12) {
                                CachedAsyncImage(url: playlist.artworkURL) {
                                    palette.card
                                }
                                .frame(width: 62, height: 62)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

                                VStack(alignment: .leading, spacing: 3) {
                                    Text(playlist.title)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(palette.textPrimary)
                                    Text(playlist.subtitle)
                                        .font(.caption)
                                        .foregroundStyle(palette.textSecondary)
                                        .lineLimit(2)
                                }
                                Spacer()
                                Image(systemName: "play.circle.fill")
                                    .font(.title2)
                                    .foregroundStyle(palette.accent)
                            }
                            .padding(12)
                            .background(palette.card)
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }

                // Popular Songs
                VStack(alignment: .leading, spacing: 10) {
                    SectionHeaderRow(title: "Popular Now")
                    ForEach(env.catalog.popularTracks.prefix(5)) { track in
                        MusicTrackRow(
                            track: track,
                            isCurrentTrack: audioEngine.currentTrack?.id == track.id,
                            isPlaying: audioEngine.isPlaying,
                            onPlay: {
                                env.playback.playMusic(track: track, inQueue: env.catalog.popularTracks)
                            },
                            onAddToQueue: {
                                audioEngine.addToQueue(track)
                            }
                        )
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 108)
        }
        .refreshable {
            let token = await env.accountManager.validAccessToken(for: env.accountManager.activeProfile)
            await env.catalog.loadMusicHomeIfNeeded(accessToken: token, force: true)
        }
    }

    private func resolveTrack(from record: MusicHistoryRecord) -> MusicTrack? {
        if let existing = env.catalog.track(byID: record.trackID) {
            return existing
        }
        guard let art = URL(string: record.artworkURLString),
              let stream = URL(string: record.audioStreamURLString) else { return nil }
        return MusicTrack(
            id: record.trackID,
            title: record.title,
            artistName: record.artistName,
            artistID: record.artistID,
            albumTitle: record.albumTitle,
            albumID: record.albumID,
            artworkURL: art,
            audioStreamURL: stream,
            durationSeconds: record.durationSeconds,
            genre: MusicCategory(rawValue: record.genreRawValue) ?? .trending,
            releaseYear: record.releaseYear,
            lyrics: record.lyrics
        )
    }
}
