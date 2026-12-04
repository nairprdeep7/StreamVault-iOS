import Foundation

public enum AccountKind: String, Codable, Sendable {
    case googlePrimary
    case googleSecondary
    case guest
}

public enum OAuthAuthorizationState: Equatable, Sendable {
    case notApplicableGuest
    case pendingSetup
    case authorizing
    case authorized(expiresAt: Date)
    case expired
    case error(String)

    public var isAuthorized: Bool {
        if case .authorized = self { return true }
        return false
    }

    public var badgeText: String {
        switch self {
        case .notApplicableGuest: return "Local Guest"
        case .pendingSetup: return "OAuth Setup Needed"
        case .authorizing: return "Authorizing…"
        case .authorized: return "Google Authorized"
        case .expired: return "Session Expired"
        case .error: return "Auth Error"
        }
    }
}

/// Represents one of the three independent StreamVault profiles.
public struct AccountProfile: Identifiable, Hashable, Codable, Sendable {
    public let id: String
    public let displayName: String
    public let email: String?
    public let kind: AccountKind
    public let initials: String
    public let accentHex: String

    public var isGuest: Bool { kind == .guest }

    public static let primary = AccountProfile(
        id: "profile_primary_deeptrax50213",
        displayName: "DeepTrax Primary",
        email: "deeptrax50213@gmail.com",
        kind: .googlePrimary,
        initials: "DP",
        accentHex: "#9D6BFF"
    )

    public static let secondary = AccountProfile(
        id: "profile_secondary_deeptrax7",
        displayName: "DeepTrax Secondary",
        email: "deeptrax7@gmail.com",
        kind: .googleSecondary,
        initials: "D7",
        accentHex: "#C42034"
    )

    public static let guest = AccountProfile(
        id: "profile_guest_local",
        displayName: "Guest",
        email: nil,
        kind: .guest,
        initials: "G",
        accentHex: "#6E7B8B"
    )

    public static let builtInProfiles: [AccountProfile] = [
        .primary,
        .secondary,
        .guest
    ]
}

/// OAuth 2.0 token bundle stored securely in Apple Keychain per profile ID.
/// Never hardcoded or persisted to UserDefaults.
public struct OAuthTokenBundle: Codable, Sendable {
    public let accessToken: String
    public let refreshToken: String?
    public let tokenType: String
    public let expiresAt: Date
    public let grantedEmail: String?
    public let scope: String?

    public var isAccessTokenValid: Bool {
        Date().addingTimeInterval(60) < expiresAt
    }

    public init(
        accessToken: String,
        refreshToken: String?,
        tokenType: String = "Bearer",
        expiresAt: Date,
        grantedEmail: String?,
        scope: String?
    ) {
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.tokenType = tokenType
        self.expiresAt = expiresAt
        self.grantedEmail = grantedEmail
        self.scope = scope
    }
}
