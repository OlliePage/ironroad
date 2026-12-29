import Foundation
import GRDB
import HevyKit
import Hummingbird
import HummingbirdTesting
import IronroadCore
import IronroadPersistence
import IronroadServer
import Logging
import Testing

@testable import IronroadQA

/// The live server's composition and the dev server's own, joined in one
/// process, with nothing between them but the two calls.
@Suite("Dev forwarding, there and scored")
struct DevForwardingRoundTripTests {
    private struct HevyIsDown: Error {}

    private actor Hevy {
        private(set) var calls: [String] = []
        func workout(_ id: String) throws -> HevyWorkout {
            calls.append(id)
            guard id != "down" else { throw HevyIsDown() }
            return HevyWorkout(id: id, title: "Bench", startTime: "2027-01-10T18:00:00Z", endTime: "2027-01-10T19:00:00Z", exercises: [
                HevyExercise(title: "Bench press", exerciseTemplateID: "bench", sets: [HevySet(type: .normal, weightKg: 80, reps: 8)])
            ])
        }
    }

    private actor Wire {
        private(set) var paths: [String] = []
        func sent(_ path: String) { paths.append(path) }
    }

    private static let bench = HevyExerciseTemplate(id: "bench", title: "Bench press", type: "weight_reps",
                                                    primaryMuscleGroup: .chest, secondaryMuscleGroups: [.triceps], isCustom: false)
    private static let devKey = "Bearer dev-round-trip-secret-32-characters"

    private struct Player: CurrentUserResolving {
        let id: UserID
        func user(origin: CurrentUserOrigin) throws -> UserID { id }
    }

    private func settings(_ secret: String, _ folder: URL) -> ServerSettings {
        ServerSettings(webhookSecret: secret, webhookPath: "/webhooks/hevy", readAPIKey: nil, appWriteAPIKey: nil, bodyMassKilograms: 80,
                       failedIngestRetryInterval: .seconds(300), energyXPDeadlinePolicy: .default, archiveDirectory: folder,
                       workoutImportIntervalSeconds: 0, activityScoringEnabled: true)
    }

    private func stores(_ database: IronroadDatabase, templates: @escaping @Sendable () async throws -> [HevyExerciseTemplate]) -> SQLiteStoreSet {
        SQLiteStoreSet(database: database, user: .owner, energyXPDeadlinePolicy: .default, workoutXPFinalizationPolicy: .immediateNeutral,
                       now: { Date(timeIntervalSince1970: 1_799_700_000) }, projectionBodyMassResolver: { _, _, _ in 80 }, refreshExerciseTemplates: templates)
    }

    private func earned(_ database: IronroadDatabase) async throws -> [String: Double] {
        try await database.writer.read { db in
            try Dictionary(uniqueKeysWithValues: Row.fetchAll(db, sql: "SELECT skill, xp FROM xp_event WHERE kind = 'earned'").map { ($0["skill"] as String, $0["xp"] as Double) })
        }
    }

    enum Whose: CaseIterable { case theOwners, somebodyElses, finishedWhileHevyWasOff }

    @Test("A workout is fetched from Hevy once and earns the same in both worlds, and only one of the owner's that was scored is copied",
          arguments: Whose.allCases)
    func thereAndScored(whose: Whose) async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("dev-forwarding-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let clock = try QAClock(stateFile: root.appendingPathComponent("clock.json"), wallClock: { Date(timeIntervalSince1970: 1_799_700_000) })
        let stash = FixtureStash(directory: root.appendingPathComponent("stash"))
        let devWorld = try IronroadDatabase.inMemory(), liveWorld = try IronroadDatabase.inMemory()
        let devStores = stores(devWorld, templates: { [Self.bench] }), liveStores = stores(liveWorld, templates: { [Self.bench] })

        if whose == .finishedWhileHevyWasOff {
            // The switch is an account's, and a server makes the owner's each time it starts.
            try await SQLiteAccountStore(database: liveWorld).prepareOwner(readKey: "a-read-key", at: Date(timeIntervalSince1970: 1_799_400_000))
            _ = try await liveStores.workoutSources.setHevy(on: false, at: Date(timeIntervalSince1970: 1_799_500_000), for: .owner)
        }

        // As `ironroad-qa-server` builds it: it is given no dev server, whatever its environment says.
        let dev = try await ServerComposition.build(
            stores: devStores.stores, settings: settings(Self.devKey, root.appendingPathComponent("dev")), fetchWorkout: stash.fetchWorkout,
            currentUser: SingleOwnerUserResolver(), now: clock.now, logger: Logger(label: "test.dev-world"))
        QADevRoutes.mount(
            on: dev.router, clock: clock, stash: stash, ingestLedger: devStores.ingestLedger, energyXPTimeouts: devStores.workoutEnergyXP,
            sweepBatchLimit: WorkoutEnergyXPDeadlinePolicy.default.scanBatchLimit, authenticator: WebhookAuthenticator(expectedHeader: Self.devKey),
            workoutImport: dev.workoutImport, projection: devStores.projection, scoringProcessor: dev.scoringProcessor, workoutHistory: devStores.workoutHistory)

        // All the test needs of the dev server once it is running: the composition stays on this task.
        let devRunner = dev.runner
        try await Application(router: dev.router).test(.router) { client in
            let hevy = Hevy(), wire = Wire(), secret = "Bearer live-round-trip-secret-32-characters"
            let live = try await ServerComposition.build(
                stores: liveStores.stores, settings: settings(secret, root.appendingPathComponent("live")), fetchWorkout: { try await hevy.workout($0) },
                currentUser: Player(id: whose == .somebodyElses ? try UserID("somebody-else") : .owner), now: clock.now,
                devServer: DevServer(
                    configuration: DevServerConfiguration(baseURL: URL(string: "https://dev.example.com")!, devKey: Self.devKey),
                    transport: { request in
                        await wire.sent(request.url.path)
                        return try await client.execute(
                            uri: request.url.path, method: .post, headers: [.authorization: request.authorization, .contentType: request.contentType],
                            body: ByteBuffer(bytes: request.body)) { Int($0.status.code) }
                    }),
                logger: Logger(label: "test.live-world"))
            for id in ["down", "bench-day"] {
                _ = await live.ingest.receive(authorizationHeader: secret, body: Data(#"{"workoutId":"\#(id)"}"#.utf8))
                await live.runner.drain()
                await devRunner.drain()
            }
            #expect(await hevy.calls == ["down", "bench-day"])
            // Complete in all three, so that nothing copied is never a workout that failed.
            guard case .completed = try await liveStores.ingestLedger.status(workoutID: "bench-day") else {
                Issue.record("the workout's row should say that it is complete")
                return
            }
            guard whose == .theOwners else {
                #expect(await wire.paths.isEmpty)
                return
            }
            #expect(await wire.paths == ["/dev/hevy/workouts", "/webhooks/hevy"])
            let there = try await earned(devWorld)
            #expect(there["chest"] ?? 0 > 0)
            #expect(try await there == earned(liveWorld))
        }
    }
}
