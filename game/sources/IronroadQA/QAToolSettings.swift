import Foundation

/// `ironroad-qa`'s own environment reading — the paths and addresses the CLI
/// needs before it can even attempt a command, as distinct from
/// `QAServerConfiguration`, which the QA *server* process reads.
///
/// Every path-shaped value here follows the same rule
/// `QAServerConfiguration.fromEnvironment` established for `QA_DATA_DIR`: a
/// variable that is *present but blank* (`FOO=` in a shell, or an unset
/// substitution) is not the same as a variable that is absent, and
/// `environment["FOO"] ?? default` cannot tell them apart — it only falls
/// back when the key is missing outright, so a blank value sails straight
/// through. For a plain string that is merely inconvenient; for
/// `dataDirectory`, `URL(fileURLWithPath: "")` resolves to the process's
/// current working directory, which `ironroad-qa reset` then deletes
/// wholesale. So every override below is read with `resolved(_:key:default:)`,
/// which treats a blank value exactly as it treats an absent one.
public struct QAToolSettings: Sendable, Equatable {

    /// Every constant `QAToolSettings` uses, so a caller can retune ports,
    /// paths and polling behaviour without editing this type.
    public struct Defaults: Sendable, Equatable {
        public var serverURL: String
        public var fixturesDirectory: String
        public var dataDirectory: String
        public var certificatePath: String
        public var webhookPath: String
        public var environmentFileName: String
        public var bundleID: String
        public var ingestPollInterval: TimeInterval
        public var ingestPollTimeout: TimeInterval

        public init(
            serverURL: String = "https://localhost:8443",
            fixturesDirectory: String = "tools/qa/fixtures",
            dataDirectory: String = "tools/qa/data",
            certificatePath: String = "tools/qa/certs/localhost.crt",
            webhookPath: String = "/webhooks/hevy",
            environmentFileName: String = "qa.env",
            bundleID: String = "uk.co.ollie.ironroad",
            ingestPollInterval: TimeInterval = 0.05,
            ingestPollTimeout: TimeInterval = 30
        ) {
            self.serverURL = serverURL
            self.fixturesDirectory = fixturesDirectory
            self.dataDirectory = dataDirectory
            self.certificatePath = certificatePath
            self.webhookPath = webhookPath
            self.environmentFileName = environmentFileName
            self.bundleID = bundleID
            self.ingestPollInterval = ingestPollInterval
            self.ingestPollTimeout = ingestPollTimeout
        }

        public static let `default` = Defaults()
    }

    /// QA_SERVER_URL
    public let serverURL: String
    /// QA_FIXTURES_DIR
    public let fixturesDirectory: URL
    /// QA_DATA_DIR
    public let dataDirectory: URL
    /// QA_TLS_CERTIFICATE
    public let certificatePath: String
    /// HEVY_WEBHOOK_PATH
    public let webhookPath: String
    public let bundleID: String
    public let ingestPollInterval: TimeInterval
    public let ingestPollTimeout: TimeInterval

    /// Not overridable from the environment — always `defaults.environmentFileName`
    /// — but kept so `environmentFile` can be derived rather than restated.
    private let environmentFileName: String

    private init(
        serverURL: String,
        fixturesDirectory: URL,
        dataDirectory: URL,
        certificatePath: String,
        webhookPath: String,
        bundleID: String,
        ingestPollInterval: TimeInterval,
        ingestPollTimeout: TimeInterval,
        environmentFileName: String
    ) {
        self.serverURL = serverURL
        self.fixturesDirectory = fixturesDirectory
        self.dataDirectory = dataDirectory
        self.certificatePath = certificatePath
        self.webhookPath = webhookPath
        self.bundleID = bundleID
        self.ingestPollInterval = ingestPollInterval
        self.ingestPollTimeout = ingestPollTimeout
        self.environmentFileName = environmentFileName
    }

    /// `<dataDirectory>/<environmentFileName>` — where `QAEnvironmentFile`
    /// reads and writes `qa.env`.
    public var environmentFile: URL {
        dataDirectory.appendingPathComponent(environmentFileName)
    }

    /// Reads `environment`, falling back to `defaults` for anything absent
    /// or blank. See the type's documentation for why blank is treated as
    /// absent.
    public static func fromEnvironment(
        _ environment: [String: String],
        defaults: Defaults = .default
    ) -> QAToolSettings {
        let serverURL = resolved(environment, key: "QA_SERVER_URL", default: defaults.serverURL)
        let fixturesDirectoryPath = resolved(
            environment,
            key: "QA_FIXTURES_DIR",
            default: defaults.fixturesDirectory
        )
        let dataDirectoryPath = resolved(
            environment,
            key: "QA_DATA_DIR",
            default: defaults.dataDirectory
        )
        let certificatePath = resolved(
            environment,
            key: "QA_TLS_CERTIFICATE",
            default: defaults.certificatePath
        )
        let webhookPath = resolved(environment, key: "HEVY_WEBHOOK_PATH", default: defaults.webhookPath)

        // `.standardizedFileURL` collapses `.`/`..` components lexically —
        // so a `QA_DATA_DIR` such as `<dir>/stash/..` resolves to the
        // single, self-contained `<dir>` up front, rather than carrying
        // `stash/..` inside `dataDirectory` itself. Without this,
        // `ironroad-qa reset` — the one caller that builds several sibling
        // paths from this same `dataDirectory` and deletes them one at a
        // time — silently stops resolving every path built after `stash` is
        // deleted, since `stash/..` can no longer be traversed once `stash`
        // itself no longer exists (Task 24 review, Important 6).
        //
        // This does not leave symlinks alone, though: for a path that
        // exists on disk, `.standardizedFileURL` also resolves Darwin's own
        // `/private` aliasing (confirmed by execution: a real directory
        // under `/private/tmp/…` standardizes to `/tmp/…`) — an earlier
        // version of this comment claimed the opposite, which round 2 of
        // this task's review disproved directly from the round 1 scratch
        // output. This is one of three sites `QA_DATA_DIR` becomes a `URL`
        // — `QAServerConfiguration.fromEnvironment` and
        // `ironroad-qa-server`'s own entrypoint apply the identical
        // transform, and must, for hazard 2's sake — not the only one.
        return QAToolSettings(
            serverURL: serverURL,
            fixturesDirectory: URL(fileURLWithPath: fixturesDirectoryPath, isDirectory: true),
            dataDirectory: URL(fileURLWithPath: dataDirectoryPath, isDirectory: true).standardizedFileURL,
            certificatePath: certificatePath,
            webhookPath: webhookPath,
            bundleID: defaults.bundleID,
            ingestPollInterval: defaults.ingestPollInterval,
            ingestPollTimeout: defaults.ingestPollTimeout,
            environmentFileName: defaults.environmentFileName
        )
    }

    /// `environment[key]`, trimmed, with `defaultValue` substituted when the
    /// key is absent **or** `QAText.isBlank` its value — the fix for the
    /// defect documented on the type: a naive `environment[key] ?? defaultValue`
    /// only falls back when the key is missing outright, not when it is
    /// present and blank.
    private static func resolved(
        _ environment: [String: String],
        key: String,
        default defaultValue: String
    ) -> String {
        guard let raw = environment[key], !QAText.isBlank(raw) else {
            return defaultValue
        }
        return raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
