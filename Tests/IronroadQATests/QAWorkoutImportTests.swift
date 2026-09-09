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

@Suite("QA source workout import")
struct QAWorkoutImportTests {
    @Test("Withheld or racing webhooks reach one canonical award, outcome and Stats through composed QA routes", arguments: [false, true])
    func withheldWebhook(racingWebhook: Bool) async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("qa-import-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let instant = Date(timeIntervalSince1970: 1_800_000_000)
        let clock = try QAClock(stateFile: root.appendingPathComponent("clock.json"), wallClock: { instant })
        let stash = FixtureStash(directory: root.appendingPathComponent("stash"))
        let database = try IronroadDatabase.inMemory()
        let configuredMass = 80.0
        let stores = SQLiteStoreSet(database: database, user: .owner,
            energyXPDeadlinePolicy: .default, workoutXPFinalizationPolicy: .immediateNeutral,
            now: clock.now, projectionBodyMassResolver: { _, _, _ in configuredMass },
            refreshExerciseTemplates: stash.refreshExerciseTemplates)
        let secret = "Bearer source-import-qa-secret-32-characters"
        let readKey = "source-import-qa-read-key-32-characters"
        let settings = ServerSettings(webhookSecret: secret, webhookPath: "/webhooks/hevy",
            readAPIKey: readKey, appWriteAPIKey: "source-import-qa-write-key-32-characters",
            bodyMassKilograms: configuredMass, failedIngestRetryInterval: .seconds(300),
            energyXPDeadlinePolicy: .default, archiveDirectory: root.appendingPathComponent("archive"),
            workoutImportIntervalSeconds: 0)
        let composition = try await ServerComposition.build(stores: stores.stores, settings: settings,
            fetchWorkout: stash.fetchWorkout, currentUser: SingleOwnerUserResolver(),
            fetchWorkouts: { try stash.workouts(page: $0, pageSize: $1) },
            now: clock.now, logger: Logger(label: "test.source-import"))
        let runner = composition.runner
        #expect(composition.workoutImport != nil, "Manual QA discovery remains available with cadence disabled")
        #expect(!composition.services.contains { $0 is WorkoutImportService })
        QADevRoutes.mount(on: composition.router, clock: clock, stash: stash,
            ingestLedger: stores.ingestLedger, energyXPTimeouts: stores.workoutEnergyXP,
            sweepBatchLimit: WorkoutEnergyXPDeadlinePolicy.default.scanBatchLimit,
            authenticator: WebhookAuthenticator(expectedHeader: secret),
            workoutImport: composition.workoutImport)

        let template = HevyExerciseTemplate(id: "t1", title: "Bench press", type: "weight_reps",
            primaryMuscleGroup: .chest, secondaryMuscleGroups: [.triceps], isCustom: false)
        let formatter = ISO8601DateFormatter()
        let workout = HevyWorkout(id: "withheld", title: "Missed webhook workout",
            startTime: formatter.string(from: instant.addingTimeInterval(-3_600)),
            endTime: formatter.string(from: instant.addingTimeInterval(-60)),
            exercises: [HevyExercise(title: "Bench press", exerciseTemplateID: "t1",
                sets: [HevySet(type: .normal, weightKg: 50, reps: 8)])])
        let application = Application(router: composition.router)
        try await application.test(.router) { client in
            try await client.execute(uri: "/dev/hevy/exercise-templates", method: .put,
                headers: [.authorization: secret, .contentType: "application/json"],
                body: ByteBuffer(bytes: try FixtureCodec.encode([template]))) { response in
                #expect(response.status == .ok)
            }
            try await client.execute(uri: "/dev/hevy/workouts", method: .post,
                headers: [.authorization: secret, .contentType: "application/json"],
                body: ByteBuffer(bytes: try FixtureCodec.encode(workout))) { response in
                #expect(response.status == .ok)
            }
            #expect(try await stores.skillXP.totals(for: .owner).allSatisfy { $0.earned == 0 })
            try await client.execute(uri: "/dev/sync", method: .post,
                headers: [.authorization: readKey]) { response in
                #expect(response.status == .unauthorized)
            }
            if racingWebhook {
                async let discovery: Void = client.execute(uri: "/dev/sync", method: .post,
                    headers: [.authorization: secret]) { response in
                    #expect(response.status == .ok)
                }
                async let delivery: Void = client.execute(uri: "/webhooks/hevy", method: .post,
                    headers: [.authorization: secret], body: ByteBuffer(string: #"{"workoutId":"withheld"}"#)) { response in
                    #expect(response.status == .ok)
                }
                _ = try await (discovery, delivery)
            } else {
                try await client.execute(uri: "/dev/sync", method: .post,
                    headers: [.authorization: secret]) { response in
                    #expect(response.status == .ok)
                }
            }
            await runner.drain()
            let outcome = try #require(try await stores.workoutOutcomes.unseen(limit: 10, for: .owner).outcomes.first)
            #expect(outcome.totalXP > 0)
            #expect(outcome.totalLevelAfter > outcome.totalLevelBefore)
            let totals = try await stores.skillXP.totals(for: .owner)
            #expect(abs(totals.reduce(0) { $0 + $1.total } - outcome.totalXP) < 0.000_001)
            try await client.execute(uri: "/skills", method: .get,
                headers: [.authorization: readKey]) { response in
                #expect(response.status == .ok)
                let skills = try JSONDecoder().decode(SkillsPayload.self, from: Data(response.body.readableBytesView))
                #expect(skills.totalLevel == outcome.totalLevelAfter)
            }
            // A later webhook and another source pass share the same receipt.
            try await client.execute(uri: "/webhooks/hevy", method: .post,
                headers: [.authorization: secret], body: ByteBuffer(string: #"{"workoutId":"withheld"}"#)) { response in
                #expect(response.status == .ok)
            }
            try await client.execute(uri: "/dev/sync", method: .post,
                headers: [.authorization: secret]) { response in
                #expect(response.status == .ok)
            }
            await runner.drain()
            #expect(try await stores.workoutOutcomes.unseen(limit: 10, for: .owner).outcomes == [outcome])
            #expect(try await stores.skillXP.totals(for: .owner) == totals)
        }
        let counts = try await database.writer.read { db in
            (try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM xp_award WHERE kind = 'earned'") ?? -1,
             try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM game_event") ?? -1)
        }
        #expect(counts.0 == 1)
        #expect(counts.1 == 1)
    }

    @Test("Fixture pages use stable ID order and enforce the source page bound")
    func fixturePagination() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("qa-import-pages-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let stash = FixtureStash(directory: root)
        #expect(try stash.workouts(page: 1, pageSize: 2).pageCount == 0)
        for id in ["c", "a", "b"] { try stash.store(HevyWorkout(id: id)) }
        let page = try stash.workouts(page: 1, pageSize: 2)
        #expect(page.pageCount == 2)
        #expect(page.items.map(\.id) == ["a", "b"])
        #expect(try stash.workouts(page: 2, pageSize: 2).items.map(\.id) == ["c"])
        #expect(try stash.workouts(page: Int.max, pageSize: 2).items.isEmpty)
        #expect(throws: HevyError.self) { try stash.workouts(page: 1, pageSize: 11) }
    }
}
