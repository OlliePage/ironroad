import APNsKit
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
/// — everything worth testing lives in `IronroadServer`.
@main
struct Entrypoint {

    static func main() async throws {
        let logger: Logger = {
            var logger = Logger(label: "ironroad")
            logger.logLevel = ProcessInfo.processInfo.environment["LOG_LEVEL"]
                .flatMap { Logger.Level(rawValue: $0.lowercased()) } ?? .info
            return logger
        }()

        let configuration: ServerConfiguration
        do {
            configuration = try ServerConfiguration.fromEnvironment()
        } catch {
            // Fail loudly, and at boot. A server that starts without a Hevy
            // key would answer 200 to every delivery and score nothing.
            logger.critical("Cannot start: \(error)")
            exit(78) // EX_CONFIG
        }

        // `.shared` rather than an owned client: it needs no shutdown, which
        // removes the one thing in this file that could block process exit.
        let hevy = HevyClient(apiKey: configuration.hevyAPIKey, httpClient: .shared)
        let runner = DetachedBackgroundRunner()

        let database: IronroadDatabase
        do {
            database = try IronroadDatabase(path: configuration.databasePath)
        } catch {
            logger.critical("Cannot open the database at \(configuration.databasePath): \(error)")
            exit(74) // EX_IOERR
        }

        let currentUser = SingleOwnerUserResolver()
        let ledger = SQLiteIngestLedger(
            database: database,
            user: try currentUser.user(origin: .webhookDelivery)
        )
        let xpStore = SQLiteSkillXPStore(database: database)
        let energyXPDeadlinePolicy = WorkoutEnergyXPDeadlinePolicy(
            gracePeriodSeconds: TimeInterval(
                configuration.energyXPGracePeriodSeconds
            )
        )
        let outcomeContent = EnglishWorkoutOutcomeContentV1()
        let energyXPStore = SQLiteRecoveryEnergyXPStore(
            database: database,
            content: outcomeContent,
            deliveryCreationEnabled: configuration.pushEnabled
        )
        let workoutHistoryStore = SQLiteWorkoutHistoryStore(database: database)
        let skillLedgerStore = SQLiteSkillLedgerStore(database: database)
        let equipmentStore = SQLiteEquipmentStore(database: database)
        let workoutEnergyDebitStore = SQLiteRecoveryEnergyWorkoutDebitStore(
            database: database
        )
        let workoutOutcomeStore = SQLiteGameEventStore(database: database)
        let notificationPreferenceStore = SQLiteNotificationPreferenceStore(
            database: database
        )
        let devicePushRegistrationStore = SQLiteDevicePushRegistrationStore(
            database: database
        )
        let notificationOutbox = SQLiteNotificationOutbox(database: database)
        let templateCache = SQLiteExerciseTemplateCache(database: database) {
            try await hevy.allExerciseTemplates()
        }
        let processor = ScoringWorkoutProcessor(
            fetchWorkout: { try await hevy.workout(id: $0) },
            templates: templateCache,
            scoreStore: SQLiteWorkoutScoreStore(
                database: database,
                energyXPDeadlinePolicy: energyXPDeadlinePolicy,
                // Ingest has no request behind it, so the account comes from
                // the resolver rather than from anything Hevy sent.
                user: try currentUser.user(origin: .webhookDelivery)
            ),
            configuration: BodyweightConfiguration(
                bodyMassKilograms: configuration.bodyMassKilograms(
                    for: try currentUser.user(origin: .webhookDelivery)
                )
            ),
            logger: logger
        )

        let ingest = WebhookIngestService(
            authenticator: WebhookAuthenticator(expectedHeader: configuration.webhookSecret),
            ledger: ledger,
            processor: processor,
            archive: FileRawBodyArchive(directory: configuration.archiveDirectory),
            runner: runner,
            logger: logger
        )
        let failedRetryService = FailedWorkoutRetryService(
            ingest: ingest,
            interval: .seconds(
                configuration.failedIngestRetryIntervalSeconds
            ),
            logger: logger
        )
        let energyXPTimeoutService = RecoveryEnergyXPTimeoutService(
            store: energyXPStore,
            policy: energyXPDeadlinePolicy,
            logger: logger
        )

        let apnsProviderPool: APNsProviderPool?
        let pushDeliveryService: PushDeliveryService?
        if configuration.pushEnabled {
            do {
                let pool = try APNsConfiguration(
                    serverConfiguration: configuration
                ).makePool()
                apnsProviderPool = pool
                pushDeliveryService = PushDeliveryService(
                    outbox: notificationOutbox,
                    provider: APNsPushProvider(pool: pool),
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

        // Hevy has already received a 200 for these rows, so it will not
        // redeliver them. Reclaim and schedule them before opening the HTTP
        // listener; a simultaneous webhook can then only see `inFlight`.
        do {
            let recovered = try await ingest.recoverPendingWorkouts()
            if !recovered.isEmpty {
                logger.warning("Scheduled interrupted workout ingests", metadata: [
                    "count": .stringConvertible(recovered.count)
                ])
            }
        } catch {
            logger.critical("Cannot recover interrupted workout ingests: \(error)")
            exit(74) // EX_IOERR
        }

        let router = WebhookRouter.build(
            ingest: ingest,
            webhookPath: configuration.webhookPath,
            xpStore: xpStore,
            readAPIKey: configuration.readAPIKey,
            appWriteAPIKey: configuration.appWriteAPIKey,
            notificationWriteAPIKey: configuration.notificationWriteAPIKey,
            workoutHistory: workoutHistoryStore,
            skillLedger: skillLedgerStore,
            equipment: equipmentStore,
            workoutEnergyDebits: workoutEnergyDebitStore,
            workoutEnergyXP: energyXPStore,
            workoutOutcomes: workoutOutcomeStore,
            notificationPreferences: notificationPreferenceStore,
            devicePushRegistrations: devicePushRegistrationStore,
            logger: logger
        )

        // ServiceLifecycle shuts services down in reverse order. Keep the
        // delivery consumer before the Energy producer so terminalisation
        // stops first and the outbox can drain its last durable intents.
        var services: [any Service] = [failedRetryService]
        if let pushDeliveryService {
            services.append(pushDeliveryService)
        }
        services.append(energyXPTimeoutService)

        let application = Application(
            router: router,
            configuration: .init(
                address: .hostname(configuration.host, port: configuration.port),
                serverName: "ironroad"
            ),
            services: services,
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
            await runner.drain()
            if let apnsProviderPool { await apnsProviderPool.shutdown() }
            throw error
        }

        // `runService` returns once the server has stopped accepting
        // connections on SIGTERM. Draining avoids needless replay on the next
        // boot; SQLite startup recovery is the crash-safe fallback.
        await runner.drain()
        if let apnsProviderPool { await apnsProviderPool.shutdown() }
        logger.info("Shut down cleanly")
    }
}
