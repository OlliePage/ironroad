import AsyncHTTPClient
import FitnessXPServer
import HevyKit
import Hummingbird
import Logging
import Foundation

/// Reads configuration, wires the receiver, runs it. Nothing else belongs here
/// — everything worth testing lives in `FitnessXPServer`.
@main
struct Entrypoint {

    static func main() async throws {
        let logger: Logger = {
            var logger = Logger(label: "fitness-xp")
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
        let ledger = InMemoryIngestLedger()
        let runner = DetachedBackgroundRunner()

        let processor = HevyWorkoutProcessor(client: hevy) { workout in
            // Scoring stops here on purpose.
            //
            // Turning this workout into per-skill XP needs two decisions that
            // are still open: where the canonical store lives (CloudKit or a
            // server-side database), and how an unrecognised Hevy set type
            // should score. Guessing either would write permanent XP on an
            // assumption, and append-only means there is no correcting it.
            //
            // Until then the pipeline runs end to end and proves itself: the
            // webhook is authenticated, the workout is fetched, and a bad key
            // or a Hevy outage fails loudly right here.
            let exercises = workout.exercises?.count ?? 0
            let sets = workout.exercises?.reduce(0) { $0 + ($1.sets?.count ?? 0) } ?? 0
            logger.info("Fetched workout, scoring not yet wired", metadata: [
                "workoutID": .string(workout.id ?? "unknown"),
                "title": .string(workout.title ?? "untitled"),
                "exercises": .stringConvertible(exercises),
                "sets": .stringConvertible(sets)
            ])
        }

        let ingest = WebhookIngestService(
            authenticator: WebhookAuthenticator(expectedHeader: configuration.webhookSecret),
            ledger: ledger,
            processor: processor,
            archive: FileRawBodyArchive(directory: configuration.archiveDirectory),
            runner: runner,
            logger: logger
        )

        let router = WebhookRouter.build(
            ingest: ingest,
            webhookPath: configuration.webhookPath,
            logger: logger
        )

        let application = Application(
            router: router,
            configuration: .init(
                address: .hostname(configuration.host, port: configuration.port),
                serverName: "fitness-xp"
            ),
            logger: logger
        )

        logger.info("Listening", metadata: [
            "host": .string(configuration.host),
            "port": .stringConvertible(configuration.port),
            "webhookPath": .string(configuration.webhookPath),
            "archive": .string(configuration.archiveDirectory.path)
        ])

        try await application.runService()

        // `runService` returns once the server has stopped accepting
        // connections on SIGTERM. Draining here means a deploy waits for
        // in-flight ingest rather than abandoning it — and abandoned work is
        // never retried, because Hevy has already had its 200.
        await runner.drain()
        logger.info("Shut down cleanly")
    }
}
