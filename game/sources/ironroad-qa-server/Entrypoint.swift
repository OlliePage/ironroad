import AppleSignInKit
import Foundation
import Hummingbird
import HummingbirdTLS
import IronroadPersistence
import IronroadQA
import IronroadServer
import Logging

/// Reads configuration, wires the receiver, runs it — the QA server's own
/// composition root. Every fallible step below — reading qa.env, reading
/// configuration, opening the database, reading the clock state, composing
/// the server, loading the TLS certificate and key, and binding the
/// listener — is caught here and reported through the logger with a
/// `sysexits` code (78 `EX_CONFIG` for a configuration-shaped failure, 74
/// `EX_IOERR` for an I/O one) rather than left to surface as an uncaught
/// `Fatal error` with neither a timestamp nor a label. Two calls are left
/// uncaught, both `throws` only by protocol or API shape and confirmed not
/// to actually throw in this configuration: `currentUser.user(origin:)`
/// (`SingleOwnerUserResolver`'s body is an unconditional `.owner`, and
/// production's own entrypoint leaves this identical call uncaught for the
/// same reason) and `Application`'s own `server: try .tls(...)` argument
/// below (see the comment at that call site for why).
///
/// It differs from production in exactly the ways the rig requires:
/// `QAClock` and `FixtureStash` stand in for the wall clock and Hevy,
/// `QADevRoutes` mounts the `/dev` routes on top of the same
/// `ServerComposition` production uses, and this file terminates TLS
/// itself, because the app refuses any endpoint that is not `https://` and
/// production's TLS is terminated by a proxy this rig has no equivalent of.
///
/// This target's *declared* dependencies are `IronroadQA`, `IronroadServer`,
/// `IronroadPersistence` and `AppleSignInKit`, whose one address is Apple's —
/// never `HevyKit` directly — so nothing written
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
/// `grep -rnE "HevyClient\(|api\.hevyapp\.com" game/sources/IronroadQA
/// game/sources/ironroad-qa-server` must keep finding nothing.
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
        // `.standardizedFileURL` collapses `.`/`..` lexically, matching
        // `QAToolSettings.fromEnvironment`'s and `QAServerConfiguration.fromEnvironment`'s
        // own identical fix (Task 24 review, Important 6) — this file's own
        // `dataDirectory` is used only to locate `qa.env`, but keeping all
        // three resolutions of `QA_DATA_DIR` in lexical agreement is what
        // makes hazard 2 (the rig silently splitting across two directories)
        // structurally impossible rather than merely usually avoided.
        let dataDirectory = URL(fileURLWithPath: dataDirectoryPath, isDirectory: true).standardizedFileURL
        runAccountCommand(in: dataDirectory)
        let environmentFile = dataDirectory.appendingPathComponent(
            QAServerConfiguration.Defaults.default.environmentFileName
        )
        var environment: [String: String]
        do {
            environment = try QAEnvironmentFile.load(
                from: environmentFile,
                into: ProcessInfo.processInfo.environment
            )
        } catch {
            // A malformed qa.env is the single most likely error this
            // executable will ever see — this file's own documentation
            // tells the operator to hand-edit it. `QAEnvironmentFile`
            // already produces a precise, line-numbered message; deliver it
            // through the logger with a `sysexits` code rather than letting
            // it surface as an uncaught fatal error with neither.
            logger.critical("Cannot read the QA environment file at \(environmentFile.path): \(error)")
            exit(78) // EX_CONFIG
        }

        // `QA_DATA_DIR` inside qa.env must never take effect: `dataDirectoryPath`
        // above is already the value used to find qa.env in the first place
        // (read from the real environment only, never from the file), and
        // `QAServerConfiguration.fromEnvironment` below resolves `QA_DATA_DIR`
        // again from this merged environment. Without this line, a stray
        // `QA_DATA_DIR=/elsewhere` inside qa.env would leave qa.env read from
        // `tools/qa/data` while the database, clock, stash and archive all move to
        // `/elsewhere` — two directories silently in play for one server, and
        // `qa reset` deletes one of them wholesale. Overwriting the merged
        // value with the one already used to locate qa.env makes the two
        // resolutions structurally unable to disagree.
        environment["QA_DATA_DIR"] = dataDirectoryPath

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

        // Same shared check production's entrypoint calls.
        ServerConfiguration.warnIfDiaryTimeZoneInvalid(diariesEnabled: configuration.diariesEnabled, logger: logger)

        // Step 3: create the data directory, then open the database.
        //
        // `databaseFileSizeBeforeOpen` is captured before `IronroadDatabase`
        // ever touches this path, because opening it creates an empty file
        // (and applies migrations) when none exists — checking size any
        // later could no longer tell "already had rows in it" apart from
        // "SQLite just created it". This feeds the clock-file warning below.
        //
        // The attribute is read as `NSNumber` and converted with `.intValue`
        // rather than cast straight to `Int` (`... as? Int`): `.size` is
        // documented to come back as `NSNumber` on both Darwin and
        // swift-corelibs-foundation, but bridging an `Any` holding an
        // `NSNumber` straight to `Int` is not guaranteed to succeed on
        // Linux the way it does on Darwin. A failed bridge there would fall
        // through `?? 0` and silently disable the non-empty-database check
        // below on the one platform this suite cannot exercise — exactly
        // the "assertion that cannot fire" failure mode this branch has hit
        // three times already.
        let databaseFileSizeBeforeOpen: Int = {
            let attributes = try? FileManager.default.attributesOfItem(
                atPath: configuration.databasePath
            )
            let size = attributes?[.size] as? NSNumber
            return size?.intValue ?? 0
        }()

        let database: IronroadDatabase
        do {
            try FileManager.default.createDirectory(
                at: configuration.dataDirectory,
                withIntermediateDirectories: true
            )
            database = try IronroadDatabase(path: configuration.databasePath,
                                            gearWears: ServerConfiguration.gearWears(environment, logger: logger))
            // Step 2 has already refused any value but true, false, 1 or 0.
            try await SQLiteComebackStore(database: database).configure(
                enabled: ["true", "1"].contains(environment["IRONROAD_COMEBACK_BONUS"]?.lowercased()), at: Date())
            try await SQLiteWhetstoneStore(database: database).configure(
                enabled: ["true", "1"].contains(environment["IRONROAD_WHETSTONE"]?.lowercased()), at: Date())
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
        // files live in the same gitignored `tools/qa/data` directory and are
        // normally lost together (for example by `rm -rf tools/qa/data`), so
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

        // The owner's account, as production makes it.
        do {
            let tagIsTheKeys = try await SQLiteAccountStore(database: database).prepareOwner(readKey: configuration.ownersReadKey, at: now())
            if !tagIsTheKeys, configuration.readAPIKey != nil { logger.warning("\(SQLiteAccountStore.changedReadKeyWarning)") }
        } catch let error as SQLiteAccountStore.StartError {
            logger.critical("Cannot start: \(error)")
            exit(78) // EX_CONFIG
        } catch {
            logger.critical("Cannot prepare the owner's account: \(error)")
            exit(74) // EX_IOERR
        }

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
        // `game/sources/IronroadQA/QADevRoutes.swift`'s comment above the
        // exercise-template route, and `QATemplateCacheTTLTests`, which
        // fails if a zero TTL ever stops being read-through.
        let storeSet = SQLiteStoreSet(
            database: database,
            user: user,
            energyXPDeadlinePolicy: energyXPDeadlinePolicy,
            workoutXPFinalizationPolicy: configuration.workoutXPFinalizationPolicy,
            rowReturnsEnabled: ProcessInfo.processInfo.environment["IRONROAD_QA_ROW_RETURNS"] == "1",
            energyChecksEnabled: configuration.energyChecksEnabled,
            now: now,
            exerciseTemplateTimeToLive: 0,
            decayDigestEnabled: configuration.decayDigestEnabled,
            randomEventsEnabled: configuration.roadwardenEnabled,
            healthVisitorsEnabled: configuration.healthVisitorsEnabled,
            liftingVisitorsEnabled: configuration.liftingVisitorsEnabled,
            projectionBodyMassResolver: { _, _, user in configuration.bodyMassKilograms(for: user) },
            shopRules: configuration.shopRules,
            shopOpen: configuration.shopOpen,
            diariesEnabled: configuration.diariesEnabled,
            mixingEnabled: configuration.mixingEnabled,
            regionTiersEnabled: configuration.regionTiersEnabled,
            outfits: configuration.outfits,
            refreshExerciseTemplates: stash.refreshExerciseTemplates
        )
        ServerConfiguration.logContentFallback(storeSet.contentFallback, logger: logger)

        // With `IRONROAD_REGION_TIERS` on, a boss beaten before it was has
        // earned its player a region. They are made beside the start, which
        // waits for none of them: a player who looks at the road before theirs
        // is made has it made then.
        Task {
            do {
                let regions = try await storeSet.journey.openEarnedRegions()
                if regions.opened > 0 || regions.failed > 0 {
                    logger.notice("Opened the regions that earlier wins earned", metadata: [
                        "opened": "\(regions.opened)", "failed": "\(regions.failed)"
                    ])
                }
            } catch {
                logger.error("Could not open the regions that earlier wins earned: \(error)")
            }
        }

        let settings = configuration.serverSettings(
            for: user,
            energyXPDeadlinePolicy: energyXPDeadlinePolicy
        )

        // Step 7: compose the server, exactly as production does — same
        // recovery-before-listening policy, same reason a recovery failure
        // exits rather than merely logging.
        //
        // Apple's own keys, for a real iPhone, and beside them the key of a
        // stand-in that signs for made-up people.
        let appleKeys = AppleKeyClient()
        let standInApple: StandInApple
        do {
            standInApple = try StandInApple()
        } catch {
            logger.critical("Cannot make the stand-in for Apple's key: \(error)")
            exit(74) // EX_IOERR
        }
        let composition: ServerComposition
        do {
            composition = try await ServerComposition.build(
                stores: storeSet.stores,
                settings: settings,
                fetchWorkout: stash.fetchWorkout,
                currentUser: currentUser,
                fetchWorkouts: { page, size in try stash.workouts(page: page, pageSize: size) },
                now: now,
                xpForecast: XPForecastService(
                    store: SQLiteXPForecastStore(database: database, bodyMassResolver: storeSet.bodyMassProvider.resolver,
                                                 mixingEnabled: configuration.mixingEnabled),
                    templates: storeSet.stores.exerciseTemplates,
                    fetchLibrary: stash.routineLibrary,
                    connection: "qa",
                    configuredBodyMassKilograms: configuration.bodyMassKilograms,
                    scoringVersion: configuration.scoringVersion,
                    outfits: configuration.outfits,
                    now: now,
                    bonusWeekends: storeSet.bonusWeekends,
                    playerTemplates: storeSet.stores.playerTemplates,
                    ownRoutines: storeSet.ownRoutines, workouts: storeSet.loggedWorkouts),
                xpForecastEnabled: configuration.xpForecastEnabled,
                trainParts: configuration.trainParts,
                mixingEnabled: configuration.mixingEnabled,
                outfits: configuration.outfits,
                fetchAppleKeys: standInApple.transport(beside: { try await appleKeys.fetch($0) }, logger: logger),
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
            workoutImport: composition.workoutImport,
            projection: storeSet.projection,
            scoringProcessor: composition.scoringProcessor,
            workoutHistory: storeSet.workoutHistory,
            skillDecay: storeSet.skillDecay,
            decayDigest: storeSet.decayDigest,
            currentUser: currentUser,
            standInApple: standInApple,
            logger: logger
        )

        // Step 9: TLS. The app validates every endpoint's scheme and
        // refuses anything that is not `https://`, so this server
        // terminates TLS itself rather than sitting behind a proxy the way
        // production does.
        //
        // `QAServerConfiguration` only checks that these two paths *exist*
        // (`.missingTLSFile`, caught above at Step 2 and exiting 78); a
        // truncated, wrong-format or permission-denied PEM is a distinct
        // failure this file itself must catch, or it reaches
        // `fromPEMFile`/`NIOSSLPrivateKey(file:format:)` uncaught and dies
        // as an untimestamped, unlabelled `Fatal error` with no remedy — in
        // contrast to the missing-file case, which names the path and
        // points at `./tools/scripts/make-qa-certificate.sh`. Treated as the same
        // exit code as that sibling failure, since both are "the TLS
        // material this server was configured to load is unusable" rather
        // than an I/O problem with an already-open resource.
        // A proxy in front of this server may already terminate TLS, in
        // which case there is no certificate to load and serving HTTPS on
        // the bound port would mean encrypting twice against a proxy
        // expecting plain HTTP. Off unless deliberately set, so the desk
        // case is untouched and only the deployed copy takes this path.
        // The same reading `QAServerConfiguration` uses to decide whether a
        // certificate is required at all, so the two cannot disagree.
        let proxyTerminatesTLS = QAServerConfiguration.Defaults.proxyTerminatesTLS(
            in: ProcessInfo.processInfo.environment
        )

        var tlsConfiguration: TLSConfiguration?
        if proxyTerminatesTLS {
            logger.warning(
                "Serving plain HTTP: a proxy is declared to terminate TLS in front of this server"
            )
            tlsConfiguration = nil
        } else {
            do {
                let chain = try NIOSSLCertificate.fromPEMFile(configuration.certificatePath)
                let key = try NIOSSLPrivateKey(file: configuration.privateKeyPath, format: .pem)
                var builtConfiguration = TLSConfiguration.makeServerConfiguration(
                    certificateChain: chain.map { .certificate($0) },
                    privateKey: .privateKey(key)
                )
                QATLS.applyMinimumVersion(to: &builtConfiguration)
                tlsConfiguration = builtConfiguration
            } catch {
                logger.critical("Cannot load the TLS certificate or private key: \(error)")
                exit(78) // EX_CONFIG
            }
        }

        // `.tls(...)` itself is declared `throws`, but only wraps a closure
        // it does not invoke — the pinned Hummingbird 2.26.0 implementation
        // never does anything at this call that can fail; the corresponding
        // real work (parsing the certificate and key, and later binding the
        // listener) is already caught above and at `runService()` below.
        // Left inline, matching the shape confirmed to compile against this
        // package's pinned Hummingbird/NIOSSL versions, and keeping
        // `HTTPServerBuilder` unnamed (it lives in `HummingbirdCore`, which
        // `HummingbirdTLS` does not re-export for naming).
        // Step 10: build the application, bind it, and write `server.pid`
        // once bound. `server.pid` is **not** what authorises `ironroad-qa
        // reset` to proceed (that is `QADatabaseLock`, an exclusive-access probe
        // against the database itself), but a courtesy this file writes so
        // a refusal can name a real pid and port instead of just "the
        // database is locked". See `QAServerLiveness`'s own documentation
        // for the two full rounds this file used to be the authority, and
        // the write-time hazard that ended that: starting this exact
        // command twice against one data directory writes a *second*
        // pidfile naming the *second*, about-to-fail process, silently
        // overwriting the first, genuinely running server's own entry
        // before either process knows whether the second will succeed at
        // all. That hazard is why this file no longer decides anything —
        // only describes.
        //
        // Written from inside `onServerRunning` below — genuinely after the
        // socket is bound, not merely constructed — so a `PORT` this
        // process could not actually bind is never recorded at all, not
        // even transiently: writing it any earlier (immediately before
        // `runService()`, the previous shape) meant a failed bind still
        // left the file on disk, if only for the instant before the catch
        // block below removed it again. Removed on every exit path below,
        // so only a genuinely unclean death (`kill -9`, a crash, a hard
        // power loss) — or the clobbering hazard just described — ever
        // leaves a stale one behind.
        let pidFile = configuration.pidFile

        let application = Application(
            router: composition.router,
            server: try tlsConfiguration.map { try .tls(.http1(), tlsConfiguration: $0) } ?? .http1(),
            configuration: .init(
                address: .hostname(configuration.host, port: configuration.port),
                serverName: "ironroad-qa"
            ),
            services: composition.services,
            // Logged, and `server.pid` written, only once the socket is
            // actually bound, not merely constructed: a port already in use
            // fails inside `runService()` below, after this closure ever
            // runs. Logging unconditionally before `runService()` — the
            // previous shape — would print this exact "Listening" line
            // first and then fail, so a log reader would see a URL that a
            // different, older process is still the one actually serving —
            // and writing the pidfile there would have the matching hazard
            // for `server.pid` (see above).
            onServerRunning: { _ in
                let clockPayload = clock.current()
                logger.info("Listening", metadata: [
                    "url": .string("https://localhost:\(configuration.port)"),
                    "qaInstant": .string(ISO8601DateFormatter().string(from: clockPayload)),
                    "offsetSeconds": .stringConvertible(clock.offsetSeconds),
                    "dataDirectory": .string(configuration.dataDirectory.path)
                ])
                do {
                    let payload = QAServerPidFile(
                        processID: ProcessInfo.processInfo.processIdentifier,
                        port: configuration.port
                    )
                    try JSONEncoder().encode(payload).write(to: pidFile, options: .atomic)
                } catch {
                    logger.critical("Cannot write \(pidFile.path): \(error)")
                    exit(74) // EX_IOERR
                }
            },
            logger: logger
        )

        do {
            try await application.runService()
        } catch {
            // The retry service has stopped before `runService` returns or
            // throws, so no new producer can enqueue work while this drains.
            await composition.runner.drain()
            try? await appleKeys.shutdown()
            removeOwnPidFile(pidFile, expecting: ProcessInfo.processInfo.processIdentifier)
            // Most commonly a port already bound by another process.
            // `runService` binding the listener is this file's last
            // fallible step; without this catch the failure reached the
            // caller as an uncaught error and died as an untimestamped,
            // unlabelled `Fatal error` rather than through the logger with
            // a `sysexits` code, the same gap the TLS-loading catch above
            // closes.
            logger.critical("Cannot run the QA server: \(error)")
            exit(74) // EX_IOERR
        }

        // `runService` returns once the server has stopped accepting
        // connections on SIGTERM. Draining avoids needless replay on the
        // next boot; the store's own startup recovery is the crash-safe
        // fallback — exactly production's reasoning.
        await composition.runner.drain()
        try? await appleKeys.shutdown()
        removeOwnPidFile(pidFile, expecting: ProcessInfo.processInfo.processIdentifier)
        logger.info("Shut down cleanly")
    }

    /// Lets people in and out again, as the live server's program does, and ends
    /// the program. Returns only when no command was given, to start the server.
    ///
    /// The time is this server's own, moved ahead or not, because that is what
    /// the rows a command reads and writes are dated by.
    private static func runAccountCommand(in dataDirectory: URL) {
        let program = "ironroad-qa-server"
        let usage = ServerCommandLine.accountUsage(program: program)
        guard let command = try? ServerCommandLine.parse(Array(CommandLine.arguments.dropFirst())) else {
            FileHandle.standardError.write(Data((usage + "\n").utf8))
            exit(64) // EX_USAGE
        }
        if command == .serve { return }
        if command == .help {
            print(usage)
            exit(0)
        }
        let files = QAServerConfiguration.Defaults.default
        let clockFile = dataDirectory.appendingPathComponent(files.clockFileName)
        let now: Date
        do {
            // A clock makes its file when there is none, and this only looks.
            now = FileManager.default.fileExists(atPath: clockFile.path) ? try QAClock(stateFile: clockFile).current() : Date()
        } catch {
            FileHandle.standardError.write(Data("Cannot read the server's clock; nothing was changed: \(error)\n".utf8))
            exit(74) // EX_IOERR
        }
        let database = dataDirectory.appendingPathComponent(files.databaseFileName).path
        guard let answer = AccountCommandRunner.run(command, program: program, databasePath: database, at: now) else {
            FileHandle.standardError.write(Data((usage + "\n").utf8))
            exit(64) // EX_USAGE
        }
        answer.finish()
    }

    /// Removes `pidFile` only if it still names `pid`.
    ///
    /// **This guard cannot do the job an earlier version of this comment
    /// claimed for it** (Task 24 review, round 3, the reproduced Critical):
    /// it was described as protection against a second server process
    /// overwriting this one's entry before shutdown. Measured directly,
    /// that protection does not exist — starting the same command twice
    /// against one data directory has the *second* process overwrite
    /// `pidFile` with *its own* pid the moment *it* boots, before either
    /// process knows the second will fail to bind. By the time the second
    /// process reaches this call during its own failure cleanup, the file
    /// already names only it — "still names me" is trivially true, and
    /// removing it destroys the first, still-running server's only
    /// pidfile, precisely the outcome this comment used to say could not
    /// happen. What this guard actually prevents is narrower: a *third*
    /// process, started after this one already began shutting down,
    /// overwriting the file in the brief window between this check and the
    /// `removeItem` call below — a real but much smaller race than the one
    /// the file's own boot-time write is exposed to. This is why
    /// `server.pid` is no longer what authorises `ironroad-qa reset` to
    /// proceed; see `QAServerLiveness`'s own documentation.
    private static func removeOwnPidFile(_ pidFile: URL, expecting pid: Int32) {
        guard let data = try? Data(contentsOf: pidFile),
              let existing = try? JSONDecoder().decode(QAServerPidFile.self, from: data),
              existing.processID == pid
        else {
            return
        }
        try? FileManager.default.removeItem(at: pidFile)
    }
}
