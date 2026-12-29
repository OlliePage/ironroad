import Foundation
import IronroadCore
import IronroadServer

/// The QA server's own environment reading, layered over production's.
///
/// Ironroad's QA rig needs almost everything production validates — a
/// webhook secret, a read key, an app write key, a body mass, a port — but
/// must never gain a path to Hevy, and must never be reachable from outside
/// the machine it runs on. Restating production's credential
/// rules here (32 characters, 8 distinct, three-way distinctness, the port
/// range, the body-mass bound) would inline constants production already
/// keeps inline, and the two copies would drift the first time either one
/// changed. So `fromEnvironment` does not restate the rules; it builds a
/// *derived* environment and delegates validation to
/// `ServerConfiguration.fromEnvironment` itself:
///
/// - `HEVY_API_KEY` is overwritten with `defaults.absentHevyKeyPlaceholder`
///   before delegation, whether the caller supplied a real key, a blank one,
///   or none at all. The placeholder exists only so that production's
///   "a Hevy key is required" check has something non-blank to accept.
///   `fromEnvironment` reads `base.webhookSecret`, `base.readAPIKey` and so
///   on out of the delegated `ServerConfiguration`, but never `base.hevyAPIKey`
///   — no Hevy key from the environment, real or placeholder, is ever read
///   into the value this function returns, because `QAServerConfiguration`
///   declares no Hevy-key field to hold one. (This is narrower than "the QA
///   server cannot reach Hevy": `IronroadQA` depends on `HevyKit` for the
///   `HevyWorkout` / `HevyExerciseTemplate` payload types the fixture stash
///   reads and writes, and `HevyClient` is public, so nothing at the
///   type-checker level stops QA code from constructing one. What is true is
///   that this configuration value carries no credential to construct one
///   *with* — no code in this module does, or needs to, since the fixture
///   stash stands in for Hevy entirely.)
/// - `HEVY_KEY_ENCRYPTION_KEY_BASE64`, which seals players' own Hevy keys, is
///   taken out before delegation, so this server takes nobody's key.
/// - `HOST` is overwritten with `defaults.host` ("127.0.0.1") unless hosted
///   mode is deliberately switched on. A QA server holding a parallel game
///   ledger has no business answering on a LAN interface, so the default
///   remains loopback and no amount of `HOST=` in the environment changes it.
///   Setting `QA_HOSTED_BIND` to an address opts out, once, loudly, and is
///   meant for exactly one caller: the copy deployed behind a platform proxy
///   so it can be reached away from the desk
///   (`docs/superpowers/specs/2026-09-06-dev-server-design.md`). The
///   opt-out is a distinct variable rather than `HOST` itself precisely so
///   that a stray `HOST` in a shell, a Dockerfile or a launchd plist cannot
///   do it by accident.
/// - `PORT` is set to the caller's `PORT`, or `defaults.port` if unset — so a
///   bad `PORT` is still production's own `.invalid` rejection.
/// - `DATABASE_PATH` and `WEBHOOK_ARCHIVE_DIR` are set beneath the resolved
///   `dataDirectory` (from `QA_DATA_DIR`, defaulting to `defaults.dataDirectory`),
///   so every stateful path the QA server touches lives under one directory
///   that `qa reset` can delete wholesale.
///
/// Every other credential and range check — the webhook secret's strength,
/// the read and write keys' length and distinctness, the retry interval and
/// Energy grace-period bounds, body mass — runs unmodified inside
/// `ServerConfiguration.fromEnvironment`, and a rejection surfaces as
/// production's own `ServerConfiguration.ConfigurationError`, not a QA copy
/// of it. Only the TLS certificate and private-key paths are QA's own
/// concern (production runs behind a proxy that terminates TLS; the QA
/// server terminates it itself for a locally trusted `https://` origin), so
/// only they get a QA-specific error, `ConfigurationError.missingTLSFile`.
public struct QAServerConfiguration: Sendable, Equatable {

    /// Every constant `QAServerConfiguration` uses, so a caller can retune
    /// ports, paths, file names and the Hevy-key placeholder without editing
    /// this type.
    public struct Defaults: Sendable, Equatable {
        public var dataDirectory: String
        /// The address the server is forced to unless hosted mode is on.
        /// Still not an `init` parameter, and still not reachable through
        /// `HOST`: the only way past it is `QA_HOSTED_BIND`, read once in
        /// `derive` and named so it cannot be set by accident.
        public let host: String = "127.0.0.1"
        /// The environment variable that opts a single deployment out of
        /// loopback. Named here so the derivation and its tests read the
        /// same string.
        public static let hostedBindVariable = "QA_HOSTED_BIND"
        /// The environment variable that says a proxy in front of this
        /// server terminates TLS, so it should serve plain HTTP on its
        /// bound port instead of loading a certificate of its own.
        public static let proxyTerminatesTLSVariable = "QA_TLS_TERMINATED_BY_PROXY"

        /// Whether a proxy in front of this server terminates TLS. The
        /// derivation below and `ironroad-qa-server`'s entrypoint must agree
        /// on this exactly. If the entrypoint served plain HTTP while the
        /// derivation still insisted on a certificate file, a deployment
        /// behind a proxy could never boot at all; if they disagreed the
        /// other way it would serve plain HTTP while holding a certificate
        /// it never used. One reading, used by both.
        ///
        /// Off unless deliberately set, and `0` is not "on", so the desk
        /// case — which terminates TLS itself — is untouched.
        public static func proxyTerminatesTLS(in environment: [String: String]) -> Bool {
            guard let raw = environment[proxyTerminatesTLSVariable]?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            else { return false }
            return !raw.isEmpty && raw != "0"
        }

        public var port: Int
        public var certificatePath: String
        public var privateKeyPath: String
        public var databaseFileName: String
        public var clockFileName: String
        public var stashDirectoryName: String
        public var archiveDirectoryName: String
        public var environmentFileName: String
        /// Written by the server at boot (its own process ID and the port
        /// it actually bound) and removed on a clean shutdown. `ironroad-qa
        /// reset` no longer trusts this alone to decide whether a server is
        /// still running — `QADatabaseLock` is the authoritative gate
        /// (Task 24 review, Critical 1, round 3) — but it still reads this
        /// file both for a nicer refusal message and, since a later fix
        /// round, as a cheap early refusal when it unambiguously names a
        /// live process. See `QAServerLiveness`'s own documentation for the
        /// two rounds this went through before `QADatabaseLock` replaced it
        /// as the authority.
        public var pidFileName: String
        /// Substituted for HEVY_API_KEY before delegating validation. Not a
        /// secret and not a key; the QA server has nothing to use it with.
        public var absentHevyKeyPlaceholder: String

        public init(
            dataDirectory: String = "tools/qa/data",
            port: Int = 8_443,
            certificatePath: String = "tools/qa/certs/localhost.crt",
            privateKeyPath: String = "tools/qa/certs/localhost.key",
            databaseFileName: String = "qa.sqlite",
            clockFileName: String = "clock.json",
            stashDirectoryName: String = "stash",
            archiveDirectoryName: String = "webhook-archive",
            environmentFileName: String = "qa.env",
            pidFileName: String = "server.pid",
            absentHevyKeyPlaceholder: String = "ironroad-qa-server-never-speaks-to-hevy"
        ) {
            self.dataDirectory = dataDirectory
            self.port = port
            self.certificatePath = certificatePath
            self.privateKeyPath = privateKeyPath
            self.databaseFileName = databaseFileName
            self.clockFileName = clockFileName
            self.stashDirectoryName = stashDirectoryName
            self.archiveDirectoryName = archiveDirectoryName
            self.environmentFileName = environmentFileName
            self.pidFileName = pidFileName
            self.absentHevyKeyPlaceholder = absentHevyKeyPlaceholder
        }

        public static let `default` = Defaults()
    }

    /// Why a `QAServerConfiguration` operation could not be carried out.
    /// Every other rejection is production's own `ServerConfiguration.ConfigurationError`,
    /// thrown unmodified by delegation.
    public enum ConfigurationError: Error, Equatable, CustomStringConvertible {
        /// `variable` names `path`, which does not exist on disk.
        case missingTLSFile(variable: String, path: String)

        public var description: String {
            switch self {
            case let .missingTLSFile(variable, path):
                return "\(variable) names \(path), which does not exist. "
                    + "Run ./tools/scripts/make-qa-certificate.sh."
            }
        }
    }

    public let webhookSecret: String
    public let readAPIKey: String?
    public let appWriteAPIKey: String?
    /// A real credential, not a placeholder. Unlike `HEVY_API_KEY` — which is
    /// faked precisely so the QA server can never reach Hevy — this one gates
    /// notification receipt and device-registration routes the rig will want
    /// to exercise, so QA holds a genuine value of its own.
    public let notificationWriteAPIKey: String?
    /// Production's own `ownersReadKey`, `signIn` and `publicURL`. Sign-in is
    /// off here too unless a setting turns it on.
    public let ownersReadKey: String?
    public let signIn: SignInMode
    /// `WATCH_KEYS_ENABLED`, on here too unless it says otherwise.
    public let watchKeysEnabled: Bool
    public let publicURL: String?
    /// `POST /content` (Task 7). Optional, exactly as production's own is:
    /// `nil` when the operator has not set one, so a QA server can boot
    /// without it and serve the route as `content_publishing_unavailable`.
    public let contentPublishAPIKey: String?
    /// Optional, as production's own is: without it nothing opens
    /// `GET /operator/summary`.
    public let operatorAPIKey: String?
    public let bodyMassKilograms: Double
    public let failedIngestRetryIntervalSeconds: Int
    public let workoutImportIntervalSeconds: Int
    public let energyXPGracePeriodSeconds: Int
    public let energyChecksEnabled: Bool
    public let energyCheckIntervalSeconds: Int
    public let workoutXPFinalizationPolicy: WorkoutXPFinalizationPolicy
    public let decayDigestEnabled: Bool
    /// Unlike every other flag here, this one's *default* is QA's own
    /// choice, not production's, set in `derived` before delegation — see
    /// `fromEnvironment`'s comment at that assignment.
    public let diariesEnabled: Bool
    /// On by default here as well, so that a report about the forecast can be replayed.
    public let xpForecastEnabled: Bool
    /// Lifting is on by default here, so that it can be tried before a player has it.
    public let trainParts: Set<TrainPart>
    public let liftingVisitorsEnabled: Bool
    /// Roadwarden arrivals and proof completion require explicit server opt-in.
    /// The phone capability gate still applies independently.
    public let roadwardenEnabled: Bool
    /// The Floating Llama, the Stoker and the Willow: off, as in production.
    public let healthVisitorsEnabled: Bool
    /// Ingredient drops, mixing and drinking: off until asked for, as in production.
    public let mixingEnabled: Bool
    /// The next region after a beaten boss: off until asked for, as in production.
    public let regionTiersEnabled: Bool
    /// What the shop stocks and charges, and whether it trades: shut until asked for, as in production.
    public let shopRules: ShopRules
    public let shopOpen: Bool
    /// Defaults on here as well: `ScoringVersion.current` carries activity
    /// rules, and `ServerComposition.build` refuses to boot when they are
    /// ahead of this flag.
    public let activityScoringEnabled: Bool
    /// Production's own `IRONROAD_SCORING_VERSION`, 7 unless it says 8, so the
    /// next version can be rehearsed here before production is switched to it.
    public let scoringVersion: ScoringVersion
    /// The outfits production would run with; `IRONROAD_GEAR_ENGINE` as there.
    public let outfits: OutfitLadder?
    public let host: String
    public let port: Int
    public let webhookPath: String
    public let dataDirectory: URL
    public let certificatePath: String
    public let privateKeyPath: String

    /// File and directory names beneath `dataDirectory`, kept so the
    /// computed paths below can be derived without restating them.
    private let defaults: Defaults

    private init(
        webhookSecret: String,
        readAPIKey: String?,
        appWriteAPIKey: String?,
        notificationWriteAPIKey: String?,
        ownersReadKey: String?,
        signIn: SignInMode,
        watchKeysEnabled: Bool,
        publicURL: String?,
        contentPublishAPIKey: String?,
        operatorAPIKey: String?,
        bodyMassKilograms: Double,
        failedIngestRetryIntervalSeconds: Int,
        workoutImportIntervalSeconds: Int,
        energyXPGracePeriodSeconds: Int,
        workoutXPFinalizationPolicy: WorkoutXPFinalizationPolicy,
        energyChecksEnabled: Bool = true,
        energyCheckIntervalSeconds: Int = 300,
        decayDigestEnabled: Bool = false,
        diariesEnabled: Bool = false,
        xpForecastEnabled: Bool = false,
        trainParts: Set<TrainPart> = [],
        liftingVisitorsEnabled: Bool = false,
        roadwardenEnabled: Bool = false,
        healthVisitorsEnabled: Bool = false,
        mixingEnabled: Bool = false,
        regionTiersEnabled: Bool = false,
        shopRules: ShopRules,
        shopOpen: Bool,
        activityScoringEnabled: Bool = false,
        scoringVersion: ScoringVersion = .current,
        outfits: OutfitLadder? = nil,
        host: String,
        port: Int,
        webhookPath: String,
        dataDirectory: URL,
        certificatePath: String,
        privateKeyPath: String,
        defaults: Defaults
    ) {
        self.webhookSecret = webhookSecret
        self.readAPIKey = readAPIKey
        self.appWriteAPIKey = appWriteAPIKey
        self.notificationWriteAPIKey = notificationWriteAPIKey
        self.ownersReadKey = ownersReadKey
        self.signIn = signIn
        self.watchKeysEnabled = watchKeysEnabled
        self.publicURL = publicURL
        self.contentPublishAPIKey = contentPublishAPIKey
        self.operatorAPIKey = operatorAPIKey
        self.bodyMassKilograms = bodyMassKilograms
        self.failedIngestRetryIntervalSeconds = failedIngestRetryIntervalSeconds
        self.workoutImportIntervalSeconds = workoutImportIntervalSeconds
        self.energyXPGracePeriodSeconds = energyXPGracePeriodSeconds
        self.workoutXPFinalizationPolicy = workoutXPFinalizationPolicy
        self.energyChecksEnabled = energyChecksEnabled
        self.energyCheckIntervalSeconds = energyCheckIntervalSeconds
        self.decayDigestEnabled = decayDigestEnabled
        self.diariesEnabled = diariesEnabled
        self.xpForecastEnabled = xpForecastEnabled
        self.trainParts = trainParts
        self.liftingVisitorsEnabled = liftingVisitorsEnabled
        self.roadwardenEnabled = roadwardenEnabled
        self.healthVisitorsEnabled = healthVisitorsEnabled
        self.mixingEnabled = mixingEnabled
        self.regionTiersEnabled = regionTiersEnabled
        self.shopRules = shopRules
        self.shopOpen = shopOpen
        self.activityScoringEnabled = activityScoringEnabled
        self.scoringVersion = scoringVersion
        self.outfits = outfits
        self.host = host
        self.port = port
        self.webhookPath = webhookPath
        self.dataDirectory = dataDirectory
        self.certificatePath = certificatePath
        self.privateKeyPath = privateKeyPath
        self.defaults = defaults
    }

    /// `<dataDirectory>/<defaults.databaseFileName>`.
    public var databasePath: String {
        dataDirectory.appendingPathComponent(defaults.databaseFileName).path
    }

    public var clockStateFile: URL {
        dataDirectory.appendingPathComponent(defaults.clockFileName)
    }

    /// `<dataDirectory>/<defaults.pidFileName>` — where the server writes
    /// its own `QAServerPidFile` at boot. `reset` reads this alongside, not
    /// instead of, probing a configured address (`QAServerClient.probeHealth`)
    /// and consulting `QADatabaseLock`; see `QAServerLiveness`'s own
    /// documentation for what this file is actually used for now.
    public var pidFile: URL {
        dataDirectory.appendingPathComponent(defaults.pidFileName)
    }

    public var stashDirectory: URL {
        dataDirectory.appendingPathComponent(defaults.stashDirectoryName, isDirectory: true)
    }

    public var archiveDirectory: URL {
        dataDirectory.appendingPathComponent(defaults.archiveDirectoryName, isDirectory: true)
    }

    public var environmentFile: URL {
        dataDirectory.appendingPathComponent(defaults.environmentFileName)
    }

    /// As `ServerConfiguration.bodyMassKilograms(for:)`.
    public func bodyMassKilograms(for user: UserID) -> Double? {
        user == .owner ? bodyMassKilograms : nil
    }

    /// The `ServerSettings` `ironroad-qa-server` composes with. Built here,
    /// not in the entrypoint, so `QAServerConfigurationTests.activityScoringGate`
    /// can check the exact value the server boots with against
    /// `ServerSettings.validateActivityScoringGate`, the rule
    /// `ServerComposition.build` applies. The entrypoint once built this by
    /// hand, dropped `activityScoringEnabled`, and could not start on master.
    public func serverSettings(
        for user: UserID,
        energyXPDeadlinePolicy: WorkoutEnergyXPDeadlinePolicy
    ) -> ServerSettings {
        ServerSettings(
            webhookSecret: webhookSecret,
            webhookPath: webhookPath,
            readAPIKey: readAPIKey,
            appWriteAPIKey: appWriteAPIKey,
            notificationWriteAPIKey: notificationWriteAPIKey,
            contentPublishAPIKey: contentPublishAPIKey,
            operatorAPIKey: operatorAPIKey,
            signIn: signIn,
            watchKeysEnabled: watchKeysEnabled,
            publicURL: publicURL,
            bodyMassKilograms: bodyMassKilograms,
            failedIngestRetryInterval: .seconds(failedIngestRetryIntervalSeconds),
            energyXPDeadlinePolicy: energyXPDeadlinePolicy,
            workoutXPFinalizationPolicy: workoutXPFinalizationPolicy,
            energyChecksEnabled: energyChecksEnabled,
            energyCheckIntervalSeconds: energyCheckIntervalSeconds,
            archiveDirectory: archiveDirectory,
            workoutImportIntervalSeconds: workoutImportIntervalSeconds,
            activityScoringEnabled: activityScoringEnabled,
            scoringVersion: scoringVersion
        )
    }

    /// Reads and validates the QA server's environment by delegating every
    /// credential and range check to `ServerConfiguration.fromEnvironment`,
    /// then checking the two paths that are QA's own concern. See the type's
    /// documentation for the full derivation.
    public static func fromEnvironment(
        _ environment: [String: String] = ProcessInfo.processInfo.environment,
        defaults: Defaults = .default,
        fileExists: @Sendable (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }
    ) throws -> QAServerConfiguration {

        // A present-but-blank QA_DATA_DIR ("" from `QA_DATA_DIR=` in a shell
        // or an unset-variable substitution, or "   ") must not defeat the
        // default the way `?? defaults.dataDirectory` alone would let it:
        // that operator only fires when the key is absent, and
        // `URL(fileURLWithPath: "")` resolves to the process's current
        // working directory — which `qa reset` then deletes wholesale.
        let dataDirectoryPath: String
        if let raw = environment["QA_DATA_DIR"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !raw.isEmpty {
            dataDirectoryPath = raw
        } else {
            dataDirectoryPath = defaults.dataDirectory
        }
        // `.standardizedFileURL` collapses `.`/`..` lexically — and, for a
        // path that exists on disk, ALSO resolves Darwin's own `/private`
        // aliasing (`/private/tmp/x` standardizes to `/tmp/x`), confirmed by
        // execution against a real directory (Task 24 review round 2): an
        // earlier version of this comment claimed no symlink was ever
        // resolved here, which is false for that specific, common case.
        // This is one of three sites that apply the identical transform to
        // `QA_DATA_DIR` — `QAToolSettings.fromEnvironment` and
        // `ironroad-qa-server`'s own entrypoint are the other two — and all
        // three must agree here, not merely on the trimmed string above, or
        // a `..`-containing `QA_DATA_DIR` could resolve to the same real
        // directory on disk while still disagreeing in its own `.path`
        // string, which is the kind of drift hazard 2 exists to rule out
        // (Task 24 review, Important 6).
        let dataDirectory = URL(fileURLWithPath: dataDirectoryPath, isDirectory: true).standardizedFileURL

        var derived = environment
        derived["HEVY_API_KEY"] = defaults.absentHevyKeyPlaceholder
        // The stash stands in for Hevy, so there always is one.
        derived["IRONROAD_HEVY"] = nil
        // Nor may it ever hold a player's own key, so what seals them is not
        // even looked at, and `/hevy/connection` says that it takes none.
        derived["HEVY_KEY_ENCRYPTION_KEY_BASE64"] = nil
        // Fixture tests opt into periodic discovery deliberately, or trigger
        // /dev/sync after staging a complete source. Production defaults to 5m.
        derived["IRONROAD_IMPORT_INTERVAL_SECONDS"] = environment["IRONROAD_IMPORT_INTERVAL_SECONDS"] ?? "0"
        // Loopback unless this one variable says otherwise. `HOST` itself is
        // still overwritten, so the opt-out cannot happen by accident.
        let hostedBind = environment[Defaults.hostedBindVariable]?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        derived["HOST"] = (hostedBind?.isEmpty == false) ? hostedBind! : defaults.host
        derived["PORT"] = environment["PORT"] ?? String(defaults.port)
        derived["DATABASE_PATH"] = dataDirectory
            .appendingPathComponent(defaults.databaseFileName)
            .path
        derived["WEBHOOK_ARCHIVE_DIR"] = dataDirectory
            .appendingPathComponent(defaults.archiveDirectoryName, isDirectory: true)
            .path
        // Diaries default ON here, unlike most flags delegated below: the
        // rig is the one place a permanent completion is safe to tick. So
        // does the forecast, which only reads.
        // Only the *default* changes — an explicit value, valid or not,
        // still reaches production's own parser unmodified, so an operator
        // typo is rejected exactly as it would be in production.
        derived["DIARIES_ENABLED"] = environment["DIARIES_ENABLED"] ?? "true"
        derived["IRONROAD_XP_FORECAST"] = environment["IRONROAD_XP_FORECAST"] ?? "true"
        derived["IRONROAD_TRAIN_PARTS"] = environment["IRONROAD_TRAIN_PARTS"] ?? "lift,run,watch,watchRun,machines,stretch"
        // Activity scoring defaults ON for a different reason: the current
        // scoring version carries activity rules, so with the flag off the
        // server refuses to boot at all.
        derived["ACTIVITY_SCORING_ENABLED"] = environment["ACTIVITY_SCORING_ENABLED"] ?? "true"

        // Every credential, range and format rule below is production's own
        // code, reached unmodified. A rejection is production's own
        // `ServerConfiguration.ConfigurationError`, propagated as-is.
        //
        // The one rule left out keeps friends away from shared keys that open
        // a real record. The players here are made up, and the tools that
        // drive this server use those keys.
        let base = try ServerConfiguration.fromEnvironment(derived, allowsFriendsBesideSharedKeys: true)

        let certificatePath = environment["QA_TLS_CERTIFICATE"] ?? defaults.certificatePath
        let privateKeyPath = environment["QA_TLS_PRIVATE_KEY"] ?? defaults.privateKeyPath

        // Behind a proxy that terminates TLS there is no certificate to
        // load, so demanding one would refuse to boot a correctly
        // configured deployment. The paths are still carried, and are
        // simply never read. Everything else above — every credential,
        // range and format rule — has already run, so this weakens nothing
        // but the requirement that two unused files exist.
        if !Defaults.proxyTerminatesTLS(in: environment) {
            guard fileExists(certificatePath) else {
                throw ConfigurationError.missingTLSFile(
                    variable: "QA_TLS_CERTIFICATE",
                    path: certificatePath
                )
            }
            guard fileExists(privateKeyPath) else {
                throw ConfigurationError.missingTLSFile(
                    variable: "QA_TLS_PRIVATE_KEY",
                    path: privateKeyPath
                )
            }
        }

        return QAServerConfiguration(
            webhookSecret: base.webhookSecret,
            readAPIKey: base.readAPIKey,
            appWriteAPIKey: base.appWriteAPIKey,
            notificationWriteAPIKey: base.notificationWriteAPIKey,
            ownersReadKey: base.ownersReadKey,
            signIn: base.signIn,
            watchKeysEnabled: base.watchKeysEnabled,
            publicURL: base.publicURL,
            contentPublishAPIKey: base.contentPublishAPIKey,
            operatorAPIKey: base.operatorAPIKey,
            bodyMassKilograms: base.bodyMassKilograms,
            failedIngestRetryIntervalSeconds: base.failedIngestRetryIntervalSeconds,
            workoutImportIntervalSeconds: base.workoutImportIntervalSeconds,
            energyXPGracePeriodSeconds: base.energyXPGracePeriodSeconds,
            workoutXPFinalizationPolicy: base.workoutXPFinalizationPolicy,
            energyChecksEnabled: base.energyChecksEnabled,
            energyCheckIntervalSeconds: base.energyCheckIntervalSeconds,
            decayDigestEnabled: base.decayDigestEnabled,
            diariesEnabled: base.diariesEnabled,
            xpForecastEnabled: base.xpForecastEnabled,
            trainParts: base.trainParts,
            liftingVisitorsEnabled: base.liftingVisitorsEnabled,
            roadwardenEnabled: base.roadwardenEnabled,
            healthVisitorsEnabled: base.healthVisitorsEnabled,
            mixingEnabled: base.mixingEnabled,
            regionTiersEnabled: base.regionTiersEnabled,
            shopRules: base.shopRules,
            shopOpen: base.shopOpen,
            activityScoringEnabled: base.activityScoringEnabled,
            scoringVersion: base.scoringVersion,
            outfits: base.outfits,
            host: base.host,
            port: base.port,
            webhookPath: base.webhookPath,
            dataDirectory: dataDirectory,
            certificatePath: certificatePath,
            privateKeyPath: privateKeyPath,
            defaults: defaults
        )
    }
}
