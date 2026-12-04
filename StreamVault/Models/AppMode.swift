import Foundation

/// The three completely independent operating modes of REy.
/// All three can be enabled simultaneously or toggled individually in Settings.
public enum AppMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case video
    case music
    case saavan

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .video: return "Video"
        case .music: return "Music"
        case .saavan: return "साVAN"
        }
    }

    public var subtitle: String {
        switch self {
        case .video: return "Video Mode"
        case .music: return "Music Audio"
        case .saavan: return "साVAN Audio"
        }
    }

    public var isAudioOnly: Bool {
        self != .video
    }

    public var accessibilitySwitchHint: String {
        switch self {
        case .video: return "Switch operating mode from Video Mode"
        case .music: return "Switch operating mode from Music Mode"
        case .saavan: return "Switch operating mode from साVAN Mode"
        }
    }
}

/// Strictly four bottom navigation destinations shared structurally across all three modes.
/// Profile is intentionally excluded and lives exclusively in the top-right bar.
public enum AppTab: String, Codable, CaseIterable, Identifiable, Sendable {
    case home
    case explore
    case subscriptions
    case library

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .home: return "Home"
        case .explore: return "Explore"
        case .subscriptions: return "Subscriptions"
        case .library: return "Library"
        }
    }

    public func systemImage(for mode: AppMode, selected: Bool) -> String {
        switch (mode, self) {
        case (.video, .home):
            return selected ? "house.fill" : "house"
        case (.video, .explore):
            return selected ? "safari.fill" : "safari"
        case (.video, .subscriptions):
            return selected ? "rectangle.stack.fill" : "rectangle.stack"
        case (.video, .library):
            return selected ? "play.square.stack.fill" : "play.square.stack"
        case (.music, .home), (.saavan, .home):
            return selected ? "music.note.house.fill" : "music.note.house"
        case (.music, .explore), (.saavan, .explore):
            return selected ? "sparkles.rectangle.stack.fill" : "sparkles.rectangle.stack"
        case (.music, .subscriptions), (.saavan, .subscriptions):
            return selected ? "person.2.wave.2.fill" : "person.2.wave.2"
        case (.music, .library), (.saavan, .library):
            return selected ? "music.note.list" : "music.note.list"
        }
    }
}

/// User-selectable color theme behavior persisted across restarts (Video & Music modes).
public enum AppThemePreference: String, Codable, CaseIterable, Identifiable, Sendable {
    case darkDeepPurple
    case lightDeepRed
    case automatic

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .darkDeepPurple: return "Dark — Deep Purple"
        case .lightDeepRed: return "Light — Deep Red"
        case .automatic: return "Automatic (System)"
        }
    }

    public var subtitle: String {
        switch self {
        case .darkDeepPurple: return "Obsidian & royal purple surfaces engineered for contrast"
        case .lightDeepRed: return "Warm porcelain canvas accented with deep crimson red"
        case .automatic: return "Follows your iPhone appearance automatically"
        }
    }
}

/// Multi-regional & international language catalogue filters supported in साVAN Mode.
public enum SaavanLanguage: String, Codable, CaseIterable, Identifiable, Sendable {
    case all = "All Languages"
    case hindi = "Hindi"
    case punjabi = "Punjabi"
    case haryanvi = "Haryanavi"
    case bhojpuri = "Bhojpuri"
    case english = "English"
    case russian = "Russian"
    case korean = "Korean"
    case japanese = "Japanese"
    case chinese = "Chinese"
    case tamil = "Tamil"
    case telugu = "Telugu"
    case malayalam = "Malayalam"
    case kannada = "Kannada"
    case marathi = "Marathi"
    case bengali = "Bengali"
    case gujarati = "Gujarati"
    case urdu = "Urdu"
    case international = "International"

    public var id: String { rawValue }

    /// Query keyword used to discover language-specific trending & recommendations via the API.
    public var discoveryQuery: String {
        switch self {
        case .all: return "trending top hits"
        case .hindi: return "hindi top hits"
        case .punjabi: return "punjabi hits"
        case .haryanvi: return "haryanvi songs"
        case .bhojpuri: return "bhojpuri hits"
        case .english: return "english pop hits"
        case .russian: return "russian music"
        case .korean: return "korean kpop"
        case .japanese: return "japanese jpop anime"
        case .chinese: return "chinese mandopop"
        case .tamil: return "tamil hits"
        case .telugu: return "telugu hits"
        case .malayalam: return "malayalam hits"
        case .kannada: return "kannada hits"
        case .marathi: return "marathi hits"
        case .bengali: return "bengali hits"
        case .gujarati: return "gujarati hits"
        case .urdu: return "urdu ghazal coke studio"
        case .international: return "global top charts"
        }
    }
}
