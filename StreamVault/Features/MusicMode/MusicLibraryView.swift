import SwiftUI

/// Music Mode Library (Audio-Only):
/// - Music History
/// - Music Playlists
/// - Active Music Queue
/// - Saved Music Collections (Albums)
/// Intentionally omits Liked Videos and Watch Later.
public struct MusicLibraryView: View {
    @Environment(\.svPalette) private var palette
    @Environment(AppEnvironment.self) private var env

    @State private var isHistoryManagerPresented: Bool = false
    @State private var isNewPlaylistPresented: Bool = false
    @State private var newPlaylistName: String = ""

    public init() {}

    public var body: some View {
        let _ = env.profileStore.dataRevision
        let profileID = env.accountManager.activeProfile.id
        let musicHistory = env.profileStore.fetchMusicHistory(for: profileID)
        let musicPlaylists = env.profileStore.fetchPlaylists(for: profileID, mode: .music)
        let audioEngine = env.playback.musicEngine

        ScrollView {
            LazyVStack(alignment: .leading, spacing: 24) {
                // Active Music Queue
                VStack(alignment: .leading, spacing: 12) {
                    SectionHeaderRow(
                        title: "Music Queue",
                        subtitle: audioEngine.queue.isEmpty ? "No tracks queued" : "\(audioEngine.queue.count) tracks queued"
                    )

                    if audioEngine.queue.isEmpty {
                        EmptyCollectionCard(
                            icon: "list.bullet.rectangle",
                            title: "Your Queue is Clear",
                            subtitle: "Play any song or album to build a gapless background listening queue.",
                            actionTitle: "Start Listening"
                        ) {
                            if let first = env.catalog.recommendedTracks.first {
                                env.playback.playMusic(track: first, inQueue: env.catalog.recommendedTracks)
                            }
                        }
                    } else {
                        ForEach(Array(audioEngine.queue.enumerated()), id: \.element.id) { index, track in
                            HStack(spacing: 10) {
                                MusicTrackRow(
                                    track: track,
                                    isCurrentTrack: index == audioEngine.currentIndex,
                                    isPlaying: audioEngine.isPlaying,
                                    onPlay: {
                                        audioEngine.jumpToQueueIndex(index)
                                    }
                                )
                                Button {
                                    audioEngine.removeFromQueue(at: IndexSet(integer: index))
                                } label: {
                                    Image(systemName: "minus.circle")
                                        .foregroundStyle(palette.textTertiary)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Remove \(track.title) from queue")
                            }
                        }
                    }
                }

                // Music History (Profile Isolated)
                VStack(alignment: .leading, spacing: 12) {
                    SectionHeaderRow(
                        title: "Music History",
                        subtitle: "\(musicHistory.count) played songs • \(env.accountManager.activeProfile.displayName)",
                        trailingLabel: "Manage",
                        trailingAction: { isHistoryManagerPresented = true }
                    )

                    if musicHistory.isEmpty {
                        Text("Songs played in Music Mode for this profile will appear here.")
                            .font(.subheadline)
                            .foregroundStyle(palette.textSecondary)
                            .padding(14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(palette.card)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    } else {
                        ForEach(musicHistory.prefix(6), id: \.compositeKey) { record in
                            HStack(spacing: 12) {
                                Button {
                                    if let streamURL = URL(string: record.audioStreamURLString),
                                       let artURL = URL(string: record.artworkURLString) {
                                        let track = MusicTrack(
                                            id: record.trackID,
                                            title: record.title,
                                            artistName: record.artistName,
                                            artistID: record.artistID,
                                            albumTitle: record.albumTitle,
                                            albumID: record.albumID,
                                            artworkURL: artURL,
                                            audioStreamURL: streamURL,
                                            durationSeconds: record.durationSeconds,
                                            genre: MusicCategory(rawValue: record.genreRawValue) ?? .trending,
                                            releaseYear: record.releaseYear,
                                            lyrics: record.lyrics
                                        )
                                        env.playback.playMusic(track: track, inQueue: [track], resumeSavedPosition: true)
                                    }
                                } label: {
                                    HStack(spacing: 12) {
                                        CachedAsyncImage(url: URL(string: record.artworkURLString)) {
                                            palette.elevatedCard
                                        }
                                        .frame(width: 48, height: 48)
                                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(record.title)
                                                .font(.subheadline.weight(.semibold))
                                                .foregroundStyle(palette.textPrimary)
                                                .lineLimit(1)
                                            Text("\(record.artistName) • \(MediaTimeFormatter.format(seconds: record.lastPositionSeconds))")
                                                .font(.caption)
                                                .foregroundStyle(palette.textSecondary)
                                                .lineLimit(1)
                                        }
                                        Spacer()
                                    }
                                }
                                .buttonStyle(.plain)

                                Button {
                                    env.profileStore.deleteMusicHistoryEntry(trackID: record.trackID, for: profileID)
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.caption)
                                        .foregroundStyle(palette.textTertiary)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(10)
                            .background(palette.card)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                    }
                }

                // Music Playlists
                VStack(alignment: .leading, spacing: 12) {
                    SectionHeaderRow(
                        title: "Music Playlists",
                        trailingLabel: "+ New Playlist",
                        trailingAction: { isNewPlaylistPresented = true }
                    )

                    ForEach(musicPlaylists, id: \.compositeKey) { pl in
                        HStack(spacing: 12) {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(palette.accentSubtle)
                                .frame(width: 52, height: 52)
                                .overlay {
                                    Image(systemName: "music.note.list")
                                        .foregroundStyle(palette.accent)
                                }
                            VStack(alignment: .leading, spacing: 2) {
                                Text(pl.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(palette.textPrimary)
                                Text("\(pl.itemIDs.count) tracks • \(pl.subtitle)")
                                    .font(.caption)
                                    .foregroundStyle(palette.textSecondary)
                            }
                            Spacer()
                            Button {
                                env.profileStore.deletePlaylist(compositeKey: pl.compositeKey)
                            } label: {
                                Image(systemName: "trash")
                                    .font(.caption)
                                    .foregroundStyle(palette.textTertiary)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(12)
                        .background(palette.card)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }

                    ForEach(env.catalog.musicPlaylists) { pl in
                        Button {
                            if let first = pl.musicTracks.first {
                                env.playback.playMusic(track: first, inQueue: pl.musicTracks)
                            }
                        } label: {
                            HStack(spacing: 12) {
                                CachedAsyncImage(url: pl.artworkURL) { palette.elevatedCard }
                                    .frame(width: 56, height: 56)
                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(pl.title)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(palette.textPrimary)
                                    Text("\(pl.itemCount) songs • \(pl.subtitle)")
                                        .font(.caption)
                                        .foregroundStyle(palette.textSecondary)
                                        .lineLimit(1)
                                }
                                Spacer()
                                Image(systemName: "play.fill")
                                    .foregroundStyle(palette.accent)
                            }
                            .padding(12)
                            .background(palette.card)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }

                // Saved Music Collections (Albums)
                VStack(alignment: .leading, spacing: 12) {
                    SectionHeaderRow(title: "Saved Collections")
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(spacing: 14) {
                            ForEach(env.catalog.musicAlbums) { album in
                                MusicAlbumCard(album: album) {
                                    if let first = album.tracks.first {
                                        env.playback.playMusic(track: first, inQueue: album.tracks)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 108)
        }
        .sheet(isPresented: $isHistoryManagerPresented) {
            HistoryManagementView(initialTab: .music)
                .environment(\.svPalette, palette)
        }
        .alert("New Music Playlist", isPresented: $isNewPlaylistPresented) {
            TextField("Playlist title", text: $newPlaylistName)
            Button("Create") {
                env.profileStore.createPlaylist(
                    title: newPlaylistName,
                    subtitle: "Custom Audio Playlist",
                    mode: .music,
                    artworkURLString: "",
                    for: profileID
                )
                newPlaylistName = ""
            }
            Button("Cancel", role: .cancel) { newPlaylistName = "" }
        }
    }
}
