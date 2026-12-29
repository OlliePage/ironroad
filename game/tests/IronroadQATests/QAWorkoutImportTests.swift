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
    @Test("Late source discovery with dated mass agrees with chronological ingest and keeps original receipts on retry")
    func lateDiscoveryAgreesWithChronologicalScoring() async throws {
        #expect(ScoringVersion.current.strengthExponent == 0.5, "This is the completed S2 scoring contract")
        let chronological = try await discoveryScenario(lateOlderWorkout: false)
        let late = try await discoveryScenario(lateOlderWorkout: true)
        #expect(late == chronological)
    }

    private func discoveryScenario(lateOlderWorkout: Bool) async throws -> DiscoveryProjection {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("qa-late-import-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let connection = Date(timeIntervalSince1970: 1_800_000_000)
        let clock = try QAClock(stateFile: root.appendingPathComponent("clock.json"), wallClock: { connection })
        let stash = FixtureStash(directory: root.appendingPathComponent("stash"))
        let database = try IronroadDatabase.inMemory()
        // Deliberately differs from both dated readings. A composition that
        // accidentally uses configured/current mass cannot pass the audit checks.
        let fallbackMass = 60.0
        let stores = SQLiteStoreSet(database: database, user: .owner,
            energyXPDeadlinePolicy: .default, workoutXPFinalizationPolicy: .immediateNeutral,
            now: clock.now, projectionBodyMassResolver: { _, _, _ in fallbackMass },
            refreshExerciseTemplates: stash.refreshExerciseTemplates)
        let secret = "qa-late-source-webhook-secret-at-least-32"
        let readKey = "qa-late-source-read-key-at-least-32"
        let writeKey = "qa-late-source-write-key-at-least-32"
        let settings = ServerSettings(webhookSecret: secret, webhookPath: "/webhooks/hevy",
            readAPIKey: readKey, appWriteAPIKey: writeKey,
            bodyMassKilograms: fallbackMass, failedIngestRetryInterval: .seconds(300),
            energyXPDeadlinePolicy: .default, archiveDirectory: root.appendingPathComponent("archive"),
            workoutImportIntervalSeconds: 0, activityScoringEnabled: true)
        let composition = try await ServerComposition.build(stores: stores.stores, settings: settings,
            fetchWorkout: stash.fetchWorkout, currentUser: SingleOwnerUserResolver(),
            fetchWorkouts: { try stash.workouts(page: $0, pageSize: $1) },
            now: clock.now, logger: Logger(label: "test.qa.late-import"))
        let runner = composition.runner
        QADevRoutes.mount(on: composition.router, clock: clock, stash: stash,
            ingestLedger: stores.ingestLedger, energyXPTimeouts: stores.workoutEnergyXP,
            sweepBatchLimit: WorkoutEnergyXPDeadlinePolicy.default.scanBatchLimit,
            authenticator: WebhookAuthenticator(expectedHeader: secret),
            workoutImport: composition.workoutImport, projection: stores.projection,
            scoringProcessor: composition.scoringProcessor, workoutHistory: stores.workoutHistory)

        let formatter = ISO8601DateFormatter()
        func workout(_ id: String, day: Double, kilograms: Double) -> HevyWorkout {
            let end = connection.addingTimeInterval(day * 86_400)
            return HevyWorkout(id: id, title: "Dated source fixture",
                startTime: formatter.string(from: end.addingTimeInterval(-1_800)),
                endTime: formatter.string(from: end), exercises: [
                    HevyExercise(title: "Bench press", exerciseTemplateID: "dated-bench", sets: [
                        HevySet(type: .normal, weightKg: kilograms, reps: 8)
                    ])
                ])
        }
        let older = workout("late-older", day: 2, kilograms: 200)
        let newer = workout("late-newer", day: 12, kilograms: 100)
        let ordered = lateOlderWorkout ? [newer, older] : [older, newer]

        return try await Application(router: composition.router).test(.router) { client in
            // Complete an empty bootstrap before either fixture exists. Both
            // workouts end AFTER this durable boundary; this test does not
            // expand bootstrap policy to import arbitrary old history.
            try await client.execute(uri: "/dev/sync", method: .post,
                headers: [.authorization: secret]) { response in #expect(response.status == .ok) }
            let connected = try #require(try await stores.workoutImport.state(for: .owner))
            #expect(connected.connectedAt == connection && connected.bootstrapCompletedAt == connection)
            #expect(connected.bootstrapWorkoutID == nil)
            #expect(try await stores.skillXP.totals(for: .owner).allSatisfy { $0.total == 0 })
            _ = try clock.advance(by: 20 * 86_400)

            for (suffix, day, kilograms) in [("001", 1.0, 80.0), ("002", 11.0, 100.0)] {
                let reading = BodyMassReadingRequest(readingID: "mass-00000000-0000-4000-8000-000000000" + suffix,
                    kilograms: kilograms, measuredAt: connection.addingTimeInterval(day * 86_400), source: .manual)
                try await client.execute(uri: "/body-mass", method: .post,
                    headers: [.authorization: writeKey, .contentType: "application/json"],
                    body: ByteBuffer(bytes: APIJSONCoding.encode(reading))) { response in
                    #expect(response.status == .ok)
                    let receipt = try APIJSONCoding.decode(BodyMassReceiptPayload.self, from: Data(response.body.readableBytesView))
                    #expect(!receipt.duplicate && receipt.kilograms == kilograms)
                }
            }
            let template = HevyExerciseTemplate(id: "dated-bench", title: "Bench press", type: "weight_reps",
                primaryMuscleGroup: .chest, secondaryMuscleGroups: [.triceps], isCustom: false)
            try await client.execute(uri: "/dev/hevy/exercise-templates", method: .put,
                headers: [.authorization: secret, .contentType: "application/json"],
                body: ByteBuffer(bytes: FixtureCodec.encode([template]))) { response in #expect(response.status == .ok) }
            var initiallyScoredNewerXP: Double?
            for (index, workout) in ordered.enumerated() {
                try await client.execute(uri: "/dev/hevy/workouts", method: .post,
                    headers: [.authorization: secret, .contentType: "application/json"],
                    body: ByteBuffer(bytes: FixtureCodec.encode(workout))) { response in #expect(response.status == .ok) }
                try await client.execute(uri: "/dev/sync", method: .post,
                    headers: [.authorization: secret]) { response in #expect(response.status == .ok) }
                await runner.drain()
                if lateOlderWorkout && index == 0 {
                    initiallyScoredNewerXP = try await database.writer.read { db in
                        try Double.fetchOne(db, sql: "SELECT xp FROM xp_event WHERE user_id = 'owner' AND workout_id = 'late-newer' AND skill = 'chest' AND kind = 'earned'")
                    }
                }
            }
            let facts: [String: WorkoutScoringInput] = try await database.writer.read { db in
                let rows = try Row.fetchAll(db, sql: "SELECT workout_id, input_json FROM workout_scoring_input WHERE user_id = 'owner' ORDER BY workout_id")
                return try Dictionary(uniqueKeysWithValues: rows.map { row in
                    let id: String = row["workout_id"]
                    let json: String = row["input_json"]
                    return (id, try JSONDecoder().decode(WorkoutScoringInput.self, from: Data(json.utf8)))
                })
            }
            #expect(facts.count == 2)
            for (id, input) in facts {
                #expect(input.bodyMassAtIngestKilograms == (id == "late-older" ? 80 : 100))
            }
            let baseline = try await discoveryProjection(database, client: client, readKey: readKey)
            #expect(baseline.earned.count == 4 && baseline.sets.count == 4 && baseline.bests.count == 1)
            #expect(baseline.stats.totalLevel > 15)
            if lateOlderWorkout {
                #expect(try #require(initiallyScoredNewerXP) != #require(baseline.earned["late-newer/chest"]),
                        "The stronger older source must actually reprice the already committed later set")
            }
            let originals = try await stores.workoutOutcomes.unseen(limit: 20, for: .owner).outcomes
            #expect(originals.count == 2 && Set(originals.map(\.sourceWorkoutID)) == ["late-older", "late-newer"])
            let identityRows = try await originalDiscoveryRows(database)

            // The same source contents can be deliberately revalidated once;
            // retrying that stable revision is then an explicit no-op. Actual
            // changed/deleted source behavior is covered by composedProjection.
            for workoutID in ["late-older", "late-newer"] {
                let revision = QAProjectionRevisionRequest(workoutID: workoutID, revisionID: "recheck-" + workoutID, kind: .updated)
                for repeated in [false, true] {
                    try await client.execute(uri: "/dev/projection/revision", method: .post,
                        headers: [.authorization: secret, .contentType: "application/json"],
                        body: ByteBuffer(bytes: JSONEncoder().encode(revision))) { response in
                        #expect(response.status == .ok)
                        let receipt = try JSONDecoder().decode(QAProjectionRevisionPayload.self, from: Data(response.body.readableBytesView))
                        #expect(receipt.applied == !repeated && (receipt.run == nil) == repeated)
                    }
                }
                try await client.execute(uri: "/webhooks/hevy", method: .post,
                    headers: [.authorization: secret], body: ByteBuffer(string: "{\"workoutId\":\"\(workoutID)\"}")) { response in
                    #expect(response.status == .ok)
                }
            }
            for _ in 0..<2 {
                try await client.execute(uri: "/dev/sync", method: .post,
                    headers: [.authorization: secret]) { response in #expect(response.status == .ok) }
                await runner.drain()
            }
            #expect(try await discoveryProjection(database, client: client, readKey: readKey) == baseline)
            #expect(try await originalDiscoveryRows(database) == identityRows)
            #expect(try await stores.workoutOutcomes.unseen(limit: 20, for: .owner).outcomes == originals)
            #expect(try await stores.workoutOutcomes.unseen(limit: 20, for: .owner).items.count == 2,
                    "Unchanged source revalidation does not create a correction")
            let status = try await stores.workoutImport.status(configured: true, for: .owner)
            #expect(status.connectedAt == connection && status.bootstrapWorkoutID == nil)
            #expect(status.queuedCount == 0 && status.processingCount == 0 && status.failedCount == 0)
            #expect(status.lastSuccessfulImportAt == clock.current())
            return baseline
        }
    }

    private struct DiscoveryProjection: Sendable, Equatable {
        let stats: SkillsPayload
        let earned: [String: Double]
        let sets: [String: Double]
        let bests: [String: LiftingXP.RollingBest]
    }

    private func discoveryProjection(_ database: IronroadDatabase, client: any TestClientProtocol,
                                     readKey: String) async throws -> DiscoveryProjection {
        let stats = try await client.execute(uri: "/skills", method: .get,
            headers: [.authorization: readKey]) { response in
            #expect(response.status == .ok)
            return try JSONDecoder().decode(SkillsPayload.self, from: Data(response.body.readableBytesView))
        }
        return try await database.writer.read { db in
            let earned = try Row.fetchAll(db, sql: "SELECT workout_id, skill, xp FROM xp_event WHERE user_id = 'owner' AND kind = 'earned'")
            let sets = try Row.fetchAll(db, sql: "SELECT workout_id, exercise_index, set_index, skill, xp FROM workout_set_xp WHERE user_id = 'owner'")
            let bests = try Row.fetchAll(db, sql: "SELECT exercise_id, peak, reference_value, last_observation FROM rolling_best WHERE user_id = 'owner'")
            return DiscoveryProjection(stats: stats,
                earned: Dictionary(uniqueKeysWithValues: earned.map { ("\($0["workout_id"] as String)/\($0["skill"] as String)", $0["xp"] as Double) }),
                sets: Dictionary(uniqueKeysWithValues: sets.map { ("\($0["workout_id"] as String)/\($0["exercise_index"] as Int)/\($0["set_index"] as Int)/\($0["skill"] as String)", $0["xp"] as Double) }),
                bests: Dictionary(uniqueKeysWithValues: bests.map { ($0["exercise_id"] as String,
                    LiftingXP.RollingBest(peak: $0["peak"], referenceValue: $0["reference_value"],
                                         lastObservation: Date(timeIntervalSince1970: $0["last_observation"]))) }))
        }
    }

    private func originalDiscoveryRows(_ database: IronroadDatabase) async throws -> [String: [String]] {
        try await database.writer.read { db in
            try Dictionary(uniqueKeysWithValues: ["xp_award", "game_event", "game_event_skill_award", "game_event_progression",
                "game_event_presentation", "event_receipt", "push_delivery", "recovery_energy_xp_outcome"].map {
                ($0, try Row.fetchAll(db, sql: "SELECT * FROM \($0) ORDER BY rowid").map(\.description))
            })
        }
    }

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
            workoutImportIntervalSeconds: 0, activityScoringEnabled: true)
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
