import Foundation
import Hummingbird
import HummingbirdTLS
import IronroadPersistence
import IronroadQA
import IronroadServer
import Logging

/// Reads configuration, wires the receiver, runs it — the QA server's own
/// composition root, following the same steps and the same "fail loudly at
/// boot with a `sysexits` code" policy as
/// `Sources/ironroad-server/Entrypoint.swift`. It differs from production in
/// exactly the ways the rig requires: `QAClock` and `FixtureStash` stand in
/// for the wall clock and Hevy, `QADevRoutes` mounts the `/dev` routes on
/// top of the same `ServerComposition` production uses, and this file
/// terminates TLS itself, because the app refuses any endpoint that is not
/// `https://` and production's TLS is terminated by a proxy this rig has no
/// equivalent of.
///
/// This target's *declared* dependencies are `IronroadQA`, `IronroadServer`
/// and `IronroadPersistence` — never `HevyKit` directly — so nothing written
/// here today names `HevyClient`. That is narrower than "cannot", though:
/// `IronroadQA` itself depends on `HevyKit` for the `HevyWorkout` /
/// `HevyExerciseTemplate` payload types the fixture stash reads and writes,
/// and confirmed directly against this package (adding a bare
/// `import HevyKit` to this file and naming `HevyClient` under it compiles),
/// SwiftPM does not stop a file in this target from importing a module that
/// is merely transitively resolved into the build graph rather than a
/// declared dependency of this target. So the property that actually holds
/// is the one `QAServerConfiguration`'s own documentation states: this
/// configuration value carries no Hevy credential to construct a working
/// client with, whether or not the type is nameable. The enforced check is
/// mechanical, not structural:
/// `grep -rnE "HevyClient\(|api\.hevy\.com" Sources/IronroadQA
/// Sources/ironroad-qa-server` must keep finding nothing.
@main
struct Entrypoint {

    /// TLS tuning this file owns, named so the constant is declared once
    /// rather than inlined at the call site that reads it.
    /// `TLSConfiguration.makeServerConfiguration` defaults
    /// `minimumTLSVersion` to `.tlsv1`; Apple's ATS requires at least TLS 1.2
    /// of any endpoint the app will speak to, including this one, so the
    /// floor is raised explicitly.
    ///
    /// Expressed as a function that mutates a `TLSConfiguration` in place,
    /// rather than as a stored `TLSVersion` constant: `TLSVersion` is not
    /// part of `HummingbirdTLS`'s re-exported surface — only
    /// `NIOSSLCertificate`, `NIOSSLPrivateKey` and `TLSConfiguration` are
    /// (`HummingbirdTLS/Exports.swift`'s three `@_exported import` lines) —
    /// so no name exists in this file's scope to write `let _: TLSVersion`
    /// or `TLSVersion.tlsv12` with. `.tlsv12` alone still resolves, because
    /// Swift infers the enum's type from `TLSConfiguration.minimumTLSVersion`'s
    /// already-visible declared type rather than from a spelled-out type
    /// name — this is also why `NIOSSLSerializationFormats` and
    /// `NIOSSLCertificateSource`/`NIOSSLPrivateKeySource` are never named
    /// below despite being used the same way (`format: .pem`,
    /// `.certificate($0)`, `.privateKey(key)`).
    private enum QATLS {
        static func applyMinimumVersion(to configuration: inout TLSConfiguration) {
            configuration.minimumTLSVersion = .tlsv12
        }
    }

    static func main() async throws {
        let logger: Logger = {
            var logger = Logger(label: "ironroad-qa")
            logger.logLevel = ProcessInfo.processInfo.environment["LOG_LEVEL"]
                .flatMap { Logger.Level(rawValue: $0.lowercased()) } ?? .info
            return logger
        }()

        // Step 1: locate qa.env and merge it beneath the real environment.
        // A `QA_DATA_DIR` set *inside* qa.env is never consulted to find
        // qa.env itself — only a real environment variable can move where
        // this lookup happens — because `dataDirectoryPath` below is read
        // from `ProcessInfo`, not from anything `QAEnvironmentFile.load`
        // returns.
        //
        // The blank-value handling mirrors `QAServerConfiguration.fromEnvironment`'s
        // own guard exactly (trim, then treat an empty result as absent):
        // that guard exists because `QA_DATA_DIR=` in a shell, or an
        // unset-variable substitution, must not resolve to the current
        // working directory. Restating it here — rather than defaulting
        // naively with `??` — keeps this lookup and that guard agreeing on
        // which directory holds qa.env; a mismatch would make this step
        // silently fail to find a qa.env that genuinely exists.
        let dataDirectoryPath: String
        if let raw = ProcessInfo.processInfo.environment["QA_DATA_DIR"]?
            .trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty {
            dataDirectoryPath = raw
        } else {
            dataDirectoryPath = QAServerConfiguration.Defaults.default.dataDirectory
        }
        let dataDirectory = URL(fileURLWithPath: dataDirectoryPath, isDirectory: true)
        let environmentFile = dataDirectory.appendingPathComponent(
            QAServerConfiguration.Defaults.default.environmentFileName
        )
        let environment = try QAEnvironmentFile.load(
            from: environmentFile,
            into: ProcessInfo.processInfo.environment
        )

        // Step 2: read configuration.
        let configuration: QAServerConfiguration
        do {
            configuration = try QAServerConfiguration.fromEnvironment(environment)
        } catch {
            // Fail loudly, and at boot, exactly as production's own
            // `ServerConfiguration.fromEnvironment` failure does.
            logger.critical("Cannot start: \(error)")
            exit(78) // EX_CONFIG
        }

        // Step 3: create the data directory, then open the database.
        //
        // `databaseFileSizeBeforeOpen` is captured before `IronroadDatabase`
        // ever touches this path, because opening it creates an empty file
        // (and applies migrations) when none exists — checking size any
        // later could no longer tell "already had rows in it" apart from
        // "SQLite just created it". This feeds the clock-file warning below.
        let databaseFileSizeBeforeOpen = (try? FileManager.default.attributesOfItem(
            atPath: configuration.databasePath
        ))?[.size] as? Int ?? 0

        let database: IronroadDatabase
        do {
            try FileManager.default.createDirectory(
                at: configuration.dataDirectory,
                withIntermediateDirectories: true
            )
            database = try IronroadDatabase(path: configuration.databasePath)
        } catch {
            logger.critical("Cannot open the database at \(configuration.databasePath): \(error)")
            exit(74) // EX_IOERR
        }

        // Step 4: the QA clock and the fixture stash.
        //
        // `clockStateFileExistedBeforeInit` is captured before `QAClock`
        // creates the file, which it does immediately whenever none exists
        // (see `QAClock.init`'s own documentation) — the same ordering
        // reason `databaseFileSizeBeforeOpen` above is captured early.
        let clockStateFileExistedBeforeInit = FileManager.default.fileExists(
            atPath: configuration.clockStateFile.path
        )

        let clock: QAClock
        do {
            clock = try QAClock(stateFile: configuration.clockStateFile)
        } catch {
            logger.critical("Cannot read the clock state at \(configuration.clockStateFile.path): \(error)")
            exit(74) // EX_IOERR
        }

        // A missing clock.json resets the simulated offset to 0 with no
        // other signal that anything was lost — the database itself does
        // not record what offset the rows in it were written under. Both
        // files live in the same gitignored `qa/data` directory and are
        // normally lost together (for example by `rm -rf qa/data`), so
        // losing only one is the unusual case worth calling out: it means
        // the entire simulated span this database represents has just been
        // silently rewound to the wall clock. This is deliberately a
        // wiring-level check rather than something `QAClock` itself could
        // detect — `QAClock` has no notion of "the database", and putting
        // this warning inside it would require threading a persistence
        // concern into a type that has none today.
        if !clockStateFileExistedBeforeInit && databaseFileSizeBeforeOpen > 0 {
            logger.warning("Created a fresh clock state file beside a non-empty QA database", metadata: [
                "stateFile": .string(configuration.clockStateFile.path),
                "database": .string(configuration.databasePath),
                "databaseBytesBeforeOpen": .stringConvertible(databaseFileSizeBeforeOpen)
            ])
        }

        let stash = FixtureStash(directory: configuration.stashDirectory)

        // Step 5: the account and the shared policies.
        let currentUser = SingleOwnerUserResolver()
        let user = try currentUser.user(origin: .webhookDelivery)
        let energyXPDeadlinePolicy = WorkoutEnergyXPDeadlinePolicy(
            gracePeriodSeconds: TimeInterval(configuration.energyXPGracePeriodSeconds)
        )

        // One clock feeds both halves of the graph built below. Production
        // passes `now: Date.init` to `SQLiteStoreSet` and lets
        // `ServerComposition.build` default to `Date.init` too — the same
        // wall clock either way, so the duplication is latent there. Here
        // the two calls would otherwise read two different clocks (the
        // store set's rows timestamped by `QAClock`, everything
        // `ServerComposition` builds — the ingest archive, the Energy
        // timeout sweep — timestamped by the real wall clock instead), so
        // this value is hoisted once and passed to both call sites rather
        // than letting either default.
        let now = clock.now

        // Step 6: build the concrete store graph.
        //
        // `exerciseTemplateTimeToLive: 0` is load-bearing, not a tuning
        // choice: `SQLiteExerciseTemplateCache` is upsert-only against its
        // TTL, so without a zero TTL a re-PUT to
        // `/dev/hevy/exercise-templates` would answer 200 while the scorer
        // kept using the previous library for up to 24 simulated hours. An
        // earlier version of this wiring instead gave `QADevRoutes.mount` an
        // `invalidateTemplateCache` closure; that was withdrawn after review
        // found no public API on `SQLiteExerciseTemplateCache` could satisfy
        // it without reaching around the store with raw SQL, which this
        // rig's own sweep documentation forbids. See
        // `Sources/IronroadQA/QADevRoutes.swift`'s comment above the
        // exercise-template route, and `QATemplateCacheTTLTests`, which
        // fails if a zero TTL ever stops being read-through.
        let storeSet = SQLiteStoreSet(
            database: database,
            user: user,
            energyXPDeadlinePolicy: energyXPDeadlinePolicy,
            now: now,
            exerciseTemplateTimeToLive: 0,
            refreshExerciseTemplates: stash.refreshExerciseTemplates
        )

        let settings = ServerSettings(
            webhookSecret: configuration.webhookSecret,
            webhookPath: configuration.webhookPath,
            readAPIKey: configuration.readAPIKey,
            appWriteAPIKey: configuration.appWriteAPIKey,
            notificationWriteAPIKey: configuration.notificationWriteAPIKey,
            bodyMassKilograms: configuration.bodyMassKilograms(for: user),
            failedIngestRetryInterval: .seconds(configuration.failedIngestRetryIntervalSeconds),
            energyXPDeadlinePolicy: energyXPDeadlinePolicy,
            archiveDirectory: configuration.archiveDirectory
        )

        // Step 7: compose the server, exactly as production does — same
        // recovery-before-listening policy, same reason a recovery failure
        // exits rather than merely logging.
        let composition: ServerComposition
        do {
            composition = try await ServerComposition.build(
                stores: storeSet.stores,
                settings: settings,
                fetchWorkout: stash.fetchWorkout,
                currentUser: currentUser,
                now: now,
                logger: logger
            )
        } catch {
            logger.critical("Cannot recover interrupted workout ingests: \(error)")
            exit(74) // EX_IOERR
        }

        // Step 8: mount the `/dev` routes on top of production's router.
        // This is the only executable target that does: `ironroad-server`
        // does not depend on `IronroadQA` at all (see this file's own
        // top-of-file documentation), so it has no `QADevRoutes` to call and
        // no `/dev` route ever exists in that binary —
        // `ProductionRouterDevRoutesTests` is the test that pins this.
        QADevRoutes.mount(
            on: composition.router,
            clock: clock,
            stash: stash,
            ingestLedger: storeSet.ingestLedger,
            energyXPTimeouts: storeSet.workoutEnergyXP,
            sweepBatchLimit: energyXPDeadlinePolicy.scanBatchLimit,
            authenticator: WebhookAuthenticator(expectedHeader: configuration.webhookSecret),
            logger: logger
        )

        // Step 9: TLS. The app validates every endpoint's scheme and
        // refuses anything that is not `https://`, so this server
        // terminates TLS itself rather than sitting behind a proxy the way
        // production does.
        let chain = try NIOSSLCertificate.fromPEMFile(configuration.certificatePath)
        let key = try NIOSSLPrivateKey(file: configuration.privateKeyPath, format: .pem)
        var tlsConfiguration = TLSConfiguration.makeServerConfiguration(
            certificateChain: chain.map { .certificate($0) },
            privateKey: .privateKey(key)
        )
        QATLS.applyMinimumVersion(to: &tlsConfiguration)

        let application = Application(
            router: composition.router,
            server: try .tls(.http1(), tlsConfiguration: tlsConfiguration),
            configuration: .init(
                address: .hostname(configuration.host, port: configuration.port),
                serverName: "ironroad-qa"
            ),
            services: composition.services,
            logger: logger
        )

        let clockPayload = clock.current()
        logger.info("Listening", metadata: [
            "url": .string("https://localhost:\(configuration.port)"),
            "qaInstant": .string(ISO8601DateFormatter().string(from: clockPayload)),
            "offsetSeconds": .stringConvertible(clock.offsetSeconds),
            "dataDirectory": .string(configuration.dataDirectory.path)
        ])

        do {
            try await application.runService()
        } catch {
            // The retry service has stopped before `runService` returns or
            // throws, so no new producer can enqueue work while this drains.
            await composition.runner.drain()
            throw error
        }

        // `runService` returns once the server has stopped accepting
        // connections on SIGTERM. Draining avoids needless replay on the
        // next boot; the store's own startup recovery is the crash-safe
        // fallback — exactly production's reasoning.
        await composition.runner.drain()
        logger.info("Shut down cleanly")
    }
}
