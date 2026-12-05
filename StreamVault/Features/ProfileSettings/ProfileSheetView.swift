import SwiftUI

/// Profile & Instant Account Switcher opened from the top-right Profile icon in both Video & Music modes.
/// Intentionally omits conventional Sign-In / Sign-Out buttons; instead offers immediate switching across:
/// - Account 1 (Default): deeptrax50213@gmail.com
/// - Account 2 (Secondary): deeptrax7@gmail.com
/// - Account 3 (Guest): local-only
public struct ProfileSheetView: View {
    @Environment(\.svPalette) private var palette
    @Environment(\.dismiss) private var dismiss
    @Environment(AppEnvironment.self) private var env

    @State private var showHistoryManager: Bool = false

    public init() {}

    public var body: some View {
        let active = env.accountManager.activeProfile
        let authState = env.accountManager.authState(for: active)

        NavigationStack {
            List {
                // Active Profile Card
                Section {
                    HStack(spacing: 14) {
                        ZStack {
                            Circle()
                                .fill(
                                    LinearGradient(
                                        colors: [palette.accent, palette.accentSecondary],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                                .frame(width: 56, height: 56)
                            Text(active.initials)
                                .font(.title3.weight(.bold))
                                .foregroundStyle(.white)
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            Text(active.displayName)
                                .font(.headline)
                                .foregroundStyle(palette.textPrimary)
                            Text(active.email ?? "Local Guest Profile (No Google Account)")
                                .font(.caption)
                                .foregroundStyle(palette.textSecondary)
                            Text(authState.badgeText)
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(palette.accentSubtle)
                                .foregroundStyle(palette.accent)
                                .clipShape(Capsule())
                        }
                    }
                    .padding(.vertical, 4)
                    .listRowBackground(palette.card)

                    if !active.isGuest && !authState.isAuthorized {
                        Button {
                            Task {
                                await env.accountManager.authorizeProfile(active)
                                if let token = await env.accountManager.validAccessToken(for: active) {
                                    await env.catalog.loadVideoHomeIfNeeded(
                                        accessToken: token,
                                        profileID: active.id,
                                        profileStore: env.profileStore,
                                        force: true
                                    )
                                }
                            }
                        } label: {
                            HStack {
                                Image(systemName: "key.fill")
                                    .foregroundStyle(palette.accent)
                                Text("Authorize Google OAuth for \(active.email ?? active.displayName)")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(palette.accent)
                            }
                        }
                        .listRowBackground(palette.card)
                    }
                } header: {
                    Text("Active Profile")
                }

                // Instant 3-Profile Switcher
                Section {
                    ForEach(env.accountManager.profiles) { profile in
                        let isSelected = profile.id == active.id
                        let state = env.accountManager.authState(for: profile)

                        Button {
                            env.switchProfile(to: profile)
                        } label: {
                            HStack(spacing: 12) {
                                Circle()
                                    .fill(isSelected ? palette.accent : palette.elevatedCard)
                                    .frame(width: 38, height: 38)
                                    .overlay {
                                        Text(profile.initials)
                                            .font(.caption.weight(.bold))
                                            .foregroundStyle(isSelected ? .white : palette.textPrimary)
                                    }

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(profile.displayName)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(palette.textPrimary)
                                    Text(profile.email ?? "Guest • Local history & preferences")
                                        .font(.caption)
                                        .foregroundStyle(palette.textSecondary)
                                }

                                Spacer()

                                if isSelected {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(palette.accent)
                                } else {
                                    Text(state.isAuthorized ? "Ready" : (profile.isGuest ? "Guest" : "Switch"))
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(palette.textSecondary)
                                }
                            }
                        }
                        .listRowBackground(palette.card)
                    }
                } header: {
                    Text("Switch Profile (Isolated Histories & Subscriptions)")
                } footer: {
                    Text("Each profile keeps independent watch history, music history, search history, subscriptions, and playlists. Video quality preference is shared across all three profiles.")
                }

                // Quick Navigation to Settings & History
                Section("Controls & Settings") {
                    NavigationLink {
                        SettingsView()
                            .environment(\.svPalette, palette)
                    } label: {
                        Label("Application Settings", systemImage: "gearshape.fill")
                            .foregroundStyle(palette.textPrimary)
                    }
                    .listRowBackground(palette.card)

                    NavigationLink {
                        ThemeSettingsDetailView()
                            .environment(\.svPalette, palette)
                    } label: {
                        HStack {
                            Label("Appearance Theme", systemImage: "paintbrush.fill")
                                .foregroundStyle(palette.textPrimary)
                            Spacer()
                            Text(env.themeManager.preference.title)
                                .font(.caption)
                                .foregroundStyle(palette.textSecondary)
                                .lineLimit(1)
                        }
                    }
                    .listRowBackground(palette.card)

                    NavigationLink {
                        VideoQualitySettingsView()
                            .environment(\.svPalette, palette)
                    } label: {
                        HStack {
                            Label("Video Quality (Shared)", systemImage: "sparkles.tv.fill")
                                .foregroundStyle(palette.textPrimary)
                            Spacer()
                            Text(env.settings.sharedVideoQuality.shortLabel)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(palette.accent)
                        }
                    }
                    .listRowBackground(palette.card)

                    Button {
                        showHistoryManager = true
                    } label: {
                        Label("History Management", systemImage: "clock.arrow.circlepath")
                            .foregroundStyle(palette.textPrimary)
                    }
                    .listRowBackground(palette.card)
                }
            }
            .scrollContentBackground(.hidden)
            .background(palette.canvas.ignoresSafeArea())
            .navigationTitle("Profile")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .foregroundStyle(palette.accent)
                }
            }
            .sheet(isPresented: $showHistoryManager) {
                HistoryManagementView(initialTab: env.playback.currentMode == .video ? .video : .music)
                    .environment(\.svPalette, palette)
            }
        }
    }
}
