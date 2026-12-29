import Foundation
import GRDB
import HevyKit
import Hummingbird
import HummingbirdTesting
import IronroadCore
import IronroadServer
import Testing

@testable import IronroadPersistence

@Suite("Body mass in the real server composition")
struct BodyMassCompositionTests {
    @Test("POST mean feeds production ingestion, provenance, standards and the current Stats receipt", arguments: ["weight_reps", "reps_only"])
    func actualRoutesFeedTheSameDatedMass(_ type: String) async throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("mass-composition-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let db = try IronroadDatabase(path: directory.appendingPathComponent("body.sqlite").path)
        let template = HevyExerciseTemplate(id: "body-bench", title: "Barbell Bench Press", type: type,
            primaryMuscleGroup: .chest, secondaryMuscleGroups: [], isCustom: false)
        let workout = HevyWorkout(id: "body-route-workout", startTime: "2027-01-15T07:30:00Z", endTime: "2027-01-15T08:00:00Z",
            exercises: [.init(title: "Barbell Bench Press", exerciseTemplateID: template.id,
                sets: Array(repeating: .init(type: .normal, weightKg: type == "reps_only" ? nil : 32, reps: 8), count: 3))])
        let stores = SQLiteStoreSet(database: db, user: .owner, energyXPDeadlinePolicy: .default,
            workoutXPFinalizationPolicy: .immediateNeutral, now: { now },
            projectionBodyMassResolver: { _, _, _ in 100 }, refreshExerciseTemplates: { [template] })
        let settings = ServerSettings(webhookSecret: "hook-test-7cd8574a", webhookPath: "/webhooks/hevy",
            readAPIKey: "read-key-8f2b41c07e9d4a6583ba1e7c9d05f3a2",
            appWriteAPIKey: "write-key-4f9c61a3e28d47b6a05e2c7d91f84b30",
            notificationWriteAPIKey: "notify-key-5a7d82c4f19e46b308d7c2a91e64f8b3",
            bodyMassKilograms: 100, failedIngestRetryInterval: .seconds(300),
            energyXPDeadlinePolicy: .default, archiveDirectory: directory.appendingPathComponent("archive"),
            activityScoringEnabled: true)
        let composition = try await ServerComposition.build(stores: stores.stores, settings: settings,
            fetchWorkout: { _ in workout }, currentUser: SingleOwnerUserResolver(), now: { now },
            logger: .init(label: "test.body-mass-composition"))
        let runner = composition.runner
        let readKey = try #require(settings.readAPIKey)
        let writeKey = try #require(settings.appWriteAPIKey)
        try await Application(router: composition.router).test(.router) { client in
            for (id, mass, ago) in [(1, 70.0, 2.0), (2, 90.0, 1.0)] {
                let reading = BodyMassReadingRequest(readingID: String(format: "mass-00000000-0000-0000-0000-%012d", id),
                    kilograms: mass, measuredAt: now.addingTimeInterval(-ago * 86_400), source: .manual)
                try await client.execute(uri: "/body-mass", method: .post, headers: [.authorization: writeKey],
                    body: ByteBuffer(bytes: APIJSONCoding.encode(reading))) { response in
                    #expect(response.status == .ok)
                    let receipt = try APIJSONCoding.decode(BodyMassReceiptPayload.self, from: Data(buffer: response.body))
                    #expect(!receipt.duplicate && !receipt.replayed)
                    #expect(receipt.measuredAt == reading.measuredAt)
                }
            }
            try await client.execute(uri: "/body-mass", method: .get, headers: [.authorization: readKey]) { response in
                #expect(response.status == .ok)
                let state = try APIJSONCoding.decode(BodyMassStatePayload.self, from: Data(buffer: response.body))
                #expect(state.averageKilograms == 80)
                #expect(state.latest?.kilograms == 90)
                #expect(state.asOf == now)
            }
            try await client.execute(uri: "/webhooks/hevy", method: .post, headers: [.authorization: settings.webhookSecret],
                body: ByteBuffer(string: #"{"workoutId":"body-route-workout"}"#)) { response in
                #expect(response.status == .ok)
            }
            await runner.drain()
            let skills = try await client.execute(uri: "/skills", method: .get, headers: [.authorization: readKey]) { response in
                #expect(response.status == .ok)
                return try APIJSONCoding.decode(SkillsPayload.self, from: Data(buffer: response.body))
            }
            let chest = try #require(skills.skills.first { $0.skill == "chest" })
            #expect(chest.totalXP > 0)
            if type == "weight_reps" {
                #expect(abs(chest.totalXP - 2367.3102604681) < 1e-8)
                #expect(chest.level == 14)
            }
            let page = try await client.execute(uri: "/outcomes?state=unseen", method: .get, headers: [.authorization: readKey]) { response in
                return try APIJSONCoding.decode(WorkoutOutcomeListPayload.self, from: Data(buffer: response.body))
            }
            let outcome = try #require(page.outcomes.first)
            #expect(outcome.schemaVersion == 2)
            #expect(outcome.totalLevelAfter == skills.totalLevel)
            #expect(outcome.totalXP == chest.totalXP)
        }
        try await db.writer.read { db in
            let json = try #require(try String.fetchOne(db, sql: "SELECT input_json FROM workout_scoring_input WHERE workout_id = 'body-route-workout'"))
            let input = try JSONDecoder().decode(WorkoutScoringInput.self, from: Data(json.utf8))
            #expect(input.bodyMassAtIngestKilograms == 80)
            #expect(input.exercises.first?.sets.first?.effectiveLoadAtIngest == (type == "reps_only" ? 80 : 32))
        }
        if type == "weight_reps" {
            let report = try await stores.strengthStandards.strengthStandards(for: .owner)
            let bench = try #require(report.standards.first { $0.bodyMassSource == "measured" })
            #expect(bench.bestLift?.bodyMassKilograms == 80)
        }
        // A fresh store graph over the same disk retains readings and runs.
        let reopened = try IronroadDatabase(path: directory.appendingPathComponent("body.sqlite").path)
        let provider = SQLiteBodyMassProvider(database: reopened, configured: { _, _, _ in 100 })
        #expect(try await provider.bodyMass(on: now, for: .owner)?.kilograms == 80)
    }
}
