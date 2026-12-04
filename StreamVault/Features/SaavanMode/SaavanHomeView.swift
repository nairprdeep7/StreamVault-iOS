import SwiftUI

/// साVAN Mode Home (Audio-Only, very-light glowing mint-green theme):
/// Multi-language discovery (Hindi, Punjabi, Haryanavi, Bhojpuri, English, Russian, Korean,
/// Japanese, Chinese, regional & international), Trending songs/albums/artists/playlists,
/// Recommendations, and honest API availability handling with zero fabricated demo tracks.
public struct SaavanHomeView: View {
    @Environment(\.svPalette) private var palette
    @Environment(AppEnvironment.self) private var env

    public init() {}

    public var body: some View {
        let audioEngine = env.playback.saavanEngine

        ScrollView {
            LazyVStack(alignment: .leading, spacing: 22) {
                // Direct Search Bar (pushes onto साVAN NavigationStack — preserves state on back swipe!)
                Button {
                    env.openSearch(in: .saavan)
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(palette.accent)
                        Text("Search Hindi, Punjabi, English, K-Pop, J-Pop & more…")
                            .font(.subheadline)
                            .foregroundStyle(palette.textSecondary)
                            .lineLimit(1)
                        Spacer()
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .background(palette.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(palette.border, lineWidth: 1)
                    )
                    .shadow(color: palette.accentSecondary.opacity(0.08), radius: 8, y: 3)
                }
                .buttonStyle(.plain)

                // Subtle Glowing Mint Hero Brand Card
                HStack(spacing: 14) {
                    Image("SaavanLogo")
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 64, height: 64)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .shadow(color: palette.accentSecondary.opacity(0.22), radius: 10, y: 4)

                    VStack(alignment: .leading, spacing: 4) {
                        Text("साVAN")
                            .font(.title2.weight(.black))
                            .foregroundStyle(palette.textPrimary)
                        Text("Regional & Global Audio • Background & Lock-Screen Ready")
                            .font(.caption)
                            .foregroundStyle(palette.textSecondary)
                            .lineLimit(2)
                    }
                    Spacer()
                }
                .padding(14)
                .background(
                    LinearGradient(
                        colors: palette.heroGradient,
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .stroke(palette.accentSecondary.opacity(0.32), lineWidth: 1)
                )

                // Multi-Language Filter Chips
                VStack(alignment: .leading, spacing: 10) {
                    SectionHeaderRow(title: "Languages", subtitle: "Regional & international discovery")
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(SaavanLanguage.allCases) { lang in
                                let selected = env.settings.saavanLanguage == lang
                                Button {
                                    env.settings.saavanLanguage = lang
                                    Task { await env.catalog.loadSaavanHomeIfNeeded(language: lang, force: true) }
                                } label: {
                                    Text(lang.rawValue)
                                        .font(.caption.weight(.semibold))
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 8)
                                        .background(selected ? palette.accent : palette.surface)
                                        .foregroundStyle(selected ? .white : palette.textPrimary)
                                        .clipShape(Capsule())
                                        .overlay(
                                            Capsule().stroke(selected ? palette.accent : palette.border, lineWidth: 1)
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                // Live API Status / Error Handling (Never Fabricates Fake Catalog Results)
                if env.catalog.isLoadingSaavanFeed {
                    HStack(spacing: 12) {
                        ProgressView().tint(palette.accent)
                        Text("Loading live साVAN catalog (\(env.settings.saavanLanguage.rawValue))…")
                            .font(.subheadline)
                            .foregroundStyle(palette.textSecondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 32)
                } else if let err = env.catalog.saavanFeedError {
                    VStack(alignment: .leading, spacing: 12) {
                        ErrorRetryBanner(title: "साVAN API Unavailable", message: err) {
                            Task { await env.catalog.loadSaavanHomeIfNeeded(force: true) }
                        }
                        Button {
                            env.isProfilePresented = true
                        } label: {
                            Label("Configure Custom साVAN API Endpoint in Settings", systemImage: "server.rack")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(palette.accent)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 10)
                                .frame(maxWidth: .infinity)
                                .background(palette.surface)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(palette.border, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                } else if env.catalog.saavanTrendingSongs.isEmpty {
                    EmptyCollectionCard(
                        icon: "waveform",
                        title: "No Live Tracks Loaded Yet",
                        subtitle: "Pull to refresh or search directly using the live साVAN API endpoint.",
                        actionTitle: "Reload Catalog"
                    ) {
                        Task { await env.catalog.loadSaavanHomeIfNeeded(force: true) }
                    }
                } else {
                    // Trending Songs
                    VStack(alignment: .leading, spacing: 10) {
                        SectionHeaderRow(
                            title: env.settings.saavanLanguage == .all ? "Trending on साVAN" : "\(env.settings.saavanLanguage.rawValue) Highlights",
                            subtitle: "\(env.catalog.saavanTrendingSongs.count) live tracks"
                        )
                        ForEach(env.catalog.saavanTrendingSongs.prefix(8)) { track in
                            MusicTrackRow(
                                track: track,
                                isCurrentTrack: audioEngine.currentTrack?.id == track.id,
                                isPlaying: audioEngine.isPlaying,
                                onPlay: {
                                    env.playback.playSaavan(track: track, inQueue: env.catalog.saavanTrendingSongs)
                                },
                                onAddToQueue: {
                                    audioEngine.addToQueue(track)
                                }
                            )
                        }
                    }

                    // Trending Albums
                    if !env.catalog.saavanTrendingAlbums.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            SectionHeaderRow(title: "Albums")
                            ScrollView(.horizontal, showsIndicators: false) {
                                LazyHStack(spacing: 14) {
                                    ForEach(env.catalog.saavanTrendingAlbums) { album in
                                        MusicAlbumCard(album: album) {
                                            env.openAlbum(album, in: .saavan)
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Trending Artists
                    if !env.catalog.saavanTrendingArtists.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            SectionHeaderRow(title: "Artists")
                            ScrollView(.horizontal, showsIndicators: false) {
                                LazyHStack(spacing: 12) {
                                    ForEach(env.catalog.saavanTrendingArtists) { artist in
                                        ChannelChipCard(
                                            channel: artist,
                                            isSubscribed: env.profileStore.isSubscribed(
                                                channelID: artist.id,
                                                for: env.accountManager.activeProfile.id
                                            )
                                        ) {
                                            env.openChannel(artist, in: .saavan)
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Trending Playlists
                    if !env.catalog.saavanTrendingPlaylists.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            SectionHeaderRow(title: "Curated Playlists")
                            ForEach(env.catalog.saavanTrendingPlaylists.prefix(5)) { playlist in
                                Button {
                                    env.openPlaylist(playlist, in: .saavan)
                                } label: {
                                    HStack(spacing: 12) {
                                        CachedAsyncImage(url: playlist.artworkURL) { palette.card }
                                            .frame(width: 58, height: 58)
                                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(playlist.title)
                                                .font(.subheadline.weight(.semibold))
                                                .foregroundStyle(palette.textPrimary)
                                                .lineLimit(1)
                                            Text(playlist.subtitle)
                                                .font(.caption)
                                                .foregroundStyle(palette.textSecondary)
                                        }
                                        Spacer()
                                        Image(systemName: "chevron.right")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(palette.textTertiary)
                                    }
                                    .padding(10)
                                    .background(palette.surface)
                                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(palette.border, lineWidth: 1))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    // Recommendations
                    if !env.catalog.saavanRecommendedSongs.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            SectionHeaderRow(title: "Recommended For You")
                            ForEach(env.catalog.saavanRecommendedSongs.prefix(6)) { track in
                                MusicTrackRow(
                                    track: track,
                                    isCurrentTrack: audioEngine.currentTrack?.id == track.id,
                                    isPlaying: audioEngine.isPlaying,
                                    onPlay: {
                                        env.playback.playSaavan(track: track, inQueue: env.catalog.saavanRecommendedSongs)
                                    },
                                    onAddToQueue: {
                                        audioEngine.addToQueue(track)
                                    }
                                )
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 108)
        }
        .refreshable {
            await env.catalog.loadSaavanHomeIfNeeded(force: true)
        }
    }
}
