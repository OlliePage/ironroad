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

    public struct Constants: Sendable, Equatable {
        public var defaultFailedIngestRetryIntervalSeconds: Int
        public var minimumFailedIngestRetryIntervalSeconds: Int
        public var maximumFailedIngestRetryIntervalSeconds: Int

        public init(
            defaultFailedIngestRetryIntervalSeconds: Int = 300,
            minimumFailedIngestRetryIntervalSeconds: Int = 30,
            maximumFailedIngestRetryIntervalSeconds: Int = 86_400
        ) {
            self.defaultFailedIngestRetryIntervalSeconds =
                defaultFailedIngestRetryIntervalSeconds
            self.minimumFailedIngestRetryIntervalSeconds =
                minimumFailedIngestRetryIntervalSeconds
            self.maximumFailedIngestRetryIntervalSeconds =
                maximumFailedIngestRetryIntervalSeconds
        }

        public static let `default` = Constants()
    }

    /// Hevy API key. Server-side only; it never reaches the device.
    public let hevyAPIKey: String

    /// The exact authorization header value configured alongside the webhook
    /// URL at `hevy.com/settings?developer`, including any "Bearer " prefix.
    public let webhookSecret: String

    /// Configured body mass for bodyweight load resolution. Health data stays
    /// on-device; this single value is deliberately explicit at server boot.
    public let bodyMassKilograms: Double

    /// Separate credential for the app's read-only levels endpoint.
    public let readAPIKey: String

    /// SQLite file on the persistent Fly volume in production.
    public let databasePath: String

    /// Cadence for retrying work which failed after its webhook was already
    /// acknowledged. In-flight work is excluded from these periodic passes.
    public let failedIngestRetryIntervalSeconds: Int

    public let host: String
    public let port: Int
    public let webhookPath: String
    public let archiveDirectory: URL

    public init(
        hevyAPIKey: String,
        webhookSecret: String,
        bodyMassKilograms: Double,
        readAPIKey: String,
        databasePath: String,
        failedIngestRetryIntervalSeconds: Int,
        host: String,
        port: Int,
        webhookPath: String,
        archiveDirectory: URL
    ) {
        self.hevyAPIKey = hevyAPIKey
        self.webhookSecret = webhookSecret
        self.bodyMassKilograms = bodyMassKilograms
        self.readAPIKey = readAPIKey
        self.databasePath = databasePath
        self.failedIngestRetryIntervalSeconds = failedIngestRetryIntervalSeconds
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
        _ environment: [String: String] = ProcessInfo.processInfo.environment,
        constants: Constants = .default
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

        let bodyMassRaw = try required(
            "BODY_MASS_KG",
            "Bodyweight exercises are scored against it. Set your body mass in kilograms."
        )
        guard let bodyMass = Double(bodyMassRaw), bodyMass.isFinite, bodyMass > 0 else {
            throw ConfigurationError.invalid(
                variable: "BODY_MASS_KG",
                reason: "'\(bodyMassRaw)' is not a positive weight in kilograms"
            )
        }

        let readKey = try required(
            "READ_API_KEY",
            "The app sends it to read your levels. Use a long random value, different from the webhook secret."
        )
        guard readKey.count >= 32, Set(readKey).count >= 8 else {
            throw ConfigurationError.invalid(
                variable: "READ_API_KEY",
                reason: "must be a random value of at least 32 characters"
            )
        }
        guard readKey != secret else {
            throw ConfigurationError.invalid(
                variable: "READ_API_KEY",
                reason: "must be different from HEVY_WEBHOOK_SECRET"
            )
        }

        let databasePath = environment["DATABASE_PATH"] ?? "./fitnessxp.sqlite"
        guard !databasePath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ConfigurationError.invalid(variable: "DATABASE_PATH", reason: "must not be blank")
        }

        let retryIntervalRaw = environment["FAILED_INGEST_RETRY_INTERVAL_SECONDS"]
            ?? String(constants.defaultFailedIngestRetryIntervalSeconds)
        guard let retryInterval = Int(retryIntervalRaw),
              retryInterval >= constants.minimumFailedIngestRetryIntervalSeconds,
              retryInterval <= constants.maximumFailedIngestRetryIntervalSeconds
        else {
            throw ConfigurationError.invalid(
                variable: "FAILED_INGEST_RETRY_INTERVAL_SECONDS",
                reason: "must be a whole number from "
                    + "\(constants.minimumFailedIngestRetryIntervalSeconds) to "
                    + "\(constants.maximumFailedIngestRetryIntervalSeconds) seconds"
            )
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
            bodyMassKilograms: bodyMass,
            readAPIKey: readKey,
            databasePath: databasePath,
            failedIngestRetryIntervalSeconds: retryInterval,
            // 0.0.0.0 rather than localhost: inside a container, binding the
            // loopback makes the server unreachable from outside it.
            host: environment["HOST"] ?? "0.0.0.0",
            port: port,
            webhookPath: path,
            archiveDirectory: URL(fileURLWithPath: environment["WEBHOOK_ARCHIVE_DIR"] ?? "./webhook-archive")
        )
    }
}
