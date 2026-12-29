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

@Suite("QA projection routes")
struct QAProjectionRouteTests {
    private static let secret = "qa-projection-webhook-secret-at-least-32"

    @Test("Real QA replay and revisions preserve identity, refuse invalid writes and update current Stats")
    func composedProjection() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("qa-projection-live-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let clock = try QAClock(stateFile: root.appendingPathComponent("clock.json"), wallClock: { now })
        let stash = FixtureStash(directory: root.appendingPathComponent("stash"))
        let database = try IronroadDatabase.inMemory()
        let configuredMass = 80.0
        let stores = SQLiteStoreSet(database: database, user: .owner,
            energyXPDeadlinePolicy: .default, workoutXPFinalizationPolicy: .immediateNeutral,
            now: clock.now, projectionBodyMassResolver: { _, _, _ in configuredMass },
            refreshExerciseTemplates: stash.refreshExerciseTemplates)
        let settings = ServerSettings(webhookSecret: Self.secret, webhookPath: "/webhooks/hevy",
            readAPIKey: "qa-projection-read-key-at-least-32", appWriteAPIKey: "qa-projection-write-key-at-least-32",
            bodyMassKilograms: configuredMass, failedIngestRetryInterval: .seconds(300),
            energyXPDeadlinePolicy: .default, archiveDirectory: root.appendingPathComponent("archive"),
            workoutImportIntervalSeconds: 0, activityScoringEnabled: true)
        let composition = try await ServerComposition.build(stores: stores.stores, settings: settings,
            fetchWorkout: stash.fetchWorkout, currentUser: SingleOwnerUserResolver(), now: clock.now,
            logger: Logger(label: "test.qa.projection"))
        QADevRoutes.mount(on: composition.router, clock: clock, stash: stash,
            ingestLedger: stores.ingestLedger, energyXPTimeouts: stores.workoutEnergyXP,
            sweepBatchLimit: WorkoutEnergyXPDeadlinePolicy.default.scanBatchLimit,
            authenticator: WebhookAuthenticator(expectedHeader: Self.secret),
            projection: stores.projection, scoringProcessor: composition.scoringProcessor,
            workoutHistory: stores.workoutHistory)
        try stash.storeExerciseTemplates([HevyExerciseTemplate(id: "bench", title: "Bench press",
            type: "weight_reps", primaryMuscleGroup: .chest, secondaryMuscleGroups: [.triceps], isCustom: false)])
        let formatter = ISO8601DateFormatter()
        let start = formatter.string(from: now.addingTimeInterval(-3_600))
        let end = formatter.string(from: now.addingTimeInterval(-60))
        @Sendable func workout(reps: Int) -> HevyWorkout {
            HevyWorkout(id: "workout-1", title: "Bench", startTime: start, endTime: end,
                exercises: [HevyExercise(title: "Bench", exerciseTemplateID: "bench",
                    sets: [HevySet(type: .normal, weightKg: 50, reps: Double(reps))])])
        }
        try stash.store(workout(reps: 8))
        try await composition.scoringProcessor.process(workoutID: "workout-1")
        let original = try #require(try await stores.workoutOutcomes.unseen(limit: 10, for: .owner).outcomes.first)
        let originalTotals = try await stores.skillXP.totals(for: .owner)
        let initialRuns = try await database.writer.read { db in try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM projection_run") }
        try await Application(router: composition.router).test(.router) { client in
            for (path, body, expected) in [
                ("replay", #"{"reason":"hevy_edit"}"#, HTTPResponse.Status.badRequest),
                ("replay", #"{"reason":"dev_replay","fromWorkoutID":"absent"}"#, .badRequest),
                ("revision", #"{"workoutID":"workout-1","revisionID":"bad/id","kind":"updated"}"#, .badRequest),
                ("revision", #"{"workoutID":"workout-1","revisionID":"edit-1","kind":"unknown"}"#, .badRequest),
                ("replay", String(repeating: "x", count: 2_049), .contentTooLarge)
            ] {
                try await client.execute(uri: "/dev/projection/" + path, method: .post,
                    headers: [.authorization: Self.secret], body: ByteBuffer(string: body)) { response in
                    #expect(response.status == expected)
                }
            }
            #expect(try await stores.skillXP.totals(for: .owner) == originalTotals)
            #expect(try await database.writer.read { db in try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM projection_run") } == initialRuns)
            try await client.execute(uri: "/dev/projection/replay", method: .post,
                headers: [.authorization: Self.secret],
                body: ByteBuffer(string: #"{"reason":"dev_replay","fromWorkoutID":"workout-1"}"#)) { response in
                #expect(response.status == .ok)
                let receipt = try JSONDecoder().decode(ProjectionRunPayload.self, from: Data(response.body.readableBytesView))
                #expect(receipt.workoutsReplayed == 1)
                #expect(receipt.levelsChanged.isEmpty)
            }
            #expect(try await stores.skillXP.totals(for: .owner) == originalTotals)
            try stash.store(workout(reps: 18))
            for repeated in [false, true] {
                try await client.execute(uri: "/dev/projection/revision", method: .post,
                    headers: [.authorization: Self.secret], body: ByteBuffer(string:
                        #"{"workoutID":"workout-1","revisionID":"edit-1","kind":"updated"}"#)) { response in
                    #expect(response.status == .ok)
                    let receipt = try JSONDecoder().decode(QAProjectionRevisionPayload.self, from: Data(response.body.readableBytesView))
                    #expect(receipt.applied == !repeated)
                    #expect((receipt.run == nil) == repeated)
                }
            }
            #expect(try await stores.skillXP.totals(for: .owner) != originalTotals)
            // An immutable terminal earned-XP receipt is never rewritten by edits.
            #expect(try await stores.workoutOutcomes.outcome(eventID: original.id, for: .owner) == original)
            try await client.execute(uri: "/dev/projection/revision", method: .post,
                headers: [.authorization: Self.secret], body: ByteBuffer(string:
                    #"{"workoutID":"another-workout","revisionID":"edit-1","kind":"updated"}"#)) { response in
                #expect(response.status == .conflict)
            }
            try await client.execute(uri: "/dev/projection/revision", method: .post,
                headers: [.authorization: Self.secret], body: ByteBuffer(string:
                    #"{"workoutID":"workout-1","revisionID":"delete-1","kind":"deleted"}"#)) { response in
                #expect(response.status == .ok)
                let receipt = try JSONDecoder().decode(QAProjectionRevisionPayload.self, from: Data(response.body.readableBytesView))
                #expect(receipt.applied)
            }
            #expect(try await stores.skillXP.totals(for: .owner).allSatisfy { $0.total == 0 })
        }
    }

    @Test("Dev projection routes authenticate before parsing or component access", arguments: [
        "/dev/projection/replay", "/dev/projection/revision"
    ])
    func unavailable(path: String) async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("qa-projection-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let clock = try QAClock(stateFile: root.appendingPathComponent("clock.json"))
        let database = try IronroadDatabase.inMemory()
        let stores = SQLiteStoreSet(database: database, user: .owner,
            energyXPDeadlinePolicy: .default, refreshExerciseTemplates: { [] })
        let router = Router()
        QADevRoutes.mount(on: router, clock: clock, stash: FixtureStash(directory: root),
            ingestLedger: stores.ingestLedger, energyXPTimeouts: stores.workoutEnergyXP,
            sweepBatchLimit: WorkoutEnergyXPDeadlinePolicy.default.scanBatchLimit,
            authenticator: WebhookAuthenticator(expectedHeader: Self.secret))
        try await Application(router: router).test(.router) { client in
            try await client.execute(uri: path, method: .post,
                headers: [.authorization: "wrong"], body: ByteBuffer(string: "not json")) { response in
                #expect(response.status == .unauthorized)
            }
            try await client.execute(uri: path, method: .post,
                headers: [.authorization: Self.secret], body: ByteBuffer(string: "{}")) { response in
                #expect(response.status == .serviceUnavailable)
            }
        }
    }
}
