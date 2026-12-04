import AuthenticationServices
import CryptoKit
import Foundation
import UIKit

public enum GoogleOAuthError: LocalizedError {
    case missingClientID
    case cancelledByUser
    case invalidCallbackURL
    case missingAuthorizationCode
    case tokenExchangeFailed(String)
    case refreshFailed(String)
    case accountMismatch(expected: String, actual: String)

    public var errorDescription: String? {
        switch self {
        case .missingClientID:
            return "Configure a Google iOS OAuth 2.0 Client ID in Settings → Accounts to authorize YouTube API sync."
        case .cancelledByUser:
            return "Google authorization was cancelled."
        case .invalidCallbackURL:
            return "Received an invalid OAuth redirect callback."
        case .missingAuthorizationCode:
            return "Authorization response did not include an authorization code."
        case .tokenExchangeFailed(let detail):
            return "Could not complete Google OAuth token exchange: \(detail)"
        case .refreshFailed(let detail):
            return "Could not refresh Google session: \(detail)"
        case .accountMismatch(let expected, let actual):
            return "Authorized \(actual), which does not match this profile (\(expected))."
        }
    }
}

/// Implements legitimate Google OAuth 2.0 Authorization Code Flow with PKCE via ASWebAuthenticationSession.
/// No passwords, secrets, or tokens are ever hardcoded.
@MainActor
public final class GoogleOAuthService: NSObject, ASWebAuthenticationPresentationContextProviding {
    private static let authEndpoint = "https://accounts.google.com/o/oauth2/v2/auth"
    private static let tokenEndpoint = "https://oauth2.googleapis.com/token"
    private static let userInfoEndpoint = "https://www.googleapis.com/oauth2/v3/userinfo"
    private static let scopes = [
        "openid",
        "email",
        "profile",
        "https://www.googleapis.com/auth/youtube.readonly",
        "https://www.googleapis.com/auth/youtube"
    ]

    private let urlSession: URLSession
    private var activeSession: ASWebAuthenticationSession?

    public init(urlSession: URLSession = .shared) {
        self.urlSession = urlSession
        super.init()
    }

    public func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        if let keyWindow = scenes.flatMap(\.windows).first(where: \.isKeyWindow) {
            return keyWindow
        }
        if let firstScene = scenes.first {
            return UIWindow(windowScene: firstScene)
        }
        return ASPresentationAnchor()
    }

    /// Computes Google's required reversed-client-ID redirect URI scheme for iOS OAuth clients.
    public static func reversedClientScheme(for clientID: String) -> String {
        let components = clientID.split(separator: ".").reversed()
        return components.joined(separator: ".")
    }

    public func authorize(profile: AccountProfile, clientID: String) async throws -> OAuthTokenBundle {
        let trimmedID = clientID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedID.isEmpty else {
            throw GoogleOAuthError.missingClientID
        }

        let verifier = Self.generateCodeVerifier()
        let challenge = Self.codeChallenge(for: verifier)
        let scheme = Self.reversedClientScheme(for: trimmedID)
        let redirectURI = "\(scheme):/oauth2redirect/google"

        var components = URLComponents(string: Self.authEndpoint)!
        var queryItems: [URLQueryItem] = [
            URLQueryItem(name: "client_id", value: trimmedID),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "scope", value: Self.scopes.joined(separator: " ")),
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "access_type", value: "offline"),
            URLQueryItem(name: "prompt", value: "consent select_account")
        ]
        if let email = profile.email {
            queryItems.append(URLQueryItem(name: "login_hint", value: email))
        }
        components.queryItems = queryItems

        guard let authURL = components.url else {
            throw GoogleOAuthError.invalidCallbackURL
        }

        let callbackURL = try await startAuthSession(url: authURL, callbackScheme: scheme)
        guard let callbackComponents = URLComponents(url: callbackURL, resolvingAgainstBaseURL: false),
              let code = callbackComponents.queryItems?.first(where: { $0.name == "code" })?.value else {
            throw GoogleOAuthError.missingAuthorizationCode
        }

        var tokenBundle = try await exchangeCodeForTokens(
            code: code,
            codeVerifier: verifier,
            clientID: trimmedID,
            redirectURI: redirectURI
        )

        if let fetchedEmail = try? await fetchGrantedEmail(accessToken: tokenBundle.accessToken) {
            if let expected = profile.email, expected.caseInsensitiveCompare(fetchedEmail) != .orderedSame {
                throw GoogleOAuthError.accountMismatch(expected: expected, actual: fetchedEmail)
            }
            tokenBundle = OAuthTokenBundle(
                accessToken: tokenBundle.accessToken,
                refreshToken: tokenBundle.refreshToken,
                tokenType: tokenBundle.tokenType,
                expiresAt: tokenBundle.expiresAt,
                grantedEmail: fetchedEmail,
                scope: tokenBundle.scope
            )
        }

        return tokenBundle
    }

    public func refreshToken(bundle: OAuthTokenBundle, clientID: String) async throws -> OAuthTokenBundle {
        guard let refreshToken = bundle.refreshToken, !refreshToken.isEmpty else {
            throw GoogleOAuthError.refreshFailed("No refresh token available.")
        }
        let trimmedID = clientID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedID.isEmpty else {
            throw GoogleOAuthError.missingClientID
        }

        var request = URLRequest(url: URL(string: Self.tokenEndpoint)!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")

        let bodyParams = [
            "client_id": trimmedID,
            "grant_type": "refresh_token",
            "refresh_token": refreshToken
        ]
        request.httpBody = Self.formURLEncode(bodyParams)

        let (data, response) = try await urlSession.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let msg = String(data: data, encoding: .utf8) ?? "HTTP error"
            throw GoogleOAuthError.refreshFailed(msg)
        }

        let decoded = try JSONDecoder().decode(TokenResponseDTO.self, from: data)
        return OAuthTokenBundle(
            accessToken: decoded.access_token,
            refreshToken: decoded.refresh_token ?? refreshToken,
            tokenType: decoded.token_type ?? "Bearer",
            expiresAt: Date().addingTimeInterval(TimeInterval(decoded.expires_in ?? 3600)),
            grantedEmail: bundle.grantedEmail,
            scope: decoded.scope ?? bundle.scope
        )
    }

    private func startAuthSession(url: URL, callbackScheme: String) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            let session = ASWebAuthenticationSession(url: url, callbackURLScheme: callbackScheme) { callbackURL, error in
                Task { @MainActor in
                    self.activeSession = nil
                }
                if let error = error as? ASWebAuthenticationSessionError, error.code == .canceledLogin {
                    continuation.resume(throwing: GoogleOAuthError.cancelledByUser)
                    return
                }
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                guard let callbackURL else {
                    continuation.resume(throwing: GoogleOAuthError.invalidCallbackURL)
                    return
                }
                continuation.resume(returning: callbackURL)
            }
            session.presentationContextProvider = self
            session.prefersEphemeralWebBrowserSession = false
            self.activeSession = session
            if !session.start() {
                self.activeSession = nil
                continuation.resume(throwing: GoogleOAuthError.invalidCallbackURL)
            }
        }
    }

    private func exchangeCodeForTokens(
        code: String,
        codeVerifier: String,
        clientID: String,
        redirectURI: String
    ) async throws -> OAuthTokenBundle {
        var request = URLRequest(url: URL(string: Self.tokenEndpoint)!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")

        let params = [
            "client_id": clientID,
            "code": code,
            "code_verifier": codeVerifier,
            "grant_type": "authorization_code",
            "redirect_uri": redirectURI
        ]
        request.httpBody = Self.formURLEncode(params)

        let (data, response) = try await urlSession.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let msg = String(data: data, encoding: .utf8) ?? "HTTP error"
            throw GoogleOAuthError.tokenExchangeFailed(msg)
        }

        let decoded = try JSONDecoder().decode(TokenResponseDTO.self, from: data)
        return OAuthTokenBundle(
            accessToken: decoded.access_token,
            refreshToken: decoded.refresh_token,
            tokenType: decoded.token_type ?? "Bearer",
            expiresAt: Date().addingTimeInterval(TimeInterval(decoded.expires_in ?? 3600)),
            grantedEmail: nil,
            scope: decoded.scope
        )
    }

    private func fetchGrantedEmail(accessToken: String) async throws -> String? {
        var request = URLRequest(url: URL(string: Self.userInfoEndpoint)!)
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await urlSession.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            return nil
        }
        let dto = try JSONDecoder().decode(UserInfoDTO.self, from: data)
        return dto.email
    }

    private static func generateCodeVerifier() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return Data(bytes).base64URLEncodedString()
    }

    private static func codeChallenge(for verifier: String) -> String {
        let digest = SHA256.hash(data: Data(verifier.utf8))
        return Data(digest).base64URLEncodedString()
    }

    private static func formURLEncode(_ params: [String: String]) -> Data? {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        let encoded = params.map { key, value in
            let k = key.addingPercentEncoding(withAllowedCharacters: allowed) ?? key
            let v = value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
            return "\(k)=\(v)"
        }.joined(separator: "&")
        return encoded.data(using: .utf8)
    }

    private struct TokenResponseDTO: Decodable {
        let access_token: String
        let refresh_token: String?
        let expires_in: Int?
        let token_type: String?
        let scope: String?
    }

    private struct UserInfoDTO: Decodable {
        let email: String?
    }
}

private extension Data {
    func base64URLEncodedString() -> String {
        base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
