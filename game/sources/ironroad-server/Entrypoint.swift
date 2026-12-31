import APNsKit
import AppleSignInKit
import AsyncHTTPClient
import IronroadCore
import IronroadPersistence
import IronroadServer
import Foundation
import HevyKit
import Hummingbird
import Logging
import ServiceLifecycle

/// Reads configuration, wires the receiver, runs it. Nothing else belongs here
/// — everything worth testing lives in `IronroadServer` and the concrete store
/// graph in `IronroadPersistence`.
@main
struct Entrypoint {

    /// The same variable and default `ServerConfiguration` reads.
    private static func operatorDatabasePath() -> String {
        ProcessInfo.processInfo.environment["DATABASE_PATH"] ?? "./ironroad.sqlite"
    }

    /// How long one health heartbeat may take before it counts as failed.
    private static let healthHeartbeatTimeLimitSeconds: Int64 = 10

    /// Not `.shared`, which keeps an idle connection for ten minutes: every
    /// call would go out on the one left open five minutes before, and when
    /// that had died unnoticed a healthy server would look stopped. A redirect
    /// is a failure and not followed: a wrong address can lead to a page that
    /// answers 200, and the call would look as if it had got through. It lives
    /// as long as the process, so it needs no shutdown either.
    private static let healthHeartbeatClient = HTTPClient(configuration: .init(
        redirectConfiguration: .disallow,
        connectionPool: .init(idleTimeout: .seconds(healthHeartbeatTimeLimitSeconds))
    ))

    /// For the keys players give. A redirect is a failure and not followed: the
    /// key goes with the request, and must reach Hevy and nowhere else.
    private static func playersHevyClient() -> HTTPClient {
        HTTPClient(configuration: .init(redirectConfiguration: .disallow))
    }

    /// One GET with no key, no body and nothing about a player in it. The
    /// client is given no logger, because the address is a secret.
    private static func healthHeartbeat(to address: URL) -> HealthHeartbeatService.Send {
        {
            let response = try await healthHeartbeatClient.execute(
                HTTPClientRequest(url: address.absoluteString),
                timeout: .seconds(healthHeartbeatTimeLimitSeconds)
            )
            return Int(response.status.code)
        }
    }

    /// Its own, like the heartbeat's, so that a dev server which never answers
    /// takes no connection from anything else. A redirect is not followed: the
    /// key and the workout go to the address that was given and nowhere on.
    private static let devServerClient = HTTPClient(configuration: .init(
        redirectConfiguration: .disallow,
        connectionPool: .init(idleTimeout: .seconds(DevServerClient.timeLimitSeconds))
    ))

    /// The client is given no logger, because the key is in a header.
    private static func devServer(at configuration: DevServerConfiguration) -> DevServer {
        DevServer(configuration: configuration) { request in
            var call = HTTPClientRequest(url: request.url.absoluteString)
            call.method = .init(rawValue: request.method.rawValue)
            call.headers.add(name: "Authorization", value: request.authorization)
            call.headers.add(name: "Content-Type", value: request.contentType)
            call.body = .bytes(request.body)
            let response = try await devServerClient.execute(call, timeout: .seconds(DevServerClient.timeLimitSeconds))
            return Int(response.status.code)
        }
    }

    static func main() async throws {
        // `pl-monitoring`'s `reconciliationStale` staleness reference (fixer
        // pass M3) when no pass has ever completed: the process's own start
        // time, captured before anything else runs so it is as close to
        // "true boot" as this file can make it.
        let processStartedAt = Date()

        // A print-only mode for deploy gates that need the true migration
        // ledger (the rehearsal script, and any future tooling): it must
        // exit before configuration is read, before any database is opened,
        // and before the HTTP listener starts, so it never touches a real or
        // rehearsal database file. `IronroadDatabase.registeredMigrationIdentifiers`
        // is the migrator's own list — there is no second, hand-maintained
        // copy for this to drift from.
        let command: ServerCommand
        do {
            command = try ServerCommandLine.parse(Array(CommandLine.arguments.dropFirst()))
        } catch {
            FileHandle.standardError.write(Data((ServerCommandLine.usage + "\n").utf8))
            exit(64)
        }
        if command == .help {
            print(ServerCommandLine.usage)
            return
        }
        if command == .printMigrations {
            for identifier in IronroadDatabase.registeredMigrationIdentifiers {
                print(identifier)
            }
            return
        }

        // `pl-grant-item`'s operator tool reads only the database path, not
        // the full configuration: it runs over `fly ssh console`, whose
        // session is not guaranteed the service's secrets, and it never
        // needs Hevy, APNs or a listener.
        if case let .listItems(filter) = command {
            let needle = filter?.lowercased() ?? ""
            for item in ItemCatalog.all
            where needle.isEmpty || item.id.rawValue.contains(needle) || item.name.lowercased().contains(needle) {
                print("\(item.id.rawValue)\t\(item.kind.rawValue)\t\(item.name)")
            }
            return
        }
        if command == .listUsers {
            do {
                for known in try SQLiteOperatorItemGrantStore.knownUsers(databasePath: operatorDatabasePath()) {
                    print("\(known.user)\tbag items: \(known.bagItems)\ttables: \(known.tables)")
                }
                return
            } catch {
                FileHandle.standardError.write(Data("list-users failed: \(error)\n".utf8))
                exit(74)
            }
        }
        if command == .listExercisesWithoutArt {
            do {
                let rows = try ExerciseArtworkCoverageReport.read(databasePath: operatorDatabasePath())
                print(ExerciseArtworkCoverageReport.text(rows))
                return
            } catch {
                FileHandle.standardError.write(Data("list-exercises-without-art failed: \(error)\n".utf8))
                exit(74)
            }
        }
        if case let .grantItem(userID, itemID, quantity, operationID) = command {
            do {
                let store = try SQLiteOperatorItemGrantStore(databasePath: operatorDatabasePath())
                let grant = try store.grant(item: ItemID(rawValue: itemID), quantity: quantity, operationID: operationID,
                                            at: Date(), for: try UserID(userID))
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.sortedKeys]
                encoder.dateEncodingStrategy = .iso8601
                FileHandle.standardOutput.write(try encoder.encode(grant) + Data("\n".utf8))
                return
            } catch let SQLiteOperatorItemGrantStore.GrantError.unknownItem(suggestions) {
                let hint = suggestions.isEmpty ? "no close matches; try list-items"
                    : "did you mean: " + suggestions.map(\.rawValue).joined(separator: ", ")
                FileHandle.standardError.write(Data("Unknown item \(itemID); nothing granted. \(hint)\n".utf8))
                exit(65)
            } catch SQLiteOperatorItemGrantStore.GrantError.unknownUser {
                FileHandle.standardError.write(Data("No player has the id \(userID); nothing granted. list-users shows every account.\n".utf8))
                exit(65)
            } catch {
                FileHandle.standardError.write(Data("grant-item did not complete; nothing was granted: \(error)\n".utf8))
                exit(74)
            }
        }
        if let answer = AccountCommandRunner.run(
            command, program: "ironroad-server", databasePath: operatorDatabasePath(), at: Date()) {
            answer.finish()
        }

        let logger: Logger = {
            var logger = Logger(label: "ironroad")
            logger.logLevel = ProcessInfo.processInfo.environment["LOG_LEVEL"]
                .flatMap { Logger.Level(rawValue: $0.lowercased()) } ?? .info
            return logger
        }()

        // Step 1: read configuration.
        let configuration: ServerConfiguration
        do {
            configuration = try ServerConfiguration.fromEnvironment()
        } catch {
            // Fail loudly, and at boot. A server that starts without a Hevy
            // key would answer 200 to every delivery and score nothing.
            logger.critical("Cannot start: \(error)")
            exit(78) // EX_CONFIG
        }

        ServerConfiguration.warnIfDiaryTimeZoneInvalid(diariesEnabled: configuration.diariesEnabled, logger: logger)

        // Step 2: open the database.
        let database: IronroadDatabase
        do {
            database = try IronroadDatabase(path: configuration.databasePath, gearWears: ServerConfiguration.gearWears(logger: logger))
        } catch {
            logger.critical("Cannot open the database at \(configuration.databasePath): \(error)")
            exit(74) // EX_IOERR
        }
        do {
            try await SQLiteBonusWeekendStore(database: database).configure(enabled: configuration.bonusWeekendsEnabled, at: Date())
            try await SQLiteComebackStore(database: database).configure(enabled: configuration.comebackBonusEnabled, at: Date())
            try await SQLiteWhetstoneStore(database: database).configure(enabled: configuration.whetstonesEnabled, at: Date())
            let schedule = try await SQLiteRecoveryEnergyRules.record(
                version: configuration.energyRulesVersion, at: Date(), in: database)
            logger.info("Energy rules", metadata: [
                "version": .string(String(schedule.latestRules.schemaVersion)),
                "epochs": .string(schedule.epochs.map {
                    "v\($0.schemaVersion)@\(Int($0.effectiveFrom.timeIntervalSince1970))"
                }.joined(separator: ","))
            ])
        } catch {
            logger.critical("Cannot record the Energy rules version: \(error)")
            exit(74) // EX_IOERR
        }

        let currentUser = SingleOwnerUserResolver()
        // Ingest has no request behind it, so the account comes from the
        // resolver rather than from anything Hevy sent. One value feeds both
        // the store set below and the settings that follow.
        let user = try currentUser.user(origin: .webhookDelivery)
        let energyXPDeadlinePolicy = WorkoutEnergyXPDeadlinePolicy(
            gracePeriodSeconds: TimeInterval(configuration.energyXPGracePeriodSeconds)
        )

        // `it-quests`'s odds and generation numbers (fixer pass M2+M3):
        // code-configured, not read from the environment — see HANDOVER —
        // but still one shared value, threaded into both the store set and
        // the settings below, so the store's cap/generation and the
        // processor's own chance can never diverge.
        let clueScrollRules = ClueScrollRules.default

        // `pl-monitoring`'s named thresholds (Decision 5): code-configured,
        // not read from the environment, for the same reason `clueScrollRules`
        // above is — threaded into both the store set and the settings below
        // so the store's own numbers and the route that judges against them
        // can never diverge.
        let monitoringThresholds = MonitoringThresholds.default

        // Whose record a repair command works on.
        func repaired(_ id: String) async -> UserID {
            do {
                return try await SQLiteAccountStore(database: database).player(id)
            } catch is SQLiteAccountStore.UnknownPlayer {
                FileHandle.standardError.write(Data("No player has the id \(id); nothing was changed. account-list shows every player.\n".utf8))
                exit(65)
            } catch {
                logger.error("Could not look the player up; nothing was changed: \(error)")
                exit(74)
            }
        }

        // A named administrative operation never composes the server: no
        // interrupted-ingest recovery, outbound clients, APNs or listener.
        if case let .rescore(version, operationID, userID) = command {
            let user = await repaired(userID)
            let administration = SQLiteStoreSet(
                database: database, user: user,
                energyXPDeadlinePolicy: energyXPDeadlinePolicy,
                workoutXPFinalizationPolicy: configuration.workoutXPFinalizationPolicy,
                energyChecksEnabled: configuration.energyChecksEnabled,
                deliveryCreationEnabled: configuration.pushEnabled,
                decayDigestEnabled: configuration.decayDigestEnabled,
                projectionBodyMassResolver: { _, _, user in configuration.bodyMassKilograms(for: user) },
                diariesEnabled: configuration.diariesEnabled,
                diaryPushEnabled: configuration.diaryPushEnabled,
                refreshExerciseTemplates: { [] }
            )
            do {
                let receipt = try await administration.projection.rescore(
                    toScoringVersion: version, operationID: operationID, now: Date(), for: user)
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.sortedKeys]
                let data = try encoder.encode(receipt.payload())
                FileHandle.standardOutput.write(data + Data("\n".utf8))
                return
            } catch ProjectionOperationError.operationConflict {
                logger.error("Rescore operation name already belongs to another target version")
                exit(65)
            } catch {
                logger.error("Rescore did not complete; inspect the database audit before retrying the same named operation")
                exit(74)
            }
        }

        // Same administrative shape as `.rescore`: the store set's dated
        // body-mass resolver and the configured push gate, no server.
        if case let .reattribute(operationID, dryRun, userID) = command {
            let user = await repaired(userID)
            let administration = SQLiteStoreSet(
                database: database, user: user,
                energyXPDeadlinePolicy: energyXPDeadlinePolicy,
                workoutXPFinalizationPolicy: configuration.workoutXPFinalizationPolicy,
                energyChecksEnabled: configuration.energyChecksEnabled,
                deliveryCreationEnabled: configuration.pushEnabled,
                decayDigestEnabled: configuration.decayDigestEnabled,
                projectionBodyMassResolver: { _, _, user in configuration.bodyMassKilograms(for: user) },
                diariesEnabled: configuration.diariesEnabled,
                diaryPushEnabled: configuration.diaryPushEnabled,
                refreshExerciseTemplates: { [] }
            )
            do {
                let report = try await administration.projection.reattributeLifting(
                    operationID: operationID, now: Date(), dryRun: dryRun, for: user)
                FileHandle.standardOutput.write(try report.printableJSON() + Data("\n".utf8))
                return
            } catch let refusal as LiftingReattributionError {
                FileHandle.standardError.write(Data((refusal.description + "\n").utf8))
                exit(65)
            } catch {
                logger.error("Reattribution did not complete; nothing was changed: \(error)")
                exit(74)
            }
        }

        // Same administrative shape again. Every account is re-priced, each in
        // its own transaction, unless the command names one; the table goes to
        // stdout for the operator.
        if case let .energyReprice(operationID, dryRun, userID) = command {
            var only: UserID?
            if let userID { only = await repaired(userID) }
            let administration = SQLiteStoreSet(
                database: database, user: user,
                energyXPDeadlinePolicy: energyXPDeadlinePolicy,
                workoutXPFinalizationPolicy: configuration.workoutXPFinalizationPolicy,
                energyChecksEnabled: configuration.energyChecksEnabled,
                deliveryCreationEnabled: configuration.pushEnabled,
                decayDigestEnabled: configuration.decayDigestEnabled,
                projectionBodyMassResolver: { _, _, user in configuration.bodyMassKilograms(for: user) },
                diariesEnabled: configuration.diariesEnabled,
                diaryPushEnabled: configuration.diaryPushEnabled,
                refreshExerciseTemplates: { [] }
            )
            do {
                let report = try await administration.workoutEnergyXP.repriceWithdrawnRulesV2(
                    operationID: operationID, now: Date(), dryRun: dryRun, only: only)
                print(report.table())
                return
            } catch let refusal as RecoveryEnergyRepriceError {
                FileHandle.standardError.write(Data((refusal.description + "\n").utf8))
                exit(65)
            } catch {
                logger.error("Energy re-price did not complete; nothing was changed for the failing account: \(error)")
                exit(74)
            }
        }

        // Task 5 (stage 5 plan): the one previewed, digest-checked
        // correction for the 19 September incident row. Same administrative
        // shape as `.rescore` above — no server composition, exits after
        // printing its result.
        // Review fix (finding 1a, PR #228, 28 Sep 2026): the raw configured
        // constant, wrapped exactly as `SQLiteStoreSet` wraps it for
        // `rescore` and the live server below (`SQLiteBodyMassProvider`'s
        // `resolver` prefers a dated `body_mass_reading` row and falls back
        // to this constant only when none exists). Passing the raw constant
        // directly, as this used to, ignores every dated weigh-in and
        // regrades every bodyweight set the correction's replay touches at
        // today's configured mass instead of what was actually recorded.
        // Built through the store's own factory (review fix, finding 3, PR
        // #228 re-review) rather than constructed inline here, so this
        // exact wiring is covered by a library test, not only by this
        // file, which nothing in the test suite reaches directly.
        let correctionBodyMassResolver = SQLiteActivityCorrectionStore.datedBodyMassResolver(
            database: database,
            configured: { _, _, user in configuration.bodyMassKilograms(for: user) }
        )
        if case let .activityCorrectionPreview(workoutID, exerciseIndex, userID) = command {
            let user = await repaired(userID)
            let correction = SQLiteActivityCorrectionStore(
                database: database,
                bodyMassResolver: correctionBodyMassResolver,
                deliveryCreationEnabled: configuration.pushEnabled
            )
            do {
                let preview = try await correction.preview(workoutID: workoutID, exerciseIndex: exerciseIndex, for: user)
                FileHandle.standardOutput.write(try preview.printableJSON() + Data("\n".utf8))
                return
            } catch {
                logger.error("Preview did not complete: \(error)")
                exit(74)
            }
        }
        if case let .activityCorrectionApply(workoutID, exerciseIndex, digest, operationID, userID) = command {
            let user = await repaired(userID)
            let correction = SQLiteActivityCorrectionStore(
                database: database,
                bodyMassResolver: correctionBodyMassResolver,
                deliveryCreationEnabled: configuration.pushEnabled
            )
            do {
                let applied = try await correction.apply(
                    workoutID: workoutID, exerciseIndex: exerciseIndex, digest: digest, operationID: operationID,
                    now: Date(), for: user)
                FileHandle.standardOutput.write(try applied.printableJSON() + Data("\n".utf8))
                return
            } catch SQLiteActivityCorrectionError.digestMismatch {
                logger.error("Digest does not match the stored evidence; re-run preview and check the row before retrying")
                exit(65)
            } catch SQLiteActivityCorrectionError.rowAlreadyCorrected {
                logger.error("This row already has a hevy record; the correction is not for it, or was already applied")
                exit(65)
            } catch SQLiteActivityCorrectionError.workoutAlreadyScoresActivities {
                logger.error("This workout is already stamped with an activity-scoring version; the correction is only for a pre-v6 row")
                exit(65)
            } catch SQLiteActivityCorrectionError.operationTargetMismatch {
                // Review fix (finding 7, PR #228, 28 Sep 2026).
                logger.error("This operation name was already used for a different workout, exercise or digest; choose a new --operation name for this row")
                exit(65)
            } catch SQLiteActivityCorrectionError.settlementNotWaived {
                // Review fix (finding 8, PR #228, 28 Sep 2026): the parent
                // Hevy workout's Energy is still pending, so settlement
                // held rather than waiving. Nothing was applied.
                logger.error("The corrected row's parent workout has not reached a terminal Energy outcome yet; wait for it, then retry")
                exit(65)
            } catch {
                logger.error("Apply did not complete: \(error)")
                exit(74)
            }
        }

        // The owner's account. Every administrative command has returned above,
        // so only a server that is about to serve writes it.
        do {
            let tagIsTheKeys = try await SQLiteAccountStore(database: database).prepareOwner(readKey: configuration.ownersReadKey, at: Date())
            if !tagIsTheKeys, configuration.readAPIKey != nil { logger.warning("\(SQLiteAccountStore.changedReadKeyWarning)") }
        } catch let error as SQLiteAccountStore.StartError {
            logger.critical("Cannot start: \(error)")
            exit(78) // EX_CONFIG
        } catch {
            logger.critical("Cannot prepare the owner's account: \(error)")
            exit(74) // EX_IOERR
        }
        do {
            try await SQLiteExerciseTemplateCache.fill(database)
        } catch {
            logger.critical("Cannot save Ironroad's own list of exercises: \(error)")
            exit(74) // EX_IOERR
        }

        // `.shared` needs no shutdown. Administrative mode returns above
        // before constructing any outbound HTTP client. Where there is no Hevy
        // nothing asks for it by itself, and what a player asks of it is
        // answered as a refused key is.
        let hevy = configuration.hevyAPIKey.map { HevyClient(apiKey: $0, httpClient: .shared) }
        if hevy == nil { logger.info("IRONROAD_HEVY is off: the owner has no Hevy to read") }
        let refreshExerciseTemplates: (@Sendable () async throws -> [HevyExerciseTemplate])?
        let fetchWorkoutEvents: (@Sendable (Date, Int, Int) async throws -> HevyPage<HevyWorkoutEvent>)?
        let fetchWorkouts: WorkoutImportService.FetchPage?
        if let hevy {
            refreshExerciseTemplates = { try await hevy.allExerciseTemplates() }
            fetchWorkoutEvents = { since, page, pageSize in try await hevy.workoutEvents(since: since, page: page, pageSize: pageSize) }
            fetchWorkouts = { page, size in try await hevy.workouts(page: page, pageSize: size) }
        } else {
            refreshExerciseTemplates = nil
            fetchWorkoutEvents = nil
            fetchWorkouts = nil
        }

        // Step 3: build the concrete store graph. This is the only line in
        // this file that names a concrete store type; `IronroadServer` sees
        // only the `ServerStores` protocols below.
        var visitorRules = RandomEventRules.default
        visitorRules.rookVisitsEnabled = configuration.rookVisitsEnabled
        let storeSet = SQLiteStoreSet(
            database: database,
            user: user,
            energyXPDeadlinePolicy: energyXPDeadlinePolicy,
            workoutXPFinalizationPolicy: configuration.workoutXPFinalizationPolicy,
            energyChecksEnabled: configuration.energyChecksEnabled,
            now: Date.init,
            deliveryCreationEnabled: configuration.pushEnabled,
                decayDigestEnabled: configuration.decayDigestEnabled,
            clueScrollRules: clueScrollRules,
            randomEventsEnabled: configuration.roadwardenEnabled,
            randomEventRules: visitorRules,
            healthVisitorsEnabled: configuration.healthVisitorsEnabled,
            liftingVisitorsEnabled: configuration.liftingVisitorsEnabled,
            projectionBodyMassResolver: { _, _, user in configuration.bodyMassKilograms(for: user) },
            shopRules: configuration.shopRules,
            shopOpen: configuration.shopOpen,
            nodeRules: configuration.journeyNodeRules,
            monitoringThresholds: monitoringThresholds,
            workoutReconciliationIntervalSeconds: TimeInterval(
                configuration.workoutReconciliationIntervalSeconds
            ),
            monitoringReconciliationReferenceAt: processStartedAt,
            monitoringFilesystemUsePercent: {
                try MonitoringFilesystem.usePercent(forDatabasePath: configuration.databasePath)
            },
            monitoringArchiveCount: {
                try MonitoringFilesystem.archiveFileCount(in: configuration.archiveDirectory)
            },
            diariesEnabled: configuration.diariesEnabled,
            diaryPushEnabled: configuration.diaryPushEnabled,
            mixingEnabled: configuration.mixingEnabled,
            regionTiersEnabled: configuration.regionTiersEnabled,
            outfits: configuration.outfits,
            refreshExerciseTemplates: refreshExerciseTemplates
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

        let settings = ServerSettings(
            webhookSecret: configuration.webhookSecret,
            webhookPath: configuration.webhookPath,
            readAPIKey: configuration.readAPIKey,
            appWriteAPIKey: configuration.appWriteAPIKey,
            notificationWriteAPIKey: configuration.notificationWriteAPIKey,
            contentPublishAPIKey: configuration.contentPublishAPIKey,
            operatorAPIKey: configuration.operatorAPIKey,
            signIn: configuration.signIn,
            watchKeysEnabled: configuration.watchKeysEnabled,
            publicURL: configuration.publicURL,
            bodyMassKilograms: configuration.bodyMassKilograms,
            failedIngestRetryInterval: .seconds(configuration.failedIngestRetryIntervalSeconds),
            energyXPDeadlinePolicy: energyXPDeadlinePolicy,
            workoutXPFinalizationPolicy: configuration.workoutXPFinalizationPolicy,
            energyChecksEnabled: configuration.energyChecksEnabled,
            energyCheckIntervalSeconds: configuration.energyCheckIntervalSeconds,
            archiveDirectory: configuration.archiveDirectory,
            workoutReconciliationInterval: .seconds(
                configuration.workoutReconciliationIntervalSeconds
            ),
            workoutImportIntervalSeconds: configuration.workoutImportIntervalSeconds,
            shopRules: configuration.shopRules,
            journeyNodeRules: configuration.journeyNodeRules,
            clueScrollRules: clueScrollRules,
            monitoringThresholds: monitoringThresholds,
            activityScoringEnabled: configuration.activityScoringEnabled,
            activitySettlementInterval: .seconds(configuration.activitySettlementIntervalSeconds),
            liftHistoryImportEnabled: configuration.liftHistoryImportEnabled,
            scoringVersion: configuration.scoringVersion
        )

        // Step 4: build push delivery, if enabled. This stays in the
        // entrypoint rather than moving into the composition for the same
        // reason the recovery `exit(74)` does: constructing the APNs pool can
        // fail, and exiting on that failure is entrypoint policy, not library
        // policy.
        // Players' own Hevy keys, which each of them gives. Without the secret
        // that seals them there is no client to call Hevy with one, so a copy of
        // the database in the wrong place asks for nothing.
        let playersHevyClient = configuration.hevyKeyVault.map { _ in Self.playersHevyClient() }
        let hevyConnections: HevyConnections?
        if let vault = configuration.hevyKeyVault, let client = playersHevyClient {
            hevyConnections = HevyConnections(
                store: storeSet.hevyConnections, vault: vault, ownersKey: configuration.hevyAPIKey,
                makeCalls: { key in
                    HevyCalls(client: HevyClient(apiKey: key.text, httpClient: client, configuration: .init(waitsWhenBusy: false)))
                },
                makeTemplates: { storeSet.exerciseTemplates(for: $0, refresh: $1) }, logger: logger)
        } else {
            hevyConnections = nil
        }
        let xpForecast = XPForecastService(
            store: SQLiteXPForecastStore(database: database, bodyMassResolver: storeSet.bodyMassProvider.resolver,
                                         mixingEnabled: configuration.mixingEnabled),
            templates: storeSet.stores.exerciseTemplates,
            fetchLibrary: { fetchedAt in
                guard let hevy else { throw HevyError.unauthorised(status: 401) }
                return try await hevy.routineLibrary(fetchedAt: fetchedAt)
            },
            connection: XPForecastService.connectionTag(apiKey: configuration.hevyAPIKey ?? ""),
            configuredBodyMassKilograms: configuration.bodyMassKilograms,
            scoringVersion: configuration.scoringVersion, outfits: configuration.outfits,
            bonusWeekends: storeSet.bonusWeekends,
            playerTemplates: storeSet.stores.playerTemplates.reading { try await hevyConnections?.templates(for: $0) },
            ownRoutines: storeSet.ownRoutines, workouts: storeSet.loggedWorkouts,
            playersRoutines: { try await hevyConnections?.routines(for: $0) })
        let apnsProviderPool: APNsProviderPool?
        let pushDeliveryService: PushDeliveryService?
        if configuration.pushEnabled {
            do {
                let pool = try APNsConfiguration(
                    serverConfiguration: configuration
                ).makePool()
                apnsProviderPool = pool
                pushDeliveryService = PushDeliveryService(
                    outbox: storeSet.notificationOutbox,
                    provider: FadingNoticeProvider(sendingThrough: APNsPushProvider(pool: pool),
                        notices: FadingNotices(decay: storeSet.decayDigest,
                                               forecasts: configuration.xpForecastEnabled ? xpForecast : nil),
                        logger: logger),
                    constants: PushDeliveryConstants(
                        batchSize: configuration.pushBatchSize,
                        pollInterval: .seconds(
                            configuration.pushPollIntervalSeconds
                        ),
                        leaseTTL: configuration.pushLeaseTTLSeconds,
                        maximumConcurrency: configuration.pushMaximumConcurrency,
                        maximumAttempts: configuration.pushMaximumAttempts,
                        shutdownTimeout: .seconds(
                            configuration.pushShutdownTimeoutSeconds
                        )
                    ),
                    logger: logger
                )
            } catch {
                // APNs configuration errors name variables but never include
                // signing material. Fail before constructing the listener.
                logger.critical("Cannot start push delivery: \(error)")
                exit(78) // EX_CONFIG
            }
        } else {
            apnsProviderPool = nil
            pushDeliveryService = nil
        }

        // Step 5: compose the server. `ServerComposition.build` reclaims and
        // reschedules any workout ingest interrupted by the last shutdown —
        // and logs it — before it returns, so nothing below this call can
        // open the HTTP listener ahead of that recovery. A recovery failure
        // is not merely logged: a server that starts in a broken state is
        // worse than one that refuses to start, so this exits rather than
        // continuing on a warning.
        let appleKeys = AppleKeyClient()
        let composition: ServerComposition
        do {
            composition = try await ServerComposition.build(
                stores: storeSet.stores,
                settings: settings,
                fetchWorkout: { id in
                    guard let hevy else { throw HevyError.unauthorised(status: 401) }
                    return try await hevy.workout(id: id)
                },
                currentUser: currentUser,
                pushDelivery: pushDeliveryService,
                fetchWorkoutEvents: fetchWorkoutEvents,
                fetchWorkouts: fetchWorkouts,
                hevyConnections: hevyConnections,
                diariesEnabled: configuration.diariesEnabled,
                diaryPushEnabled: configuration.diaryPushEnabled,
                xpForecast: xpForecast,
                xpForecastEnabled: configuration.xpForecastEnabled,
                trainParts: configuration.trainParts,
                rookWagers: storeSet.rookWagers,
                mixingEnabled: configuration.mixingEnabled,
                outfits: configuration.outfits,
                xpForecastNudges: configuration.xpForecastNudgesEnabled
                    ? SQLiteXPForecastNudgeStore(database: database, pushEnabled: configuration.pushEnabled) : nil,
                fetchAppleKeys: { try await appleKeys.fetch($0) },
                appleRemoval: configuration.appleRemovalKey.map {
                    AppleRemoval(key: $0, transport: { try await appleKeys.send($0) }, logger: logger)
                },
                sendHealthHeartbeat: ServerConfiguration.healthHeartbeatURL(logger: logger)
                    .map(healthHeartbeat(to:)),
                devServer: DevServerConfiguration.atBoot(logger: logger).map(devServer(at:)),
                logger: logger
            )
        } catch {
            logger.critical("Cannot recover interrupted workout ingests: \(error)")
            exit(74) // EX_IOERR
        }

        let application = Application(
            router: composition.router,
            configuration: .init(
                address: .hostname(configuration.host, port: configuration.port),
                serverName: "ironroad"
            ),
            services: composition.services,
            logger: logger
        )

        logger.info("Listening", metadata: [
            "host": .string(configuration.host),
            "port": .stringConvertible(configuration.port),
            "webhookPath": .string(configuration.webhookPath),
            "database": .string(configuration.databasePath),
            "archive": .string(configuration.archiveDirectory.path)
        ])

        do {
            try await application.runService()
        } catch {
            // The retry service has stopped before `runService` returns or
            // throws, so no new producer can enqueue work while this drains.
            await composition.runner.drain()
            if let apnsProviderPool { await apnsProviderPool.shutdown() }
            try? await appleKeys.shutdown()
            try? await playersHevyClient?.shutdown()
            throw error
        }

        // `runService` returns once the server has stopped accepting
        // connections on SIGTERM. Draining avoids needless replay on the next
        // boot; the store's own startup recovery is the crash-safe fallback.
        await composition.runner.drain()
        if let apnsProviderPool { await apnsProviderPool.shutdown() }
        try? await appleKeys.shutdown()
        try? await playersHevyClient?.shutdown()
        logger.info("Shut down cleanly")
    }
}
