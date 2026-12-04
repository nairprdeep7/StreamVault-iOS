import SwiftUI

/// साVAN Mode Library: Independent साVAN Queue, Listening History, and Playlists (profile-isolated).
public struct SaavanLibraryView: View {
    @Environment(\.svPalette) private var palette
    @Environment(AppEnvironment.self) private var env

    @State private var isHistoryPresented: Bool = false
    @State private var isNewPlaylistPresented: Bool = false
    @State private var newPlaylistName: String = ""

    public init() {}

    public var body: some View {
        let _ = env.profileStore.dataRevision
        let profileID = env.accountManager.activeProfile.id
        let saavanHistory = env.profileStore.fetchMusicHistory(for: profileID)
            .filter { $0.trackID.hasPrefix("saavan_") }
        let playlists = env.profileStore.fetchPlaylists(for: profileID, mode: .saavan)
        let audioEngine = env.playback.saavanEngine

        ScrollView {
            LazyVStack(alignment: .leading, spacing: 24) {
                // Active साVAN Queue
                VStack(alignment: .leading, spacing: 12) {
                    SectionHeaderRow(
                        title: "साVAN Queue",
                        subtitle: audioEngine.queue.isEmpty ? "Queue empty" : "\(audioEngine.queue.count) tracks queued"
                    )
                    if audioEngine.queue.isEmpty {
                        EmptyCollectionCard(
                            icon: "list.bullet.rectangle",
                            title: "Your साVAN Queue is Empty",
                            subtitle: "Play any song from Home, Explore, or Search to build an uninterrupted audio queue.",
                            actionTitle: "Search Songs"
                        ) {
                            env.openSearch(in: .saavan)
                        }
                    } else {
                        ForEach(Array(audioEngine.queue.enumerated()), id: \.element.id) { idx, track in
                            HStack(spacing: 10) {
                                MusicTrackRow(
                                    track: track,
                                    isCurrentTrack: idx == audioEngine.currentIndex,
                                    isPlaying: audioEngine.isPlaying,
                                    onPlay: { audioEngine.jumpToQueueIndex(idx) }
                                )
                                Button {
                                    audioEngine.removeFromQueue(at: IndexSet(integer: idx))
                                } label: {
                                    Image(systemName: "minus.circle")
                                        .foregroundStyle(palette.textTertiary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                // साVAN Listening History
                VStack(alignment: .leading, spacing: 12) {
                    SectionHeaderRow(
                        title: "साVAN Listening History",
                        subtitle: "\(saavanHistory.count) played tracks",
                        trailingLabel: "Manage",
                        trailingAction: { isHistoryPresented = true }
                    )
                    if saavanHistory.isEmpty {
                        Text("Songs played in साVAN Mode for \(env.accountManager.activeProfile.displayName) appear here.")
                            .font(.subheadline)
                            .foregroundStyle(palette.textSecondary)
                            .padding(14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(palette.surface)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    } else {
                        ForEach(saavanHistory.prefix(8), id: \.compositeKey) { rec in
                            HStack(spacing: 12) {
                                Button {
                                    if let streamURL = URL(string: rec.audioStreamURLString),
                                       let artURL = URL(string: rec.artworkURLString) {
                                        let track = MusicTrack(
                                            id: rec.trackID,
                                            title: rec.title,
                                            artistName: rec.artistName,
                                            artistID: rec.artistID,
                                            albumTitle: rec.albumTitle,
                                            albumID: rec.albumID,
                                            artworkURL: artURL,
                                            audioStreamURL: streamURL,
                                            durationSeconds: rec.durationSeconds,
                                            genre: .trending,
                                            releaseYear: rec.releaseYear,
                                            lyrics: rec.lyrics,
                                            sourceAttribution: "साVAN"
                                        )
                                        env.playback.playSaavan(track: track, inQueue: [track], resumeSavedPosition: true)
                                    }
                                } label: {
                                    HStack(spacing: 12) {
                                        CachedAsyncImage(url: URL(string: rec.artworkURLString)) { palette.card }
                                            .frame(width: 48, height: 48)
                                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(rec.title)
                                                .font(.subheadline.weight(.semibold))
                                                .foregroundStyle(palette.textPrimary)
                                                .lineLimit(1)
                                            Text("\(rec.artistName) • \(MediaTimeFormatter.format(seconds: rec.lastPositionSeconds))")
                                                .font(.caption)
                                                .foregroundStyle(palette.textSecondary)
                                                .lineLimit(1)
                                        }
                                        Spacer()
                                    }
                                }
                                .buttonStyle(.plain)

                                Button {
                                    env.profileStore.deleteMusicHistoryEntry(trackID: rec.trackID, for: profileID)
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.caption)
                                        .foregroundStyle(palette.textTertiary)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(10)
                            .background(palette.surface)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                    }
                }

                // साVAN Playlists
                VStack(alignment: .leading, spacing: 12) {
                    SectionHeaderRow(
                        title: "साVAN Playlists",
                        trailingLabel: "+ New Playlist",
                        trailingAction: { isNewPlaylistPresented = true }
                    )
                    if playlists.isEmpty {
                        Text("Create custom playlists for your favourite Hindi, Punjabi, English, or Asian tracks.")
                            .font(.subheadline)
                            .foregroundStyle(palette.textSecondary)
                            .padding(14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(palette.surface)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    } else {
                        ForEach(playlists, id: \.compositeKey) { pl in
                            HStack(spacing: 12) {
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(palette.accentSubtle)
                                    .frame(width: 50, height: 50)
                                    .overlay {
                                        Text("सा")
                                            .font(.headline.weight(.black))
                                            .foregroundStyle(palette.accent)
                                    }
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(pl.title)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(palette.textPrimary)
                                    Text("\(pl.itemIDs.count) tracks")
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
                            .background(palette.surface)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 108)
        }
        .sheet(isPresented: $isHistoryPresented) {
            HistoryManagementView(initialTab: .music)
                .environment(\.svPalette, palette)
        }
        .alert("New साVAN Playlist", isPresented: $isNewPlaylistPresented) {
            TextField("Playlist title", text: $newPlaylistName)
            Button("Create") {
                env.profileStore.createPlaylist(
                    title: newPlaylistName,
                    subtitle: "साVAN Playlist",
                    mode: .saavan,
                    artworkURLString: "",
                    for: profileID
                )
                newPlaylistName = ""
            }
            Button("Cancel", role: .cancel) { newPlaylistName = "" }
        }
    }
}
