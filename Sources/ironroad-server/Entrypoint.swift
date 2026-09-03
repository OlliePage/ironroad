import AsyncHTTPClient
import IronroadPersistence
import IronroadServer
import Foundation
import HevyKit
import Hummingbird
import Logging

/// Reads configuration, wires the receiver, runs it. Nothing else belongs here
/// — everything worth testing lives in `IronroadServer` and the concrete store
/// graph in `IronroadPersistence`.
@main
struct Entrypoint {

    static func main() async throws {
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

        // `.shared` rather than an owned client: it needs no shutdown, which
        // removes the one thing in this file that could block process exit.
        let hevy = HevyClient(apiKey: configuration.hevyAPIKey, httpClient: .shared)

        // Step 2: open the database.
        let database: IronroadDatabase
        do {
            database = try IronroadDatabase(path: configuration.databasePath)
        } catch {
            logger.critical("Cannot open the database at \(configuration.databasePath): \(error)")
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

        // Step 3: build the concrete store graph. This is the only line in
        // this file that names a concrete store type; `IronroadServer` sees
        // only the `ServerStores` protocols below.
        let storeSet = SQLiteStoreSet(
            database: database,
            user: user,
            energyXPDeadlinePolicy: energyXPDeadlinePolicy,
            now: Date.init,
            refreshExerciseTemplates: { try await hevy.allExerciseTemplates() }
        )

        let settings = ServerSettings(
            webhookSecret: configuration.webhookSecret,
            webhookPath: configuration.webhookPath,
            readAPIKey: configuration.readAPIKey,
            appWriteAPIKey: configuration.appWriteAPIKey,
            bodyMassKilograms: configuration.bodyMassKilograms(for: user),
            failedIngestRetryInterval: .seconds(configuration.failedIngestRetryIntervalSeconds),
            energyXPDeadlinePolicy: energyXPDeadlinePolicy,
            archiveDirectory: configuration.archiveDirectory
        )

        // Step 4: compose the server. `ServerComposition.build` reclaims and
        // reschedules any workout ingest interrupted by the last shutdown —
        // and logs it — before it returns, so nothing below this call can
        // open the HTTP listener ahead of that recovery. A recovery failure
        // is not merely logged: a server that starts in a broken state is
        // worse than one that refuses to start, so this exits rather than
        // continuing on a warning.
        let composition: ServerComposition
        do {
            composition = try await ServerComposition.build(
                stores: storeSet.stores,
                settings: settings,
                fetchWorkout: { try await hevy.workout(id: $0) },
                currentUser: currentUser,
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
            throw error
        }

        // `runService` returns once the server has stopped accepting
        // connections on SIGTERM. Draining avoids needless replay on the next
        // boot; the store's own startup recovery is the crash-safe fallback.
        await composition.runner.drain()
        logger.info("Shut down cleanly")
    }
}
