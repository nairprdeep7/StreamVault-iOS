import SwiftUI

/// साVAN Mode Explore: Regional & international language exploration + live API song/album/playlist browse.
public struct SaavanExploreView: View {
    @Environment(\.svPalette) private var palette
    @Environment(AppEnvironment.self) private var env

    @State private var selectedLanguage: SaavanLanguage = .hindi
    @State private var songs: [MusicTrack] = []
    @State private var isLoading: Bool = false
    @State private var errorMessage: String?

    public init() {}

    public var body: some View {
        let audioEngine = env.playback.saavanEngine

        ScrollView {
            LazyVStack(alignment: .leading, spacing: 20) {
                Button {
                    env.openSearch(in: .saavan)
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(palette.accent)
                        Text("Search songs, artists, albums & playlists on साVAN…")
                            .font(.subheadline)
                            .foregroundStyle(palette.textSecondary)
                            .lineLimit(1)
                        Spacer()
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .background(palette.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(palette.border, lineWidth: 1))
                }
                .buttonStyle(.plain)

                // Language Grid
                VStack(alignment: .leading, spacing: 10) {
                    SectionHeaderRow(title: "Explore by Language", subtitle: "Indian, Asian & international catalogues")
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                        ForEach(SaavanLanguage.allCases.filter { $0 != .all }) { lang in
                            let selected = selectedLanguage == lang
                            Button {
                                withAnimation(.snappy(duration: 0.2)) {
                                    selectedLanguage = lang
                                }
                            } label: {
                                HStack {
                                    Text(lang.rawValue)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(selected ? .white : palette.textPrimary)
                                        .lineLimit(1)
                                    Spacer()
                                    Image(systemName: selected ? "checkmark.circle.fill" : "globe")
                                        .font(.caption)
                                        .foregroundStyle(selected ? .white : palette.accent)
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 11)
                                .background(selected ? palette.accent : palette.surface)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(selected ? palette.accent : palette.border, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                // Live Results for Selected Language
                VStack(alignment: .leading, spacing: 10) {
                    SectionHeaderRow(title: "\(selectedLanguage.rawValue) Tracks")
                    if isLoading {
                        HStack(spacing: 10) {
                            ProgressView().tint(palette.accent)
                            Text("Fetching live \(selectedLanguage.rawValue) catalog…")
                                .font(.caption)
                                .foregroundStyle(palette.textSecondary)
                        }
                        .padding(.vertical, 20)
                    } else if let errorMessage {
                        ErrorRetryBanner(title: "साVAN API Unavailable", message: errorMessage) {
                            Task { await loadLanguageTracks() }
                        }
                    } else if songs.isEmpty {
                        EmptyCollectionCard(
                            icon: "magnifyingglass",
                            title: "No \(selectedLanguage.rawValue) Songs Returned",
                            subtitle: "Try searching directly or verify your साVAN API endpoint in Settings.",
                            actionTitle: "Search साVAN"
                        ) {
                            env.openSearch(in: .saavan)
                        }
                    } else {
                        ForEach(songs) { track in
                            MusicTrackRow(
                                track: track,
                                isCurrentTrack: audioEngine.currentTrack?.id == track.id,
                                isPlaying: audioEngine.isPlaying,
                                onPlay: {
                                    env.playback.playSaavan(track: track, inQueue: songs)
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
        .task(id: selectedLanguage) {
            await loadLanguageTracks()
        }
    }

    private func loadLanguageTracks() async {
        isLoading = true
        errorMessage = nil
        do {
            songs = try await env.catalog.saavanClient.searchSongs(
                query: selectedLanguage.discoveryQuery,
                limit: 20,
                quality: env.settings.audioQualityPreference,
                baseURL: env.settings.saavanAPIBaseURL
            )
        } catch {
            songs = []
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}
