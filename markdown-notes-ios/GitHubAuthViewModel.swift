import Combine
import Foundation

@MainActor
final class GitHubAuthViewModel: ObservableObject {
    enum Phase: Equatable {
        case loading
        case missingConfiguration(String)
        case ready
        case signingIn
        case connected
        case error(String)
    }

    @Published private(set) var phase: Phase = .loading
    @Published private(set) var profile: GitHubProfile?
    @Published private(set) var detailMessage: String?

    var canStartSignIn: Bool {
        switch phase {
        case .loading, .signingIn, .missingConfiguration:
            return false
        default:
            return manager != nil
        }
    }

    var actionTitle: String {
        switch phase {
        case .signingIn:
            return "Signing in..."
        case .connected:
            return "Reconnect GitHub"
        default:
            return "Sign in with GitHub"
        }
    }

    private let secretsProvider: EnvironmentSecrets
    private var manager: GitHubAuthManager?
    private var hasBootstrapped = false

    init(secretsProvider: EnvironmentSecrets = EnvironmentSecrets()) {
        self.secretsProvider = secretsProvider
    }

    func bootstrap() async {
        guard !hasBootstrapped else { return }
        hasBootstrapped = true
        await loadConfiguration()
    }

    func signIn() {
        guard let manager else {
            phase = .missingConfiguration("Add your GitHub credentials to .env before signing in.")
            return
        }

        phase = .signingIn
        detailMessage = "Authorizing with GitHub…"

        Task { @MainActor [weak self] in
            guard let self else { return }

            do {
                let user = try await manager.startSignInFlow()
                self.profile = user
                self.phase = .connected
                self.detailMessage = "GitHub access token stored securely in Keychain."
            } catch {
                self.phase = .error(error.localizedDescription)
                self.detailMessage = nil
            }
        }
    }

    func signOut() {
        manager?.signOut()
        profile = nil
        phase = .ready
        detailMessage = "Signed out locally."
    }

    func refreshConfiguration() async {
        await loadConfiguration()
    }

    private func loadConfiguration() async {
        phase = .loading
        detailMessage = nil

        switch secretsProvider.configuration() {
        case .success(let config):
            manager = GitHubAuthManager(config: config)
            await restoreSession()

        case .failure(let error):
            manager = nil
            profile = nil
            phase = .missingConfiguration(error.localizedDescription)
        }
    }

    private func restoreSession() async {
        guard let manager else {
            phase = .missingConfiguration("GitHub configuration missing.")
            return
        }

        if let existing = await manager.restoreSession() {
            profile = existing
            phase = .connected
            detailMessage = "Session loaded from secure storage."
        } else {
            profile = nil
            phase = .ready
        }
    }
}
