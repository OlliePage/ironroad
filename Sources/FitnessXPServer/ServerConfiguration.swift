import Foundation

/// Everything the server needs, read from the environment.
///
/// Nothing here has a default that would let the server start in a state that
/// looks working but is not. A missing Hevy key or a missing webhook secret is
/// a hard failure at boot, because the alternative is a process that answers
/// 200 to every delivery and quietly scores nothing — which is precisely the
/// silent failure the spec forbids. You would notice a fortnight later, when
/// your levels had not moved.
public struct ServerConfiguration: Sendable, Equatable {

    /// Hevy API key. Server-side only; it never reaches the device.
    public let hevyAPIKey: String

    /// The exact authorization header value configured alongside the webhook
    /// URL at `hevy.com/settings?developer`, including any "Bearer " prefix.
    public let webhookSecret: String

    public let host: String
    public let port: Int
    public let webhookPath: String
    public let archiveDirectory: URL

    public init(
        hevyAPIKey: String,
        webhookSecret: String,
        host: String,
        port: Int,
        webhookPath: String,
        archiveDirectory: URL
    ) {
        self.hevyAPIKey = hevyAPIKey
        self.webhookSecret = webhookSecret
        self.host = host
        self.port = port
        self.webhookPath = webhookPath
        self.archiveDirectory = archiveDirectory
    }

    public enum ConfigurationError: Error, Equatable, CustomStringConvertible {
        case missing(variable: String, purpose: String)
        case invalid(variable: String, reason: String)
        case weakWebhookSecret(problems: [String])

        public var description: String {
            switch self {
            case .missing(let variable, let purpose):
                "\(variable) is not set. \(purpose)"
            case .invalid(let variable, let reason):
                "\(variable) is invalid: \(reason)"
            case .weakWebhookSecret(let problems):
                """
                The webhook shared secret is too weak to protect a public \
                endpoint: \(problems.joined(separator: " ")) Generate a long \
                random value, set it as the authorization header in Hevy's \
                developer settings, and set the same value here. To start \
                anyway — which is only reasonable locally — set \
                ALLOW_WEAK_WEBHOOK_SECRET=1.
                """
            }
        }
    }

    /// Read and validate. Throws rather than defaulting, so misconfiguration
    /// surfaces at boot instead of at the first workout.
    public static func fromEnvironment(
        _ environment: [String: String] = ProcessInfo.processInfo.environment
    ) throws -> ServerConfiguration {

        func required(_ key: String, _ purpose: String) throws -> String {
            guard let value = environment[key], !value.trimmingCharacters(in: .whitespaces).isEmpty else {
                throw ConfigurationError.missing(variable: key, purpose: purpose)
            }
            return value
        }

        let apiKey = try required(
            "HEVY_API_KEY",
            "Generate one at hevy.com/settings?developer (requires Hevy Pro) and set it as a deployment secret."
        )
        let secret = try required(
            "HEVY_WEBHOOK_SECRET",
            "This is the authorization header value you configured alongside the webhook URL in Hevy."
        )

        let problems = WebhookAuthenticator.validateSecretStrength(secret)
        let allowWeak = environment["ALLOW_WEAK_WEBHOOK_SECRET"] == "1"
        if !problems.isEmpty && !allowWeak {
            throw ConfigurationError.weakWebhookSecret(problems: problems)
        }

        // Fly.io sets PORT. Defaulting is safe here in a way it is not for the
        // secrets: a wrong port fails visibly and immediately.
        let port: Int
        if let raw = environment["PORT"] {
            guard let parsed = Int(raw), (1...65_535).contains(parsed) else {
                throw ConfigurationError.invalid(variable: "PORT", reason: "'\(raw)' is not a port number")
            }
            port = parsed
        } else {
            port = 8080
        }

        let path = environment["HEVY_WEBHOOK_PATH"] ?? "/webhooks/hevy"
        guard path.hasPrefix("/") else {
            throw ConfigurationError.invalid(variable: "HEVY_WEBHOOK_PATH", reason: "must start with '/'")
        }

        return ServerConfiguration(
            hevyAPIKey: apiKey,
            webhookSecret: secret,
            // 0.0.0.0 rather than localhost: inside a container, binding the
            // loopback makes the server unreachable from outside it.
            host: environment["HOST"] ?? "0.0.0.0",
            port: port,
            webhookPath: path,
            archiveDirectory: URL(fileURLWithPath: environment["WEBHOOK_ARCHIVE_DIR"] ?? "./webhook-archive")
        )
    }
}
