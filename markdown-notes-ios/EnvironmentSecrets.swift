import Foundation

enum EnvironmentSecretsError: LocalizedError {
    case missingValue(String)
    case invalidRedirectURI

    var errorDescription: String? {
        switch self {
        case .missingValue(let key):
            return "Missing \(key) in .env. Copy .env.example and fill in your GitHub app credentials."
        case .invalidRedirectURI:
            return "The GITHUB_REDIRECT_URI value is not a valid URL."
        }
    }
}

struct EnvironmentSecrets {
    private let values: [String: String]

    init(bundle: Bundle = .main, fileManager: FileManager = .default) {
        self.values = EnvironmentSecrets.load(bundle: bundle, fileManager: fileManager)
    }

    func configuration() -> Result<GitHubOAuthConfiguration, EnvironmentSecretsError> {
        guard let clientID = value(for: "GITHUB_CLIENT_ID")?.nonEmpty else {
            return .failure(.missingValue("GITHUB_CLIENT_ID"))
        }

        guard let clientSecret = value(for: "GITHUB_CLIENT_SECRET")?.nonEmpty else {
            return .failure(.missingValue("GITHUB_CLIENT_SECRET"))
        }

        guard
            let redirectString = value(for: "GITHUB_REDIRECT_URI")?.nonEmpty,
            let redirect = URL(string: redirectString)
        else {
            return .failure(.invalidRedirectURI)
        }

        let scope = value(for: "GITHUB_SCOPE")?.nonEmpty ?? "read:user"

        return .success(
            GitHubOAuthConfiguration(
                clientID: clientID,
                clientSecret: clientSecret,
                redirectURI: redirect,
                scope: scope
            )
        )
    }

    func value(for key: String) -> String? {
        if let envValue = ProcessInfo.processInfo.environment[key], !envValue.isEmpty {
            return envValue
        }
        return values[key]
    }

    private static func load(bundle: Bundle, fileManager: FileManager) -> [String: String] {
        if let bundled = bundle.url(forResource: ".env", withExtension: nil),
           let raw = try? String(contentsOf: bundled) {
            return Dictionary(uniqueKeysWithValues: DotEnvParser(raw: raw))
        }

        let path = fileManager.currentDirectoryPath + "/.env"
        if fileManager.fileExists(atPath: path),
           let raw = try? String(contentsOfFile: path) {
            return Dictionary(uniqueKeysWithValues: DotEnvParser(raw: raw))
        }

        return [:]
    }
}

private struct DotEnvParser: Sequence, IteratorProtocol {
    private let lines: [Substring]
    private var currentIndex = 0

    init(raw: String) {
        self.lines = raw.split(whereSeparator: \.isNewline)
    }

    mutating func next() -> (String, String)? {
        while currentIndex < lines.count {
            let line = lines[currentIndex]
            currentIndex += 1

            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, !trimmed.hasPrefix("#"), let separator = trimmed.firstIndex(of: "=") else {
                continue
            }

            let key = String(trimmed[..<separator]).trimmingCharacters(in: .whitespacesAndNewlines)
            let valueStart = trimmed.index(after: separator)
            let value = String(trimmed[valueStart...]).trimmingCharacters(in: .whitespacesAndNewlines)

            return (key, value)
        }
        return nil
    }
}

struct GitHubOAuthConfiguration {
    let clientID: String
    let clientSecret: String
    let redirectURI: URL
    let scope: String

    var callbackScheme: String? {
        redirectURI.scheme
    }

    func authorizationURL(state: String) throws -> URL {
        guard var components = URLComponents(string: "https://github.com/login/oauth/authorize") else {
            throw EnvironmentSecretsError.invalidRedirectURI
        }

        components.queryItems = [
            .init(name: "client_id", value: clientID),
            .init(name: "scope", value: scope),
            .init(name: "redirect_uri", value: redirectURI.absoluteString),
            .init(name: "state", value: state)
        ]

        guard let url = components.url else {
            throw EnvironmentSecretsError.invalidRedirectURI
        }

        return url
    }
}

private extension String {
    var nonEmpty: String? {
        isEmpty ? nil : self
    }
}
