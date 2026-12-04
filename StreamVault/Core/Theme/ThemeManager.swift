import SwiftUI

/// Design tokens for StreamVault's original native iOS visual identity.
/// - Dark Theme: Deep Purple palette
/// - Light Theme: Deep Red palette
public struct StreamVaultPalette: Sendable {
    public let isDark: Bool
    public let canvas: Color
    public let surface: Color
    public let card: Color
    public let elevatedCard: Color
    public let accent: Color
    public let accentSecondary: Color
    public let accentSubtle: Color
    public let textPrimary: Color
    public let textSecondary: Color
    public let textTertiary: Color
    public let border: Color
    public let success: Color
    public let warning: Color
    public let destructive: Color
    public let brandPlayRed: Color
    public let heroGradient: [Color]

    /// Deep Purple Dark Theme
    public static let deepPurpleDark = StreamVaultPalette(
        isDark: true,
        canvas: Color(red: 0.043, green: 0.027, blue: 0.078),          // #0B0714
        surface: Color(red: 0.082, green: 0.055, blue: 0.149),         // #150E26
        card: Color(red: 0.118, green: 0.082, blue: 0.208),            // #1E1535
        elevatedCard: Color(red: 0.161, green: 0.114, blue: 0.278),    // #291D47
        accent: Color(red: 0.616, green: 0.420, blue: 1.000),          // #9D6BFF
        accentSecondary: Color(red: 0.769, green: 0.631, blue: 1.000), // #C4A1FF
        accentSubtle: Color(red: 0.431, green: 0.235, blue: 0.820).opacity(0.24),
        textPrimary: Color(red: 0.965, green: 0.949, blue: 1.000),     // #F6F2FF
        textSecondary: Color(red: 0.725, green: 0.663, blue: 0.855),   // #B9A9DA
        textTertiary: Color(red: 0.525, green: 0.467, blue: 0.663),    // #8677A9
        border: Color(red: 0.220, green: 0.161, blue: 0.361),          // #38295C
        success: Color(red: 0.298, green: 0.851, blue: 0.569),
        warning: Color(red: 0.980, green: 0.745, blue: 0.251),
        destructive: Color(red: 0.957, green: 0.329, blue: 0.408),
        brandPlayRed: Color(red: 0.878, green: 0.125, blue: 0.188),    // #E02030
        heroGradient: [
            Color(red: 0.247, green: 0.118, blue: 0.490),
            Color(red: 0.118, green: 0.063, blue: 0.235),
            Color(red: 0.043, green: 0.027, blue: 0.078)
        ]
    )

    /// Deep Red Light Theme
    public static let deepRedLight = StreamVaultPalette(
        isDark: false,
        canvas: Color(red: 0.988, green: 0.969, blue: 0.969),          // #FCF7F7
        surface: Color(red: 1.000, green: 1.000, blue: 1.000),         // #FFFFFF
        card: Color(red: 0.969, green: 0.925, blue: 0.933),            // #F7ECEE
        elevatedCard: Color(red: 0.996, green: 0.980, blue: 0.984),    // #FEFAFB
        accent: Color(red: 0.620, green: 0.078, blue: 0.141),          // #9E1424
        accentSecondary: Color(red: 0.769, green: 0.125, blue: 0.204), // #C42034
        accentSubtle: Color(red: 0.620, green: 0.078, blue: 0.141).opacity(0.12),
        textPrimary: Color(red: 0.106, green: 0.043, blue: 0.055),     // #1B0B0E
        textSecondary: Color(red: 0.388, green: 0.271, blue: 0.294),   // #63454B
        textTertiary: Color(red: 0.541, green: 0.431, blue: 0.455),    // #8A6E74
        border: Color(red: 0.910, green: 0.827, blue: 0.843),          // #E8D3D7
        success: Color(red: 0.114, green: 0.580, blue: 0.345),
        warning: Color(red: 0.780, green: 0.471, blue: 0.024),
        destructive: Color(red: 0.784, green: 0.106, blue: 0.165),
        brandPlayRed: Color(red: 0.765, green: 0.094, blue: 0.157),    // #C31828
        heroGradient: [
            Color(red: 0.620, green: 0.078, blue: 0.141).opacity(0.18),
            Color(red: 0.969, green: 0.925, blue: 0.933),
            Color(red: 0.988, green: 0.969, blue: 0.969)
        ]
    )

    /// साVAN Very-Light Glowing Mint-Green Theme (high contrast dark emerald lettering)
    public static let saavanMintGlow = StreamVaultPalette(
        isDark: false,
        canvas: Color(red: 0.945, green: 1.000, blue: 0.965),          // #F1FFF6 very light mint
        surface: Color(red: 0.980, green: 1.000, blue: 0.988),         // #FAFFFC almost white mint
        card: Color(red: 0.894, green: 0.988, blue: 0.933),            // #E4FCEE subtle mint glow
        elevatedCard: Color(red: 0.835, green: 0.973, blue: 0.894),    // #D5F8E4 elevated mint
        accent: Color(red: 0.043, green: 0.365, blue: 0.200),          // #0B5D33 deep dark green
        accentSecondary: Color(red: 0.082, green: 0.588, blue: 0.329), // #159654 glowing emerald
        accentSubtle: Color(red: 0.082, green: 0.588, blue: 0.329).opacity(0.16),
        textPrimary: Color(red: 0.024, green: 0.196, blue: 0.106),     // #06321B dark forest green
        textSecondary: Color(red: 0.141, green: 0.365, blue: 0.247),   // #245D3F readable green-gray
        textTertiary: Color(red: 0.275, green: 0.486, blue: 0.376),    // #467C60
        border: Color(red: 0.722, green: 0.918, blue: 0.808),          // #B8EACE soft mint border
        success: Color(red: 0.067, green: 0.522, blue: 0.286),
        warning: Color(red: 0.720, green: 0.440, blue: 0.020),
        destructive: Color(red: 0.784, green: 0.106, blue: 0.165),
        brandPlayRed: Color(red: 0.765, green: 0.094, blue: 0.157),
        heroGradient: [
            Color(red: 0.745, green: 0.969, blue: 0.847),
            Color(red: 0.898, green: 0.992, blue: 0.937),
            Color(red: 0.953, green: 1.000, blue: 0.973)
        ]
    )
}

@MainActor
@Observable
public final class ThemeManager {
    private static let storageKey = "streamvault.theme.preference"
    private let defaults: UserDefaults

    public var preference: AppThemePreference {
        didSet {
            defaults.set(preference.rawValue, forKey: Self.storageKey)
        }
    }

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let raw = defaults.string(forKey: Self.storageKey),
           let saved = AppThemePreference(rawValue: raw) {
            self.preference = saved
        } else {
            self.preference = .automatic
        }
    }

    public var preferredColorScheme: ColorScheme? {
        switch preference {
        case .darkDeepPurple: return .dark
        case .lightDeepRed: return .light
        case .automatic: return nil
        }
    }

    public func palette(for systemColorScheme: ColorScheme, mode: AppMode = .video) -> StreamVaultPalette {
        if mode == .saavan {
            return .saavanMintGlow
        }
        switch preference {
        case .darkDeepPurple:
            return .deepPurpleDark
        case .lightDeepRed:
            return .deepRedLight
        case .automatic:
            return systemColorScheme == .dark ? .deepPurpleDark : .deepRedLight
        }
    }

    public func effectiveColorScheme(for mode: AppMode) -> ColorScheme? {
        if mode == .saavan {
            return .light
        }
        return preferredColorScheme
    }
}

private struct StreamVaultPaletteKey: EnvironmentKey {
    static let defaultValue: StreamVaultPalette = .deepPurpleDark
}

public extension EnvironmentValues {
    var svPalette: StreamVaultPalette {
        get { self[StreamVaultPaletteKey.self] }
        set { self[StreamVaultPaletteKey.self] = newValue }
    }
}
