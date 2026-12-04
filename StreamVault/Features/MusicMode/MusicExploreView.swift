import SwiftUI

/// Music Mode Explore (Audio-Only):
/// Song/Artist/Album search, music discovery, trending music, and genres/categories.
public struct MusicExploreView: View {
    @Environment(\.svPalette) private var palette
    @Environment(AppEnvironment.self) private var env

    @State private var selectedCategory: MusicCategory = .trending
    @State private var categoryTracks: [MusicTrack] = []
    @State private var isLoadingCategory: Bool = false

    public init() {}

    public var body: some View {
        let audioEngine = env.playback.musicEngine
        let filteredTracks = categoryTracks.isEmpty ? tracksForSelectedCategory() : categoryTracks

        ScrollView {
            LazyVStack(alignment: .leading, spacing: 22) {
                Button {
                    env.isSearchPresented = true
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(palette.accent)
                        Text("Search songs, artists & albums…")
                            .font(.subheadline)
                            .foregroundStyle(palette.textSecondary)
                        Spacer()
                        Image(systemName: "music.note.list")
                            .foregroundStyle(palette.textTertiary)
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

                // Music Categories Grid
                VStack(alignment: .leading, spacing: 12) {
                    SectionHeaderRow(title: "Music Categories")
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                        ForEach(MusicCategory.allCases) { category in
                            let selected = selectedCategory == category
                            Button {
                                withAnimation(.snappy(duration: 0.2)) {
                                    selectedCategory = category
                                }
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: category.systemImage)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(selected ? .white : palette.accent)
                                        .frame(width: 30, height: 30)
                                        .background(selected ? .white.opacity(0.2) : palette.accentSubtle)
                                        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                                    Text(category.rawValue)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(selected ? .white : palette.textPrimary)
                                        .lineLimit(1)
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 10)
                                .background(selected ? palette.accent : palette.card)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .stroke(selected ? palette.accent : palette.border, lineWidth: 1)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                // Trending Albums
                VStack(alignment: .leading, spacing: 12) {
                    SectionHeaderRow(title: "Discover Albums")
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

                // Category Tracks
                VStack(alignment: .leading, spacing: 10) {
                    SectionHeaderRow(
                        title: "\(selectedCategory.rawValue) Tracks",
                        subtitle: "\(filteredTracks.count) full-length Audius tracks"
                    )
                    if isLoadingCategory {
                        HStack(spacing: 10) {
                            ProgressView().tint(palette.accent)
                            Text("Loading full-length tracks…")
                                .font(.caption)
                                .foregroundStyle(palette.textSecondary)
                        }
                        .padding(.vertical, 16)
                    } else {
                        ForEach(filteredTracks) { track in
                            MusicTrackRow(
                                track: track,
                                isCurrentTrack: audioEngine.currentTrack?.id == track.id,
                                isPlaying: audioEngine.isPlaying,
                                onPlay: {
                                    env.playback.playMusic(track: track, inQueue: filteredTracks)
                                },
                                onAddToQueue: {
                                    audioEngine.addToQueue(track)
                                }
                            )
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 108)
        }
        .task(id: selectedCategory) {
            isLoadingCategory = true
            categoryTracks = await env.catalog.loadMusicTracks(for: selectedCategory)
            isLoadingCategory = false
        }
    }

    private func tracksForSelectedCategory() -> [MusicTrack] {
        if selectedCategory == .trending {
            return env.catalog.allKnownTracks
        }
        let filtered = env.catalog.allKnownTracks.filter { $0.genre == selectedCategory }
        return filtered.isEmpty ? env.catalog.allKnownTracks : filtered
    }
}
