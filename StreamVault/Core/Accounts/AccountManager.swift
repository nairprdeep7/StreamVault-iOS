import Foundation

/// Orchestrates StreamVault's three independent profiles:
/// 1. Primary default: deeptrax50213@gmail.com
/// 2. Secondary: deeptrax7@gmail.com
/// 3. Guest: local-only profile requiring no Google account
@MainActor
@Observable
public final class AccountManager {
    private static let activeProfileKey = "streamvault.account.activeProfileID"

    public let profiles: [AccountProfile] = AccountProfile.builtInProfiles
    public private(set) var activeProfile: AccountProfile
    public private(set) var authStates: [String: OAuthAuthorizationState] = [:]

    private let defaults: UserDefaults
    private let keychain: KeychainStore
    private let oauthService: GoogleOAuthService
    private let settings: GlobalSettingsStore

    public init(
        defaults: UserDefaults = .standard,
        keychain: KeychainStore = KeychainStore(),
        oauthService: GoogleOAuthService? = nil,
        settings: GlobalSettingsStore
    ) {
        self.defaults = defaults
        self.keychain = keychain
        self.oauthService = oauthService ?? GoogleOAuthService()
        self.settings = settings

        if let savedID = defaults.string(forKey: Self.activeProfileKey),
           let matched = AccountProfile.builtInProfiles.first(where: { $0.id == savedID }) {
            self.activeProfile = matched
        } else {
            self.activeProfile = .primary
        }

        refreshAllAuthStates()
    }

    /// Immediately switches active profile and persists selection across restarts.
    public func switchProfile(to profile: AccountProfile) {
        guard profile.id != activeProfile.id else { return }
        activeProfile = profile
        defaults.set(profile.id, forKey: Self.activeProfileKey)
        refreshAuthState(for: profile)
    }

    public func authState(for profile: AccountProfile) -> OAuthAuthorizationState {
        authStates[profile.id] ?? (profile.isGuest ? .notApplicableGuest : .pendingSetup)
    }

    public func refreshAllAuthStates() {
        for profile in profiles {
            refreshAuthState(for: profile)
        }
    }

    public func refreshAuthState(for profile: AccountProfile) {
        if profile.isGuest {
            authStates[profile.id] = .notApplicableGuest
            return
        }
        do {
            if let bundle = try keychain.loadTokenBundle(forProfileID: profile.id) {
                if bundle.isAccessTokenValid || bundle.refreshToken != nil {
                    authStates[profile.id] = .authorized(expiresAt: bundle.expiresAt)
                } else {
                    authStates[profile.id] = .expired
                }
            } else {
                authStates[profile.id] = .pendingSetup
            }
        } catch {
            authStates[profile.id] = .error(error.localizedDescription)
        }
    }

    /// Performs legitimate Google OAuth 2.0 PKCE setup for a Gmail profile and saves tokens to Keychain.
    public func authorizeProfile(_ profile: AccountProfile) async {
        guard !profile.isGuest else { return }
        authStates[profile.id] = .authorizing
        do {
            let bundle = try await oauthService.authorize(
                profile: profile,
                clientID: settings.googleOAuthClientID
            )
            try keychain.saveTokenBundle(bundle, forProfileID: profile.id)
            authStates[profile.id] = .authorized(expiresAt: bundle.expiresAt)
        } catch {
            authStates[profile.id] = .error(error.localizedDescription)
        }
    }

    /// Returns a valid OAuth access token for the given profile, refreshing silently if needed.
    public func validAccessToken(for profile: AccountProfile) async -> String? {
        guard !profile.isGuest else { return nil }
        guard let stored = try? keychain.loadTokenBundle(forProfileID: profile.id) else {
            return nil
        }
        if stored.isAccessTokenValid {
            return stored.accessToken
        }
        do {
            let refreshed = try await oauthService.refreshToken(
                bundle: stored,
                clientID: settings.googleOAuthClientID
            )
            try keychain.saveTokenBundle(refreshed, forProfileID: profile.id)
            authStates[profile.id] = .authorized(expiresAt: refreshed.expiresAt)
            return refreshed.accessToken
        } catch {
            authStates[profile.id] = .expired
            return nil
        }
    }

    /// Removes stored Keychain OAuth tokens for a profile without affecting any other profile.
    public func revokeLocalAuthorization(for profile: AccountProfile) {
        guard !profile.isGuest else { return }
        try? keychain.deleteTokenBundle(forProfileID: profile.id)
        authStates[profile.id] = .pendingSetup
    }
}
