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
        static let pictureInPictureEnabled = "streamvault.global.pipEnabled"
        static let youtubeAPIKey = "streamvault.config.youtubeAPIKey"
        static let googleOAuthClientID = "streamvault.config.googleOAuthClientID"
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

    public var pictureInPictureEnabled: Bool {
        didSet { defaults.set(pictureInPictureEnabled, forKey: Keys.pictureInPictureEnabled) }
    }

    /// Optional user-supplied Google Cloud YouTube Data API v3 key (never hardcoded).
    public var youTubeAPIKey: String {
        didSet { defaults.set(youTubeAPIKey.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Keys.youtubeAPIKey) }
    }

    /// Optional user-supplied Google iOS OAuth 2.0 Client ID (never hardcoded).
    public var googleOAuthClientID: String {
        didSet { defaults.set(googleOAuthClientID.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Keys.googleOAuthClientID) }
    }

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

        if defaults.object(forKey: Keys.pictureInPictureEnabled) != nil {
            self.pictureInPictureEnabled = defaults.bool(forKey: Keys.pictureInPictureEnabled)
        } else {
            self.pictureInPictureEnabled = true
        }

        let envAPIKey = Bundle.main.object(forInfoDictionaryKey: "YOUTUBE_DATA_API_KEY") as? String ?? ""
        self.youTubeAPIKey = defaults.string(forKey: Keys.youtubeAPIKey) ?? envAPIKey

        let envClientID = Bundle.main.object(forInfoDictionaryKey: "GOOGLE_OAUTH_IOS_CLIENT_ID") as? String ?? ""
        self.googleOAuthClientID = defaults.string(forKey: Keys.googleOAuthClientID) ?? envClientID
    }
}
