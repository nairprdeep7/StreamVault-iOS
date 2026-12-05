import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Comprehensive Settings interface organized into:
/// Appearance, Playback, Video Quality, History, Privacy, and Accounts & API.
/// Intentionally contains ZERO Notification settings.
public struct SettingsView: View {
    @Environment(\.svPalette) private var palette
    @Environment(AppEnvironment.self) private var env

    @State private var showHistorySheet: Bool = false
    @State private var confirmClearProfileData: Bool = false
    @State private var confirmClearGuestData: Bool = false
    @State private var cacheClearedNotice: Bool = false
    @State private var cacheSizeText: String = "Calculating…"
    @State private var saavanStatusText: String?
    @State private var isTestingSaavan: Bool = false
    @State private var appIconNotice: String?
    @State private var showTakeoutImporter: Bool = false
    @State private var takeoutStatusText: String?

    public init() {}

    public var body: some View {
        @Bindable var settings = env.settings
        let profile = env.accountManager.activeProfile
        let _ = env.profileStore.dataRevision
        let privacy = env.profileStore.privacyState(for: profile.id)

        List {
            // 1. Mode Visibility (Independent ON/OFF switches for Video, Music, साVAN)
            Section {
                Toggle("Video Mode", isOn: Binding(
                    get: { settings.isVideoModeEnabled },
                    set: { enabled in
                        if settings.setModeEnabled(.video, enabled: enabled) {
                            env.playback.enforceEnabledModeAfterVisibilityChange()
                        }
                    }
                ))
                .tint(palette.accent)
                .listRowBackground(palette.card)

                Toggle("Music Mode (Audius)", isOn: Binding(
                    get: { settings.isMusicModeEnabled },
                    set: { enabled in
                        if settings.setModeEnabled(.music, enabled: enabled) {
                            env.playback.enforceEnabledModeAfterVisibilityChange()
                        }
                    }
                ))
                .tint(palette.accent)
                .listRowBackground(palette.card)

                Toggle("साVAN Mode (Audio-Only)", isOn: Binding(
                    get: { settings.isSaavanModeEnabled },
                    set: { enabled in
                        if settings.setModeEnabled(.saavan, enabled: enabled) {
                            env.playback.enforceEnabledModeAfterVisibilityChange()
                        }
                    }
                ))
                .tint(palette.accent)
                .listRowBackground(palette.card)
            } header: {
                Text("Mode Visibility")
            } footer: {
                Text("Enable any combination of Video, Music, and साVAN modes simultaneously. Enabled modes appear in the Home mode switcher; disabled modes are hidden. At least one mode stays active.")
            }

            // 2. Appearance & App Icon
            Section("Appearance") {
                NavigationLink {
                    ThemeSettingsDetailView()
                        .environment(\.svPalette, palette)
                } label: {
                    HStack {
                        Label("Color Theme", systemImage: "paintpalette.fill")
                        Spacer()
                        Text(env.themeManager.preference.title)
                            .font(.caption)
                            .foregroundStyle(palette.textSecondary)
                    }
                }
                .listRowBackground(palette.card)

                if UIApplication.shared.supportsAlternateIcons {
                    HStack {
                        Label("Home Screen Icon", systemImage: "app.badge")
                        Spacer()
                        Menu(UIApplication.shared.alternateIconName == "SaavanAppIcon" ? "साVAN" : "REy.") {
                            Button("REy. (Deep Purple Glitch)") {
                                UIApplication.shared.setAlternateIconName(nil) { err in
                                    Task { @MainActor in appIconNotice = err == nil ? "Switched to REy." : err?.localizedDescription }
                                }
                            }
                            Button("साVAN (Mint Green Glitch)") {
                                UIApplication.shared.setAlternateIconName("SaavanAppIcon") { err in
                                    Task { @MainActor in appIconNotice = err == nil ? "Switched to साVAN" : err?.localizedDescription }
                                }
                            }
                        }
                        .foregroundStyle(palette.accent)
                    }
                    .listRowBackground(palette.card)
                }

                if let appIconNotice {
                    Text(appIconNotice)
                        .font(.caption)
                        .foregroundStyle(palette.textSecondary)
                        .listRowBackground(palette.card)
                }
            }

            // 3. Playback
            Section("Playback") {
                Toggle("Video Picture-in-Picture (PiP)", isOn: Binding(
                    get: { settings.videoPiPEnabled },
                    set: { env.playback.videoEngine.setPiPEnabled($0) }
                ))
                .tint(palette.accent)
                .listRowBackground(palette.card)

                Toggle("Video Background Audio Playback", isOn: Binding(
                    get: { settings.videoBackgroundAudioEnabled },
                    set: { env.playback.videoEngine.setBackgroundAudioEnabled($0) }
                ))
                .tint(palette.accent)
                .listRowBackground(palette.card)

                Toggle("Video Auto Play Next", isOn: $settings.videoAutoPlayNext)
                    .tint(palette.accent)
                    .listRowBackground(palette.card)

                Picker("Default Video Speed", selection: $settings.defaultPlaybackSpeed) {
                    ForEach(GlobalSettingsStore.supportedPlaybackSpeeds, id: \.self) { rate in
                        Text(rate == 1.0 ? "1x (Normal)" : String(format: "%.2gx", rate)).tag(rate)
                    }
                }
                .listRowBackground(palette.card)

                Toggle("Enable Captions by Default", isOn: $settings.captionsEnabledByDefault)
                    .tint(palette.accent)
                    .listRowBackground(palette.card)

                Picker("Preferred Subtitle Language", selection: $settings.preferredCaptionLanguage) {
                    Text("English").tag("en")
                    Text("Spanish").tag("es")
                    Text("French").tag("fr")
                    Text("German").tag("de")
                    Text("Japanese").tag("ja")
                }
                .listRowBackground(palette.card)

                Toggle("Music Background & Lock-Screen Audio", isOn: $settings.musicBackgroundAudioEnabled)
                    .tint(palette.accent)
                    .listRowBackground(palette.card)

                Toggle("Auto-Play Next Song in Music Queue", isOn: $settings.autoPlayNextInMusic)
                    .tint(palette.accent)
                    .listRowBackground(palette.card)

                Picker("Music & साVAN Audio Quality", selection: Binding(
                    get: { settings.audioQualityPreference },
                    set: {
                        env.playback.musicEngine.setAudioQuality($0)
                        env.playback.saavanEngine.setAudioQuality($0)
                    }
                )) {
                    ForEach(AudioQualityPreference.allCases) { option in
                        Text(option.title).tag(option)
                    }
                }
                .listRowBackground(palette.card)
            }

            // 3. Video Quality (Shared across all 3 profiles)
            Section {
                NavigationLink {
                    VideoQualitySettingsView()
                        .environment(\.svPalette, palette)
                } label: {
                    HStack {
                        Label("Preferred Video Quality", systemImage: "4k.tv.fill")
                        Spacer()
                        Text(settings.sharedVideoQuality.shortLabel)
                            .font(.caption.weight(.bold))
                            .foregroundStyle(palette.accent)
                    }
                }
                .listRowBackground(palette.card)

                Toggle("Allow High Resolution on Cellular", isOn: $settings.allowCellularHighQuality)
                    .tint(palette.accent)
                    .listRowBackground(palette.card)
            } header: {
                Text("Video Quality (Shared Across All Profiles)")
            }

            // 4. History
            Section("History — \(profile.displayName)") {
                Button {
                    showHistorySheet = true
                } label: {
                    Label("Manage Watch, Music & Search History", systemImage: "clock.arrow.circlepath")
                        .foregroundStyle(palette.textPrimary)
                }
                .listRowBackground(palette.card)

                Toggle("Pause Video Watch History", isOn: Binding(
                    get: { privacy.pauseWatchHistory },
                    set: { env.profileStore.setPauseWatchHistory($0, for: profile.id) }
                ))
                .tint(palette.accent)
                .listRowBackground(palette.card)

                Toggle("Pause Music History", isOn: Binding(
                    get: { privacy.pauseMusicHistory },
                    set: { env.profileStore.setPauseMusicHistory($0, for: profile.id) }
                ))
                .tint(palette.accent)
                .listRowBackground(palette.card)

                Toggle("Pause Search History", isOn: Binding(
                    get: { privacy.pauseSearchHistory },
                    set: { env.profileStore.setPauseSearchHistory($0, for: profile.id) }
                ))
                .tint(palette.accent)
                .listRowBackground(palette.card)
            }

            // 5. Privacy & Local Storage
            Section {
                Button(role: .destructive) {
                    confirmClearProfileData = true
                } label: {
                    Label("Clear All Data for \(profile.displayName)", systemImage: "trash")
                }
                .listRowBackground(palette.card)

                Button(role: .destructive) {
                    confirmClearGuestData = true
                } label: {
                    Label("Reset Guest Profile Data", systemImage: "person.crop.circle.badge.xmark")
                }
                .listRowBackground(palette.card)

                Button {
                    Task {
                        await ImageCacheManager.shared.clearCache()
                        cacheSizeText = "0 KB"
                        cacheClearedNotice = true
                    }
                } label: {
                    HStack {
                        Label("Clear Image Cache", systemImage: "photo.stack")
                            .foregroundStyle(palette.textPrimary)
                        Spacer()
                        Text(cacheClearedNotice ? "Cleared" : cacheSizeText)
                            .font(.caption)
                            .foregroundStyle(cacheClearedNotice ? palette.success : palette.textSecondary)
                    }
                }
                .listRowBackground(palette.card)
            } header: {
                Text("Privacy, Storage & Cache")
            } footer: {
                Text("OAuth credentials are stored strictly in Apple's iOS Keychain per profile. No advertising SDKs or tracking analytics are embedded.")
            }

            // 6. Accounts & Official API Setup
            Section {
                ForEach(env.accountManager.profiles) { account in
                    let state = env.accountManager.authState(for: account)
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(account.displayName)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(palette.textPrimary)
                            Spacer()
                            Text(state.badgeText)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(state.isAuthorized ? palette.success : palette.textSecondary)
                        }
                        Text(account.email ?? "Local Guest Profile")
                            .font(.caption)
                            .foregroundStyle(palette.textSecondary)

                        if !account.isGuest {
                            HStack(spacing: 12) {
                                Button(state.isAuthorized ? "Re-Authorize OAuth" : "Authorize Google Access") {
                                    Task {
                                        await env.accountManager.authorizeProfile(account)
                                        let active = env.accountManager.activeProfile
                                        if let token = await env.accountManager.validAccessToken(for: active) {
                                            await env.catalog.loadVideoHomeIfNeeded(
                                                accessToken: token,
                                                profileID: active.id,
                                                profileStore: env.profileStore,
                                                force: true
                                            )
                                        }
                                    }
                                }
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(palette.accent)

                                if state.isAuthorized {
                                    Button("Clear Local Token", role: .destructive) {
                                        env.accountManager.revokeLocalAuthorization(for: account)
                                    }
                                    .font(.caption.weight(.semibold))
                                }
                            }
                            .padding(.top, 2)
                        }

                        if case .error(let msg) = state {
                            Text(msg)
                                .font(.caption2)
                                .foregroundStyle(palette.destructive)
                        }
                    }
                    .padding(.vertical, 4)
                    .listRowBackground(palette.card)
                }

                Picker("YouTube Trending & Explore Region", selection: $settings.youTubeRegionCode) {
                    ForEach(GlobalSettingsStore.supportedRegions, id: \.code) { region in
                        Text("\(region.name) (\(region.code))").tag(region.code)
                    }
                }
                .listRowBackground(palette.card)

                VStack(alignment: .leading, spacing: 8) {
                    let takeout = env.catalog.recommendationEngine.loadTakeoutSignals(for: profile.id)
                    Text("Cross-Device YouTube Personalisation (Google Takeout)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(palette.textSecondary)
                    Text(takeout.hasData
                         ? "Imported \(takeout.importedWatchCount) watched videos & \(takeout.importedSearchCount) searches for \(profile.displayName)."
                         : "Import watch-history.json or search-history.json from Google Takeout to personalise Home across iPhone, Desktop & other devices.")
                        .font(.caption2)
                        .foregroundStyle(palette.textSecondary)
                    HStack(spacing: 12) {
                        Button("Import Takeout JSON") {
                            showTakeoutImporter = true
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(palette.accent)

                        if takeout.hasData {
                            Button("Clear Imported Signals", role: .destructive) {
                                env.catalog.recommendationEngine.clearTakeoutSignals(for: profile.id)
                                takeoutStatusText = "Cleared Takeout signals"
                            }
                            .font(.caption.weight(.semibold))
                        }
                    }
                    if let takeoutStatusText {
                        Text(takeoutStatusText)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(palette.success)
                    }
                }
                .listRowBackground(palette.card)

                VStack(alignment: .leading, spacing: 6) {
                    Text("YouTube Data API v3 Key (Optional)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(palette.textSecondary)
                    TextField("Enter your Google Cloud API key", text: $settings.youTubeAPIKey)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.footnote.monospaced())
                }
                .listRowBackground(palette.card)

                VStack(alignment: .leading, spacing: 6) {
                    Text("Google iOS OAuth 2.0 Client ID (Optional)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(palette.textSecondary)
                    TextField("xxxx.apps.googleusercontent.com", text: $settings.googleOAuthClientID)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.footnote.monospaced())
                }
                .listRowBackground(palette.card)

                VStack(alignment: .leading, spacing: 8) {
                    Text("साVAN API Endpoint (Unofficial shnwazdev-jiosaavn-api)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(palette.textSecondary)
                    TextField(GlobalSettingsStore.defaultSaavanAPIBaseURL, text: $settings.saavanAPIBaseURL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .font(.footnote.monospaced())
                    HStack {
                        Button {
                            Task {
                                isTestingSaavan = true
                                let ok = await env.catalog.saavanClient.checkHealth(baseURL: settings.saavanAPIBaseURL)
                                saavanStatusText = ok ? "Connected ✓" : "Unreachable (check URL or host)"
                                isTestingSaavan = false
                            }
                        } label: {
                            Text(isTestingSaavan ? "Checking…" : "Test साVAN Endpoint")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(palette.accent)
                        }
                        Spacer()
                        if let saavanStatusText {
                            Text(saavanStatusText)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(saavanStatusText.contains("✓") ? palette.success : palette.warning)
                        }
                    }
                }
                .listRowBackground(palette.card)
            } header: {
                Text("Accounts & Official API Credentials")
            } footer: {
                Text("Credentials are never hardcoded. Configure your Google Cloud iOS OAuth Client ID and YouTube Data API v3 key to enable live account subscriptions and YouTube catalog sync.")
            }

            // 7. Application Information
            Section {
                HStack {
                    Text("App Name")
                    Spacer()
                    Text("REy. (v2.4.1)")
                        .foregroundStyle(palette.textSecondary)
                }
                .listRowBackground(palette.card)

                HStack {
                    Text("Architecture")
                    Spacer()
                    Text("SwiftUI • AVFoundation • AVKit • SwiftData")
                        .font(.caption)
                        .foregroundStyle(palette.textSecondary)
                }
                .listRowBackground(palette.card)

                HStack {
                    Text("Music Audio Engine")
                    Spacer()
                    Text("Background Audio-Only (Audius)")
                        .font(.caption)
                        .foregroundStyle(palette.textSecondary)
                }
                .listRowBackground(palette.card)

                HStack {
                    Text("Video Picture-in-Picture")
                    Spacer()
                    Text(settings.videoPiPEnabled ? "ON (iOS Native)" : "OFF (Background Audio Independent)")
                        .font(.caption)
                        .foregroundStyle(palette.textSecondary)
                }
                .listRowBackground(palette.card)
            } header: {
                Text("About REy.")
            } footer: {
                Text("Audio continues when locked or switching apps. If iOS force-quits REy. from the app switcher, playback stops as managed by iOS and your saved position is restored when you reopen REy.")
            }
        }
        .scrollContentBackground(.hidden)
        .background(palette.canvas.ignoresSafeArea())
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            let bytes = await ImageCacheManager.shared.diskCacheSizeBytes()
            cacheSizeText = ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
        }
        .sheet(isPresented: $showHistorySheet) {
            HistoryManagementView(initialTab: env.playback.currentMode == .video ? .video : .music)
                .environment(\.svPalette, palette)
        }
        .confirmationDialog("Clear all local history, playlists, and subscriptions for \(profile.displayName)?", isPresented: $confirmClearProfileData, titleVisibility: .visible) {
            Button("Clear Profile Data", role: .destructive) {
                env.profileStore.clearAllData(for: profile.id)
            }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Reset all local data for the Guest profile?", isPresented: $confirmClearGuestData, titleVisibility: .visible) {
            Button("Reset Guest Data", role: .destructive) {
                env.profileStore.clearAllData(for: AccountProfile.guest.id)
            }
            Button("Cancel", role: .cancel) {}
        }
        .fileImporter(
            isPresented: $showTakeoutImporter,
            allowedContentTypes: [.json],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                let accessed = url.startAccessingSecurityScopedResource()
                defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                do {
                    let data = try Data(contentsOf: url)
                    let imported = try env.catalog.recommendationEngine.importTakeoutJSON(data: data, for: profile.id)
                    takeoutStatusText = "Imported \(imported.importedWatchCount) watches & \(imported.importedSearchCount) searches ✓"
                    Task {
                        let token = await env.accountManager.validAccessToken(for: profile)
                        await env.catalog.loadVideoHomeIfNeeded(
                            accessToken: token,
                            profileID: profile.id,
                            profileStore: env.profileStore,
                            force: true
                        )
                    }
                } catch {
                    takeoutStatusText = error.localizedDescription
                }
            case .failure(let error):
                takeoutStatusText = error.localizedDescription
            }
        }
    }
}

public struct ThemeSettingsDetailView: View {
    @Environment(\.svPalette) private var palette
    @Environment(AppEnvironment.self) private var env

    public init() {}

    public var body: some View {
        List {
            ForEach(AppThemePreference.allCases) { option in
                let selected = env.themeManager.preference == option
                Button {
                    withAnimation(.easeInOut(duration: 0.25)) {
                        env.themeManager.preference = option
                    }
                } label: {
                    HStack(spacing: 14) {
                        themeSwatch(for: option)

                        VStack(alignment: .leading, spacing: 3) {
                            Text(option.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(palette.textPrimary)
                            Text(option.subtitle)
                                .font(.caption)
                                .foregroundStyle(palette.textSecondary)
                        }

                        Spacer()

                        if selected {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(palette.accent)
                        }
                    }
                    .padding(.vertical, 4)
                }
                .listRowBackground(palette.card)
            }
        }
        .scrollContentBackground(.hidden)
        .background(palette.canvas.ignoresSafeArea())
        .navigationTitle("Appearance")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private func themeSwatch(for option: AppThemePreference) -> some View {
        switch option {
        case .darkDeepPurple:
            Circle()
                .fill(LinearGradient(colors: [StreamVaultPalette.deepPurpleDark.canvas, StreamVaultPalette.deepPurpleDark.accent], startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: 34, height: 34)
        case .lightDeepRed:
            Circle()
                .fill(LinearGradient(colors: [StreamVaultPalette.deepRedLight.canvas, StreamVaultPalette.deepRedLight.accent], startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: 34, height: 34)
                .overlay(Circle().stroke(StreamVaultPalette.deepRedLight.border, lineWidth: 1))
        case .automatic:
            Circle()
                .fill(LinearGradient(colors: [StreamVaultPalette.deepPurpleDark.accent, StreamVaultPalette.deepRedLight.accent], startPoint: .leading, endPoint: .trailing))
                .frame(width: 34, height: 34)
        }
    }
}

public struct VideoQualitySettingsView: View {
    @Environment(\.svPalette) private var palette
    @Environment(AppEnvironment.self) private var env

    public init() {}

    public var body: some View {
        List {
            Section {
                Button {
                    env.settings.sharedVideoQuality = .autoHighestSuitable
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Auto — Highest Suitable Quality")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(palette.textPrimary)
                            Text("Automatically picks the highest resolution sustainable on your current network without forcing stalls.")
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
                .listRowBackground(palette.card)
            } header: {
                Text("Default (Shared Across All Three Profiles)")
            }

            Section {
                ForEach(VideoResolution.allCases.reversed()) { resolution in
                    let isSelected = env.settings.sharedVideoQuality == .manual(resolution)
                    Button {
                        env.settings.sharedVideoQuality = .manual(resolution)
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(resolution.label)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(palette.textPrimary)
                                Text(resolution.dimensionSummary)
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
                    .listRowBackground(palette.card)
                }
            } header: {
                Text("Manual Target Resolution")
            } footer: {
                Text("StreamVault only activates resolutions genuinely offered by the video source. If a source tops out at 1080p, 4K/8K is never upscaled or fabricated.")
            }
        }
        .scrollContentBackground(.hidden)
        .background(palette.canvas.ignoresSafeArea())
        .navigationTitle("Video Quality")
        .navigationBarTitleDisplayMode(.inline)
    }
}
