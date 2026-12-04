import Foundation

/// The two completely isolated operating modes of StreamVault.
public enum AppMode: String, Codable, CaseIterable, Sendable {
    case video
    case music

    public var displayName: String {
        switch self {
        case .video: return "Video"
        case .music: return "Music"
        }
    }

    public var accessibilitySwitchHint: String {
        switch self {
        case .video: return "Switch to audio-only Music Mode"
        case .music: return "Switch to Video Mode and restore saved position"
        }
    }
}

/// Strictly four bottom navigation destinations shared structurally across both modes.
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
        case (.music, .home):
            return selected ? "music.note.house.fill" : "music.note.house"
        case (.music, .explore):
            return selected ? "sparkles.rectangle.stack.fill" : "sparkles.rectangle.stack"
        case (.music, .subscriptions):
            return selected ? "person.2.wave.2.fill" : "person.2.wave.2"
        case (.music, .library):
            return selected ? "music.note.list" : "music.note.list"
        }
    }
}

/// User-selectable color theme behavior persisted across restarts.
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
