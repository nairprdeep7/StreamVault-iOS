import Foundation

/// Persists global application preferences, including the single cross-profile shared
/// Video Quality preference, last active AppMode, playback speed, subtitles, and API config.
@MainActor
@Observable
public final class GlobalSettingsStore {
    private enum Keys {
        static let activeMode = "streamvault.global.activeMode"
        static let videoQuality = "streamvault.global.sharedVideoQuality"
        static let audioQuality = "streamvault.global.audioQuality"
        static let defaultPlaybackSpeed = "streamvault.global.defaultPlaybackSpeed"
        static let captionsEnabledByDefault = "streamvault.global.captionsEnabled"
        static let preferredCaptionLanguage = "streamvault.global.preferredCaptionLanguage"
        static let backgroundAudioEnabled = "streamvault.global.musicBackgroundAudioEnabled"
        static let allowCellularHighQuality = "streamvault.global.allowCellularHighQuality"
        static let autoPlayNextInMusic = "streamvault.global.autoPlayNextInMusic"
        static let videoAutoPlayNext = "streamvault.global.videoAutoPlayNext"
        static let videoPiPEnabled = "streamvault.global.videoPiPEnabled"
        static let videoBackgroundAudioEnabled = "streamvault.global.videoBackgroundAudioEnabled"
        static let videoModeEnabled = "streamvault.global.mode.videoEnabled"
        static let musicModeEnabled = "streamvault.global.mode.musicEnabled"
        static let saavanModeEnabled = "streamvault.global.mode.saavanEnabled"
        static let saavanAPIBaseURL = "streamvault.config.saavanAPIBaseURL"
        static let saavanLanguage = "streamvault.config.saavanLanguage"
        static let youtubeAPIKey = "streamvault.config.youtubeAPIKey"
        static let googleOAuthClientID = "streamvault.config.googleOAuthClientID"
        static let youtubeRegionCode = "streamvault.config.youtubeRegionCode"
    }

    private let defaults: UserDefaults

    /// Persisted operating mode restored automatically across application launches.
    public var lastActiveMode: AppMode {
        didSet { defaults.set(lastActiveMode.rawValue, forKey: Keys.activeMode) }
    }

    /// Explicitly shared across all three profiles (Primary, Secondary, Guest).
    public var sharedVideoQuality: VideoQualityPreference {
        didSet {
            if let data = try? JSONEncoder().encode(sharedVideoQuality) {
                defaults.set(data, forKey: Keys.videoQuality)
            }
        }
    }

    /// Audio quality preference for Music Mode (Auto Adaptive, High, Standard, Data Saver).
    public var audioQualityPreference: AudioQualityPreference {
        didSet { defaults.set(audioQualityPreference.rawValue, forKey: Keys.audioQuality) }
    }

    public var defaultPlaybackSpeed: Float {
        didSet { defaults.set(defaultPlaybackSpeed, forKey: Keys.defaultPlaybackSpeed) }
    }

    public var captionsEnabledByDefault: Bool {
        didSet { defaults.set(captionsEnabledByDefault, forKey: Keys.captionsEnabledByDefault) }
    }

    public var preferredCaptionLanguage: String {
        didSet { defaults.set(preferredCaptionLanguage, forKey: Keys.preferredCaptionLanguage) }
    }

    public var musicBackgroundAudioEnabled: Bool {
        didSet { defaults.set(musicBackgroundAudioEnabled, forKey: Keys.backgroundAudioEnabled) }
    }

    public var allowCellularHighQuality: Bool {
        didSet { defaults.set(allowCellularHighQuality, forKey: Keys.allowCellularHighQuality) }
    }

    public var autoPlayNextInMusic: Bool {
        didSet { defaults.set(autoPlayNextInMusic, forKey: Keys.autoPlayNextInMusic) }
    }

    /// Video Mode Auto Play ON/OFF: automatically plays next video when current video finishes.
    public var videoAutoPlayNext: Bool {
        didSet { defaults.set(videoAutoPlayNext, forKey: Keys.videoAutoPlayNext) }
    }

    /// Independent Picture-in-Picture ON/OFF control for Video Mode (never affects background audio).
    public var videoPiPEnabled: Bool {
        didSet { defaults.set(videoPiPEnabled, forKey: Keys.videoPiPEnabled) }
    }

    /// Independent Background Audio Playback ON/OFF control for Video Mode (works even when PiP is OFF).
    public var videoBackgroundAudioEnabled: Bool {
        didSet { defaults.set(videoBackgroundAudioEnabled, forKey: Keys.videoBackgroundAudioEnabled) }
    }

    /// Independent mode visibility switches (all three may be enabled simultaneously).
    public var isVideoModeEnabled: Bool {
        didSet { defaults.set(isVideoModeEnabled, forKey: Keys.videoModeEnabled) }
    }

    public var isMusicModeEnabled: Bool {
        didSet { defaults.set(isMusicModeEnabled, forKey: Keys.musicModeEnabled) }
    }

    public var isSaavanModeEnabled: Bool {
        didSet { defaults.set(isSaavanModeEnabled, forKey: Keys.saavanModeEnabled) }
    }

    /// Returns all currently enabled modes in canonical order (always at least one).
    public var enabledModes: [AppMode] {
        var list: [AppMode] = []
        if isVideoModeEnabled { list.append(.video) }
        if isMusicModeEnabled { list.append(.music) }
        if isSaavanModeEnabled { list.append(.saavan) }
        return list.isEmpty ? [.video] : list
    }

    public func isModeEnabled(_ mode: AppMode) -> Bool {
        switch mode {
        case .video: return isVideoModeEnabled
        case .music: return isMusicModeEnabled
        case .saavan: return isSaavanModeEnabled
        }
    }

    /// Safely toggles mode visibility while preventing disabling the final remaining active mode.
    @discardableResult
    public func setModeEnabled(_ mode: AppMode, enabled: Bool) -> Bool {
        if !enabled && enabledModes.count <= 1 && isModeEnabled(mode) {
            return false
        }
        switch mode {
        case .video: isVideoModeEnabled = enabled
        case .music: isMusicModeEnabled = enabled
        case .saavan: isSaavanModeEnabled = enabled
        }
        return true
    }

    /// Live self-hosted shnwazdev-jiosaavn-api production URL deployed on Vercel (bom1 Mumbai).
    public static let defaultSaavanAPIBaseURL = "https://saavan-api-teal.vercel.app"

    /// Unofficial shnwazdev-jiosaavn-api base URL (default: live Vercel deployment, customizable in Settings).
    public var saavanAPIBaseURL: String {
        didSet {
            let clean = saavanAPIBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
            defaults.set(clean.isEmpty ? Self.defaultSaavanAPIBaseURL : clean, forKey: Keys.saavanAPIBaseURL)
        }
    }

    public var saavanLanguage: SaavanLanguage {
        didSet { defaults.set(saavanLanguage.rawValue, forKey: Keys.saavanLanguage) }
    }

    /// Optional user-supplied Google Cloud YouTube Data API v3 key (never hardcoded).
    public var youTubeAPIKey: String {
        didSet { defaults.set(youTubeAPIKey.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Keys.youtubeAPIKey) }
    }

    /// Optional user-supplied Google iOS OAuth 2.0 Client ID (never hardcoded).
    public var googleOAuthClientID: String {
        didSet { defaults.set(googleOAuthClientID.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Keys.googleOAuthClientID) }
    }

    /// ISO-3166-1 alpha-2 region code for YouTube Trending & Explore (defaults to India "IN").
    public var youTubeRegionCode: String {
        didSet {
            let clean = youTubeRegionCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            defaults.set(clean.count == 2 ? clean : "IN", forKey: Keys.youtubeRegionCode)
        }
    }

    public static let supportedRegions: [(code: String, name: String)] = [
        ("IN", "India"),
        ("US", "United States"),
        ("GB", "United Kingdom"),
        ("CA", "Canada"),
        ("AU", "Australia"),
        ("JP", "Japan"),
        ("KR", "South Korea"),
        ("DE", "Germany"),
        ("FR", "France"),
        ("SG", "Singapore")
    ]

    public static let supportedPlaybackSpeeds: [Float] = [
        0.25, 0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0, 2.5
    ]

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        if let rawMode = defaults.string(forKey: Keys.activeMode),
           let parsedMode = AppMode(rawValue: rawMode) {
            self.lastActiveMode = parsedMode
        } else {
            self.lastActiveMode = .video
        }

        if let data = defaults.data(forKey: Keys.videoQuality),
           let decoded = try? JSONDecoder().decode(VideoQualityPreference.self, from: data) {
            self.sharedVideoQuality = decoded
        } else {
            self.sharedVideoQuality = .autoHighestSuitable
        }

        if let rawAudio = defaults.string(forKey: Keys.audioQuality),
           let parsedAudio = AudioQualityPreference(rawValue: rawAudio) {
            self.audioQualityPreference = parsedAudio
        } else {
            self.audioQualityPreference = .autoAdaptive
        }

        let storedSpeed = defaults.float(forKey: Keys.defaultPlaybackSpeed)
        self.defaultPlaybackSpeed = storedSpeed > 0 ? storedSpeed : 1.0

        self.captionsEnabledByDefault = defaults.bool(forKey: Keys.captionsEnabledByDefault)
        self.preferredCaptionLanguage = defaults.string(forKey: Keys.preferredCaptionLanguage) ?? "en"

        if defaults.object(forKey: Keys.backgroundAudioEnabled) != nil {
            self.musicBackgroundAudioEnabled = defaults.bool(forKey: Keys.backgroundAudioEnabled)
        } else {
            self.musicBackgroundAudioEnabled = true
        }

        self.allowCellularHighQuality = defaults.bool(forKey: Keys.allowCellularHighQuality)

        if defaults.object(forKey: Keys.autoPlayNextInMusic) != nil {
            self.autoPlayNextInMusic = defaults.bool(forKey: Keys.autoPlayNextInMusic)
        } else {
            self.autoPlayNextInMusic = true
        }

        if defaults.object(forKey: Keys.videoAutoPlayNext) != nil {
            self.videoAutoPlayNext = defaults.bool(forKey: Keys.videoAutoPlayNext)
        } else {
            self.videoAutoPlayNext = true
        }

        if defaults.object(forKey: Keys.videoPiPEnabled) != nil {
            self.videoPiPEnabled = defaults.bool(forKey: Keys.videoPiPEnabled)
        } else {
            self.videoPiPEnabled = true
        }

        if defaults.object(forKey: Keys.videoBackgroundAudioEnabled) != nil {
            self.videoBackgroundAudioEnabled = defaults.bool(forKey: Keys.videoBackgroundAudioEnabled)
        } else {
            self.videoBackgroundAudioEnabled = true
        }

        self.isVideoModeEnabled = defaults.object(forKey: Keys.videoModeEnabled) as? Bool ?? true
        self.isMusicModeEnabled = defaults.object(forKey: Keys.musicModeEnabled) as? Bool ?? true
        self.isSaavanModeEnabled = defaults.object(forKey: Keys.saavanModeEnabled) as? Bool ?? true
        let storedSaavanURL = (defaults.string(forKey: Keys.saavanAPIBaseURL) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if storedSaavanURL.isEmpty || storedSaavanURL.contains("jio.shnwaz.dev") {
            self.saavanAPIBaseURL = Self.defaultSaavanAPIBaseURL
            defaults.set(Self.defaultSaavanAPIBaseURL, forKey: Keys.saavanAPIBaseURL)
        } else {
            self.saavanAPIBaseURL = storedSaavanURL
        }
        if let rawLang = defaults.string(forKey: Keys.saavanLanguage),
           let parsedLang = SaavanLanguage(rawValue: rawLang) {
            self.saavanLanguage = parsedLang
        } else {
            self.saavanLanguage = .all
        }

        let envAPIKey = Bundle.main.object(forInfoDictionaryKey: "YOUTUBE_DATA_API_KEY") as? String ?? ""
        self.youTubeAPIKey = defaults.string(forKey: Keys.youtubeAPIKey) ?? envAPIKey

        let envClientID = Bundle.main.object(forInfoDictionaryKey: "GOOGLE_OAUTH_IOS_CLIENT_ID") as? String ?? ""
        self.googleOAuthClientID = defaults.string(forKey: Keys.googleOAuthClientID) ?? envClientID

        let storedRegion = defaults.string(forKey: Keys.youtubeRegionCode)?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if let storedRegion, storedRegion.count == 2 {
            self.youTubeRegionCode = storedRegion
        } else {
            self.youTubeRegionCode = "IN"
        }

        // Ensure restored lastActiveMode is among enabled modes (all stored properties initialized)
        if !self.isModeEnabled(self.lastActiveMode), let firstEnabled = self.enabledModes.first {
            self.lastActiveMode = firstEnabled
        }
    }
}
