import Foundation
import GRDB
import Hummingbird
import HummingbirdTesting
import IronroadCore
import IronroadServer
import Testing

@testable import IronroadPersistence

/// Proves the real server composition, not a store in isolation: a Health
/// award posted to `POST /awards/derived` reaches `GET /outcomes`,
/// `GET /workouts/<id>` and `level_up_push_delivery` exactly the way a Hevy
/// workout does, wired through `SQLiteStoreSet` and `ServerComposition`
/// the way production actually assembles them. Pattern:
/// `BodyMassCompositionTests.swift:15-80`.
@Suite("A Health post in the real server composition")
struct HealthOutcomeCompositionTests {
    @Test("POST /awards/derived reaches /outcomes, /workouts/<id> and its pushes")
    func actualRouteOpensAndFinishesAHealthResult() async throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("health-outcome-composition-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let db = try IronroadDatabase(path: directory.appendingPathComponent("health.sqlite").path)

        // One iOS registration, inserted by SQL exactly as the schema
        // requires it (user_id defaults to 'owner', matching the single
        // owner user this composition resolves every request to).
        try await db.writer.write { db in
            try db.execute(
                sql: """
                    INSERT INTO device_push_registration
                        (installation_id, platform, environment, topic, token, revision, app_version, enabled, updated_at)
                    VALUES (?, 'ios', 'sandbox', 'uk.co.ollie.ironroad', ?, 1, '1.0', 1, ?)
                    """,
                arguments: ["aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa", Data([1]), now.timeIntervalSince1970]
            )
        }

        let stores = SQLiteStoreSet(database: db, user: .owner, energyXPDeadlinePolicy: .default,
            now: { now }, deliveryCreationEnabled: true, refreshExerciseTemplates: { [] })
        let settings = ServerSettings(webhookSecret: "hook-test-3f7a91c2", webhookPath: "/webhooks/hevy",
            readAPIKey: "read-key-9a3e71c5b8d4406fa2c8e6b7d5f19c34",
            appWriteAPIKey: "write-key-6c4e82b3f7a9401ab5d3c8f4e91a67d2",
            notificationWriteAPIKey: "notify-key-2b8f47e1a6c9403ea1d5c8b3f76e42a9",
            bodyMassKilograms: 100, failedIngestRetryInterval: .seconds(300),
            energyXPDeadlinePolicy: .default, archiveDirectory: directory.appendingPathComponent("archive"),
            activityScoringEnabled: true)
        let composition = try await ServerComposition.build(stores: stores.stores, settings: settings,
            fetchWorkout: { _ in throw CancellationError() }, currentUser: SingleOwnerUserResolver(), now: { now },
            logger: .init(label: "test.health-outcome-composition"))
        let runner = composition.runner
        let readKey = try #require(settings.readAPIKey)
        let writeKey = try #require(settings.appWriteAPIKey)

        let awardID = "derived-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2"
        let award = DerivedAwardRequest(awardID: awardID, source: "healthkit.mindful-minutes",
            skill: .prayer, xp: 600, occurredAt: now.addingTimeInterval(-60), formulaVersion: 1)

        try await Application(router: composition.router).test(.router) { client in
            for expectedDuplicate in [false, true] {
                try await client.execute(uri: "/awards/derived", method: .post, headers: [.authorization: writeKey],
                    body: ByteBuffer(bytes: APIJSONCoding.encode(award))) { response in
                    #expect(response.status == .ok)
                    let receipt = try APIJSONCoding.decode(DerivedAwardReceiptPayload.self, from: Data(buffer: response.body))
                    #expect(receipt.duplicate == expectedDuplicate)
                }
            }
            await runner.drain()

            let page = try await client.execute(uri: "/outcomes?state=unseen", method: .get, headers: [.authorization: readKey]) { response in
                #expect(response.status == .ok)
                return try APIJSONCoding.decode(WorkoutOutcomeListPayload.self, from: Data(buffer: response.body))
            }
            #expect(page.outcomes.count == 1)
            let outcome = try #require(page.outcomes.first)
            #expect(outcome.source == .healthKit)
            #expect(outcome.workoutID == awardID)
            #expect(outcome.workoutTitle == "Mindful minutes")

            try await client.execute(uri: "/workouts/\(awardID)", method: .get, headers: [.authorization: readKey]) { response in
                #expect(response.status == .ok)
                let workout = try JSONDecoder().decode(WorkoutDetailPayload.self, from: Data(buffer: response.body))
                #expect(workout.exercises.isEmpty)
                // The brief's `exercises.isEmpty && detailsAvailable` reads
                // wrong against the real intended behaviour:
                // `SQLiteWorkoutHistoryStore.workout(id:for:)` sets
                // `detailsAvailable: !isDerivedAward` on purpose (Decision 1
                // of the derived-awards plan — a derived award has no
                // exercise trace to open, so it is deliberately marked
                // unavailable, agreeing with the skill ledger's untraced
                // branch). A derived award's detail is therefore
                // `exercises.isEmpty && !detailsAvailable`.
                #expect(workout.detailsAvailable == false)
                // An app that has only the workout can open its result.
                #expect(workout.resultID == outcome.id)
            }

            let deliveryCount = try await db.writer.read { db in
                try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM level_up_push_delivery WHERE event_id = ?", arguments: [outcome.id])
            }
            let expectedNotices = try LevelUpNotificationContent.notices(for: outcome).count
            #expect(deliveryCount == expectedNotices)
        }
    }
}
