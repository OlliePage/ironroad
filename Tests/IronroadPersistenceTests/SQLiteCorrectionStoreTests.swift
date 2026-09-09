import Foundation
import GRDB
import Hummingbird
import HummingbirdTesting
import IronroadCore
import IronroadServer
import Testing
@testable import IronroadPersistence

@Suite("SQLite correction inbox")
struct SQLiteCorrectionStoreTests {
    private let instant = Date(timeIntervalSince1970: 30_000)

    @Test("One global page orders both kinds and preserves first-seen receipts across reopen")
    func combinedPageAndPersistentSeen() async throws {
        let path = NSTemporaryDirectory() + "correction-\(UUID().uuidString).sqlite"
        defer { try? FileManager.default.removeItem(atPath: path) }
        let database = try IronroadDatabase(path: path)
        let workoutID = "evt_10101010101010101010101010101010"
        try await NotificationPersistenceTestSupport.score(database: database, workoutID: "original", eventID: workoutID)
        let original = try await NotificationPersistenceTestSupport.finalize(database: database, workoutID: "original", finalizedAt: instant)
        let early = try await seed(database: database, key: "early", at: instant.addingTimeInterval(-1))
        let tied = try await seed(database: database, key: "tied", at: instant)
        let other = try UserID("other")
        _ = try await seed(database: database, key: "early", at: instant.addingTimeInterval(-2), user: other)
        let store = SQLiteGameEventStore(database: database)
        let first = try await store.unseen(limit: 1, for: .owner)
        #expect(first.items.map(\.id) == [early])
        #expect(first.outcomes.isEmpty && first.unseenCount == 3 && first.hasMore)
        let seenAt = instant.addingTimeInterval(10)
        let seen = try #require(try await store.markCorrectionSeen(eventID: early, at: seenAt, for: .owner))
        #expect(try await store.markCorrectionSeen(eventID: early, at: seenAt.addingTimeInterval(10), for: .owner) == seen)
        let next = try await store.unseen(limit: 2, for: .owner)
        #expect(next.items.map(\.id) == [workoutID, tied].sorted())
        #expect(next.outcomes.map(\.id) == [workoutID])
        #expect(next.unseenCount == 2 && !next.hasMore)
        #expect(try await store.outcome(eventID: workoutID, for: .owner) == original)
        #expect(try await store.correction(eventID: early, for: other) == nil)
        #expect(try await store.markCorrectionSeen(eventID: early, at: seenAt, for: other) == nil)
        let reopened = SQLiteGameEventStore(database: try IronroadDatabase(path: path))
        #expect(try await reopened.correction(eventID: early, for: .owner) == seen)
        await #expect(throws: WorkoutOutcomeStoreError.validation) {
            try await store.markCorrectionSeen(eventID: early, at: instant.addingTimeInterval(-10), for: .owner)
        }
    }

    @Test("Correction routes use actual SQLite rows and the existing exact credential scopes")
    func realCorrectionRoutes() async throws {
        let database = try IronroadDatabase.inMemory()
        let eventID = try await seed(database: database, key: "route", at: instant)
        let store = SQLiteGameEventStore(database: database)
        let ingest = WebhookIngestService(authenticator: WebhookAuthenticator(expectedHeader: "fixture-webhook"),
            ledger: InMemoryIngestLedger(), processor: NoCorrectionProcessor(), archive: InMemoryRawBodyArchive(), runner: ImmediateBackgroundRunner())
        let now = instant.addingTimeInterval(10)
        let app = Application(router: WebhookRouter.build(ingest: ingest, webhookPath: "/webhooks/hevy",
            xpStore: SQLiteSkillXPStore(database: database), readAPIKey: "fixture-read", appWriteAPIKey: "fixture-write",
            notificationWriteAPIKey: "fixture-notify", workoutOutcomes: store, now: { now }))
        try await app.test(.router) { client in
            try await client.execute(uri: "/outcomes?state=unseen&limit=1", method: .get, headers: [.authorization: "fixture-read"]) { response in
                #expect(response.status == .ok)
                let page = try APIJSONCoding.decode(WorkoutOutcomeListPayload.self, from: Data(buffer: response.body))
                #expect(page.items.map(\.id) == [eventID] && page.outcomes.isEmpty && page.unseenCount == 1)
            }
            try await client.execute(uri: "/outcomes/\(eventID)", method: .get, headers: [.authorization: "fixture-read"]) { response in
                #expect(response.status == .ok)
                let value = try APIJSONCoding.decode(CorrectionOutcomePayload.self, from: Data(buffer: response.body))
                #expect(value.cause == .hevyEdit && value.skills.map(\.levelChange) == [-1])
                #expect(value.presentation.actionIdentifier == .viewLevels)
            }
            for key in ["fixture-read", "fixture-write", "fixture-webhook"] {
                try await client.execute(uri: "/outcomes/\(eventID)/seen", method: .post,
                    headers: [.authorization: key, .contentType: "application/json"], body: ByteBuffer(string: #"{"schemaVersion":1}"#)) { response in
                    #expect(response.status == .unauthorized)
                }
            }
            for _ in 0..<2 {
                try await client.execute(uri: "/outcomes/\(eventID)/seen", method: .post,
                    headers: [.authorization: "fixture-notify", .contentType: "application/json"], body: ByteBuffer(string: #"{"schemaVersion":1}"#)) { response in
                    #expect(response.status == .ok)
                    let value = try APIJSONCoding.decode(CorrectionOutcomePayload.self, from: Data(buffer: response.body))
                    #expect(value.seenAt == now)
                }
            }
        }
        #expect(try await store.unseen(limit: 20, for: .owner).unseenCount == 0)
    }

    @Test("A corrupt stored correction fails the whole page instead of disappearing")
    func corruptionIsVisible() async throws {
        let database = try IronroadDatabase.inMemory()
        let eventID = try await seed(database: database, key: "corrupt", at: instant)
        try await database.writer.write { db in
            try db.execute(sql: "UPDATE correction_event SET skills_json = '[]' WHERE event_id = ?", arguments: [eventID])
        }
        await #expect(throws: WorkoutOutcomeStoreError.corruption) {
            try await SQLiteGameEventStore(database: database).unseen(limit: 20, for: .owner)
        }
    }

    @Test("Correction and workout deliveries retain separate parent foreign keys")
    func correctionForeignKeys() throws {
        let database = try IronroadDatabase.inMemory()
        let parents = try database.writer.read { db in
            (try String.fetchAll(db, sql: "SELECT DISTINCT \"table\" FROM pragma_foreign_key_list('correction_push_delivery')"),
             try String.fetchAll(db, sql: "SELECT DISTINCT \"table\" FROM pragma_foreign_key_list('push_delivery')"))
        }
        #expect(Set(parents.0) == ["correction_event", "device_push_registration"])
        #expect(Set(parents.1) == ["game_event", "device_push_registration"])
    }

    @discardableResult
    func seed(database: IronroadDatabase, key: String, at: Date, user: UserID = .owner,
              deliveryCreationEnabled: Bool = false) async throws -> String {
        try await database.writer.write { db in
            try db.execute(sql: """
                INSERT INTO projection_run (user_id, reason, started_at, finished_at, workouts_replayed, levels_changed_json)
                VALUES (?, 'hevy_edit', ?, ?, 1, '{"chest":{"before":2,"after":1}}')
                """, arguments: [user.rawValue, at.timeIntervalSince1970, at.timeIntervalSince1970])
            try recordCorrection(cause: .hevyEdit, causeKey: key, sourceWorkoutID: "source-\(key)",
                occurredAt: at, finalizedAt: at, runID: db.lastInsertedRowID,
                before: [.init(skill: .chest, earned: 100, granted: 0)], after: [.init(skill: .chest, earned: 0, granted: 0)],
                deliveryCreationEnabled: deliveryCreationEnabled, in: db, for: user)
            let eventID = try String.fetchOne(db, sql: "SELECT event_id FROM correction_event WHERE user_id = ? AND cause_key = ?", arguments: [user.rawValue, key])
            return try #require(eventID)
        }
    }
}

private struct NoCorrectionProcessor: WorkoutProcessor {
    func process(workoutID: String) async throws {}
}
