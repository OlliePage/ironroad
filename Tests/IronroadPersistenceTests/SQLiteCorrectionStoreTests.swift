import Foundation
import GRDB
import Hummingbird
import HummingbirdTesting
import IronroadCore
@testable import IronroadServer
import Testing
@testable import IronroadPersistence

@Suite("SQLite correction inbox")
struct SQLiteCorrectionStoreTests {
    private let instant = Date(timeIntervalSince1970: 30_000)

    @Test("The existing delivery worker drains per-skill notices and neutral corrections with stored copy")
    func workerDrainsCorrectionAndWorkout() async throws {
        let database = try IronroadDatabase.inMemory()
        try await register(database: database)
        let workoutID = "evt_70707070707070707070707070707070"
        try await NotificationPersistenceTestSupport.score(database: database, workoutID: "push-original", eventID: workoutID)
        _ = try await NotificationPersistenceTestSupport.finalize(database: database, workoutID: "push-original",
                                                                 finalizedAt: instant, deliveryCreationEnabled: true)
        let correctionID = try await seed(database: database, key: "push-correction", at: instant, deliveryCreationEnabled: true)
        let provider = CorrectionRecordingProvider()
        let worker = PushDeliveryService(outbox: SQLiteProgressionNotificationOutbox(database: database), provider: provider,
            constants: .default, retryPolicy: .init(jitter: { 0 }), now: { instant },
            sleep: { _ in throw CancellationError() }, shutdownSleep: { _ in })
        try await worker.run()
        let sent = await provider.sent
        #expect(Set(sent.map(\.eventID)) == [workoutID, correctionID])
        let corrected = try #require(sent.first { $0.eventID == correctionID })
        #expect(corrected.presentation == (try await SQLiteGameEventStore(database: database).correction(eventID: correctionID, for: .owner))?.presentation)
        #expect(corrected.presentation.title == "Stats updated")
        let states = try await database.writer.read { db in
            (try String.fetchAll(db, sql: "SELECT state FROM level_up_push_delivery"),
             try String.fetchAll(db, sql: "SELECT state FROM correction_push_delivery"),
             try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM push_delivery"))
        }
        #expect(states.0 == ["accepted"] && states.1 == ["accepted"] && states.2 == 0)
        let raised = try #require(sent.first { $0.eventID == workoutID })
        #expect(raised.levelUpNotification?.subject == .skill(.chest))
        #expect(raised.presentation.title == "Congratulations!")
        #expect(corrected.levelUpNotification == nil)
    }

    @Test("A failed neutral correction contributes to the shared dead-letter monitor")
    func correctionDeadLetterMonitoring() async throws {
        let database = try IronroadDatabase.inMemory()
        try await register(database: database)
        _ = try await seed(database: database, key: "monitored", at: instant, deliveryCreationEnabled: true)
        let outbox = SQLiteProgressionNotificationOutbox(database: database)
        let claim = try #require(try await outbox.claimDue(at: instant, limit: 20, leaseTTL: 30).first)
        #expect(claim.levelUpNotification == nil)
        #expect(try await outbox.complete(claim, result: .permanentFailure(reason: "test_failure"), at: instant, retryAt: nil) == .applied)
        let measured = try await SQLiteMonitoringStore(database: database).measure(at: instant, for: .owner)
        #expect(measured.deadLetterPushes == 1)
    }

    @Test("Correction lease reclamation rejects an old worker and respects retry deadlines")
    func correctionLeaseAndRetry() async throws {
        let database = try IronroadDatabase.inMemory()
        try await register(database: database)
        _ = try await seed(database: database, key: "lease", at: instant, deliveryCreationEnabled: true)
        let outbox = SQLiteCorrectionNotificationOutbox(database: database)
        let first = try #require(try await outbox.claimDue(at: instant, limit: 20, leaseTTL: 30).first)
        #expect(try await outbox.claimDue(at: instant.addingTimeInterval(29), limit: 20, leaseTTL: 30).isEmpty)
        let reclaimed = try #require(try await outbox.claimDue(at: instant.addingTimeInterval(30), limit: 20, leaseTTL: 30).first)
        #expect(first.leaseID != reclaimed.leaseID && reclaimed.attempt == 2)
        #expect(try await outbox.complete(first, result: .accepted, at: instant.addingTimeInterval(31), retryAt: nil) == .staleLease)
        #expect(try await outbox.complete(reclaimed, result: .retryable(reason: "temporary", retryAfter: nil),
            at: instant.addingTimeInterval(31), retryAt: instant.addingTimeInterval(40)) == .applied)
        #expect(try await outbox.claimDue(at: instant.addingTimeInterval(39), limit: 20, leaseTTL: 30).isEmpty)
        let retried = try #require(try await outbox.claimDue(at: instant.addingTimeInterval(40), limit: 20, leaseTTL: 30).first)
        #expect(retried.attempt == 3 && retried.presentation == first.presentation && retried.apnsID == first.apnsID)
        #expect(try await outbox.complete(retried, result: .accepted, at: instant.addingTimeInterval(41), retryAt: nil) == .applied)
    }

    @Test("Disabled delivery creation or level notifications retain the inbox without an alert")
    func correctionDeliveryGates() async throws {
        let database = try IronroadDatabase.inMemory()
        try await register(database: database)
        _ = try await seed(database: database, key: "gate", at: instant)
        try await database.writer.write { db in try db.execute(sql: "UPDATE notification_preference SET level_ups = 0 WHERE user_id = 'owner'") }
        _ = try await seed(database: database, key: "preference", at: instant, deliveryCreationEnabled: true)
        #expect(try await SQLiteGameEventStore(database: database).unseen(limit: 20, for: .owner).unseenCount == 2)
        #expect(try await SQLiteCorrectionNotificationOutbox(database: database).claimDue(at: instant, limit: 20, leaseTTL: 30).isEmpty)
    }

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

    private func register(database: IronroadDatabase) async throws {
        let result = try await SQLiteDevicePushRegistrationStore(database: database).register(
            installationID: "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa", platform: .ios, environment: .sandbox,
            token: PushToken(hexadecimal: "01020304"), expectedRevision: nil, appVersion: "1", at: instant, for: .owner)
        guard case .updated = result else { throw PushContractError.unavailable }
    }
}

private struct NoCorrectionProcessor: WorkoutProcessor {
    func process(workoutID: String) async throws {}
}

private actor CorrectionRecordingProvider: PushProvider {
    var sent: [ClaimedPushDelivery] = []
    func send(_ delivery: ClaimedPushDelivery) -> PushDeliveryResult {
        sent.append(delivery)
        return .accepted
    }
}
