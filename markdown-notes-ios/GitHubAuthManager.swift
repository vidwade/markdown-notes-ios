import AuthenticationServices
import Foundation
import Security
#if canImport(UIKit)
import UIKit
#endif

struct GitHubProfile: Decodable, Identifiable {
    let id: Int
    let login: String
    let name: String?
    let avatarURL: URL?
    let htmlURL: URL?

    enum CodingKeys: String, CodingKey {
        case id
        case login
        case name
        case avatarURL = "avatar_url"
        case htmlURL = "html_url"
    }
}

enum GitHubAuthError: LocalizedError {
    case invalidCallbackURL
    case missingCode
    case missingState
    case stateMismatch
    case invalidRedirectScheme
    case tokenExchangeFailed
    case unexpectedStatus(code: Int)
    case unableToStartSession
    case descriptive(String)

    var errorDescription: String? {
        switch self {
        case .invalidCallbackURL:
            return "GitHub returned an unexpected callback URL."
        case .missingCode:
            return "GitHub did not provide an authorization code."
        case .missingState:
            return "The state parameter is missing from the callback."
        case .stateMismatch:
            return "The callback state does not match the original request."
        case .invalidRedirectScheme:
            return "The redirect URI needs a valid URL scheme that also exists in Info.plist."
        case .tokenExchangeFailed:
            return "GitHub rejected the authorization code exchange."
        case .unexpectedStatus(let code):
            return "GitHub responded with HTTP \(code)."
        case .unableToStartSession:
            return "Unable to start the OAuth session."
        case .descriptive(let message):
            return message
        }
    }
}

final class GitHubAuthManager {
    private let config: GitHubOAuthConfiguration
    private let sessionCoordinator: GitHubWebSessionCoordinator
    private let tokenStore: GitHubTokenStore
    private let urlSession: URLSession

    init(
        config: GitHubOAuthConfiguration,
        sessionCoordinator: GitHubWebSessionCoordinator = GitHubWebSessionCoordinator(),
        tokenStore: GitHubTokenStore = GitHubTokenStore(),
        urlSession: URLSession = .shared
    ) {
        self.config = config
        self.sessionCoordinator = sessionCoordinator
        self.tokenStore = tokenStore
        self.urlSession = urlSession
    }

    func restoreSession() async -> GitHubProfile? {
        guard let token = tokenStore.fetchToken() else {
            return nil
        }

        do {
            return try await fetchProfile(using: token)
        } catch {
            try? tokenStore.clearToken()
            return nil
        }
    }

    @MainActor
    func startSignInFlow() async throws -> GitHubProfile {
        guard let scheme = config.callbackScheme else {
            throw GitHubAuthError.invalidRedirectScheme
        }

        let state = UUID().uuidString
        let authorizeURL = try config.authorizationURL(state: state)
        let callbackURL = try await sessionCoordinator.authenticate(url: authorizeURL, callbackScheme: scheme)
        let callback = try GitHubOAuthCallback(url: callbackURL)

        guard callback.state == state else {
            throw GitHubAuthError.stateMismatch
        }

        let token = try await exchangeCodeForToken(code: callback.code)
        try tokenStore.store(token: token)
        return try await fetchProfile(using: token)
    }

    func signOut() {
        try? tokenStore.clearToken()
    }

    private func exchangeCodeForToken(code: String) async throws -> String {
        guard let url = URL(string: "https://github.com/login/oauth/access_token") else {
            throw GitHubAuthError.tokenExchangeFailed
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let payload = GitHubTokenRequest(
            clientID: config.clientID,
            clientSecret: config.clientSecret,
            code: code,
            redirectURI: config.redirectURI.absoluteString
        )

        request.httpBody = try JSONEncoder().encode(payload)

        let (data, response) = try await urlSession.data(for: request)

        guard
            let http = response as? HTTPURLResponse,
            (200 ..< 300).contains(http.statusCode)
        else {
            throw GitHubAuthError.tokenExchangeFailed
        }

        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase

        let tokenResponse = try decoder.decode(GitHubTokenResponse.self, from: data)

        guard !tokenResponse.accessToken.isEmpty else {
            throw GitHubAuthError.tokenExchangeFailed
        }

        return tokenResponse.accessToken
    }

    private func fetchProfile(using token: String) async throws -> GitHubProfile {
        guard let url = URL(string: "https://api.github.com/user") else {
            throw GitHubAuthError.descriptive("Unable to build GitHub user URL.")
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("token \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("markdown-notes-ios", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await urlSession.data(for: request)

        guard let http = response as? HTTPURLResponse else {
            throw GitHubAuthError.descriptive("GitHub did not return a response.")
        }

        guard (200 ..< 300).contains(http.statusCode) else {
            if http.statusCode == 401 {
                try? tokenStore.clearToken()
            }
            throw GitHubAuthError.unexpectedStatus(code: http.statusCode)
        }

        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase

        return try decoder.decode(GitHubProfile.self, from: data)
    }
}

private struct GitHubTokenRequest: Encodable {
    let clientID: String
    let clientSecret: String
    let code: String
    let redirectURI: String

    enum CodingKeys: String, CodingKey {
        case clientID = "client_id"
        case clientSecret = "client_secret"
        case code
        case redirectURI = "redirect_uri"
    }
}

private struct GitHubTokenResponse: Decodable {
    let accessToken: String
}

private struct GitHubOAuthCallback {
    let code: String
    let state: String

    init(url: URL) throws {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            throw GitHubAuthError.invalidCallbackURL
        }

        guard
            let code = components.queryItems?.first(where: { $0.name == "code" })?.value
        else {
            throw GitHubAuthError.missingCode
        }

        guard
            let state = components.queryItems?.first(where: { $0.name == "state" })?.value
        else {
            throw GitHubAuthError.missingState
        }

        self.code = code
        self.state = state
    }
}

final class GitHubWebSessionCoordinator: NSObject, ASWebAuthenticationPresentationContextProviding {
    private var session: ASWebAuthenticationSession?

    @MainActor
    func authenticate(url: URL, callbackScheme: String) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            let session = ASWebAuthenticationSession(url: url, callbackURLScheme: callbackScheme) { [weak self] callbackURL, error in
                self?.session = nil
                if let error = error {
                    continuation.resume(throwing: error)
                    return
                }

                guard let callbackURL = callbackURL else {
                    continuation.resume(throwing: GitHubAuthError.invalidCallbackURL)
                    return
                }

                continuation.resume(returning: callbackURL)
            }

            session.presentationContextProvider = self
            session.prefersEphemeralWebBrowserSession = true

            guard session.start() else {
                continuation.resume(throwing: GitHubAuthError.unableToStartSession)
                return
            }

            self.session = session
        }
    }

    @MainActor
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
#if canImport(UIKit)
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
            .first(where: { $0.isKeyWindow }) ?? ASPresentationAnchor()
#else
        ASPresentationAnchor()
#endif
    }
}

struct GitHubTokenStore {
    private let service = "com.vidwadeseram.markdown-notes-ios.auth"
    private let account = "github-oauth-token"

    func store(token: String) throws {
        let data = Data(token.utf8)

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]

        SecItemDelete(query as CFDictionary)

        let insert: [String: Any] = query.merging([
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]) { _, new in new }

        let status = SecItemAdd(insert as CFDictionary, nil)

        if status != errSecSuccess {
            throw GitHubAuthError.descriptive("Unable to store the GitHub token.")
        }
    }

    func fetchToken() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)

        guard status == errSecSuccess, let data = item as? Data else {
            return nil
        }

        return String(data: data, encoding: .utf8)
    }

    func clearToken() throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]

        let status = SecItemDelete(query as CFDictionary)

        if status != errSecSuccess && status != errSecItemNotFound {
            throw GitHubAuthError.descriptive("Unable to remove the GitHub token.")
        }
    }
}
