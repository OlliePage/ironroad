import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing

@testable import IronroadPersistence

@Suite("SQLite per-skill final-level notifications")
struct SQLitePerSkillNotificationTests {
    private let eventID = "evt_123456789abcdef0123456789abcdef0"
    private let at = Date(timeIntervalSince1970: 30_000)

    @Test("Two skill increases fan out per own device while XP and the canonical receipt stay singular")
    func perSkillPerDeviceAndReplay() async throws {
        let database = try IronroadDatabase.inMemory()
        try await register(database, platform: .ios)
        try await register(database, platform: .watchos)
        try await register(database, platform: .ios, user: UserID("someone-else"))
        let outcome = try await scoreAndFinalize(database)
        let before = try APIJSONCoding.encode(outcome)
        #expect(outcome.totalXP == Double(LevelCurve.xp(forLevel: 30) + LevelCurve.xp(forLevel: 2)))
        let counts = try await counts(database)
        #expect(counts == [1, 2, 1, 1, 3, 6, 0])
        let claims = try await SQLiteProgressionNotificationOutbox(database: database)
            .claimDue(at: at, limit: 20, leaseTTL: 30)
        #expect(claims.count == 6)
        #expect(Set(claims.map(\.apnsID)).count == 6)
        #expect(Set(claims.map(\.deliveryID)).count == 6)
        #expect(Set(claims.map(\.eventID)) == [eventID])
        #expect(Set(claims.map(\.collapseID)) == [eventID + ".level.chest", eventID + ".level.triceps", eventID + ".level.fitness"])
        for claim in claims {
            let notice = try #require(claim.levelUpNotification)
            #expect(claim.levelUpNotices.map(\.subject) == [.skill(.chest), .skill(.triceps), .fitness])
            #expect(claim.levelUpNotices.contains(notice))
            #expect(claim.installationID == ownerInstallation)
            #expect(notice.eventID == eventID)
            #expect(notice.notificationID == claim.collapseID)
            #expect(claim.presentation.title == "Congratulations!")
            #expect(claim.presentation.body == "Your \(notice.subject.displayName) level is now \(notice.finalLevel).")
            #expect(notice.finalLevel == (notice.subject == .skill(.chest) ? 30 : notice.subject == .fitness ? 4 : 2))
            #expect(claim.presentation.iconToken == notice.subject.iconToken)
        }
        // The actual score boundary still refuses a second append, which the
        // ingest processor treats as a duplicate delivery of the parent.
        await #expect(throws: DuplicateXPAppend(workoutID: "fanout", kind: .earned)) {
            try await NotificationPersistenceTestSupport.score(database: database, workoutID: "fanout",
                eventID: eventID, xpBySkill: [.chest: 999_999])
        }
        _ = try await SQLiteRecoveryEnergyXPStore(database: database).finalizeExpired(at: at, limit: 50)
        #expect(try await self.counts(database) == counts)
        let unchanged = try #require(try await SQLiteGameEventStore(database: database).outcome(eventID: eventID, for: .owner))
        #expect(try APIJSONCoding.encode(unchanged) == before)
    }

    @Test("Push and preference gates select skill notices or the existing summary fallback, never both", arguments: Array(0...7))
    func deliveryGates(_ flags: Int) async throws {
        let database = try IronroadDatabase.inMemory()
        try await register(database, platform: .ios)
        let enabled = flags & 1 != 0, levelUps = flags & 2 != 0, summaries = flags & 4 != 0
        try await database.writer.write { db in
            try db.execute(sql: "UPDATE notification_preference SET level_ups = ?, workout_summaries = ? WHERE user_id = 'owner'", arguments: [levelUps, summaries])
        }
        _ = try await scoreAndFinalize(database, enabled: enabled)
        let counts = try await counts(database)
        #expect(counts[4] == 3)
        #expect(counts[5] == (enabled && levelUps ? 3 : 0))
        #expect(counts[6] == (enabled && !levelUps && summaries ? 1 : 0))
        let claims = try await SQLiteProgressionNotificationOutbox(database: database)
            .claimDue(at: at, limit: 20, leaseTTL: 30)
        #expect(claims.count == counts[5] + counts[6])
        if !levelUps {
            #expect(claims.allSatisfy { $0.levelUpNotification == nil && $0.presentation.category == .workoutSummary })
        }
    }

    @Test("No increased level retains the ordinary summary delivery")
    func noLevelSummary() async throws {
        let database = try IronroadDatabase.inMemory()
        try await register(database, platform: .ios)
        _ = try await scoreAndFinalize(database, xp: [.chest: 1])
        let counts = try await counts(database)
        #expect(counts[4] == 0)
        #expect(counts[5] == 0)
        #expect(counts[6] == 1)
        let claims = try await SQLiteProgressionNotificationOutbox(database: database)
            .claimDue(at: at, limit: 20, leaseTTL: 30)
        #expect(claims.count == 1)
        #expect(claims.first?.levelUpNotification == nil)
        #expect(claims.first?.presentation.category == .workoutSummary)
    }

    @Test("Each skill retry survives reopening with original copy and independent accepted state")
    func frozenRetryAndStaleLease() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let path = directory.appendingPathComponent("notifications.sqlite").path
        let database = try IronroadDatabase(path: path)
        try await register(database, platform: .ios)
        _ = try await scoreAndFinalize(database)
        let outbox = SQLiteProgressionNotificationOutbox(database: database)
        let claims = try await outbox.claimDue(at: at, limit: 20, leaseTTL: 30)
        #expect(claims.count == 3)
        let chest = try #require(claims.first { $0.levelUpNotification?.subject == .skill(.chest) })
        let triceps = try #require(claims.first { $0.levelUpNotification?.subject == .skill(.triceps) })
        #expect(try await outbox.complete(chest, result: .retryable(reason: "temporary", retryAfter: nil),
            at: at, retryAt: at.addingTimeInterval(20)) == .applied)
        #expect(try await outbox.complete(triceps, result: .accepted, at: at, retryAt: nil) == .applied)
        // Current Stats and preferences change; retry must retain its notice.
        try await SQLiteSkillXPStore(database: database).append(workoutID: "later-grant",
            xpBySkill: [.chest: Double(LevelCurve.xp(forLevel: 99))], kind: .granted,
            occurredAt: at.addingTimeInterval(1), for: .owner)
        try await database.writer.write { db in
            try db.execute(sql: "UPDATE notification_preference SET level_ups = 0 WHERE user_id = 'owner'")
        }
        let reopened = try SQLiteProgressionNotificationOutbox(database: IronroadDatabase(path: path))
        let retry = try await reopened.claimDue(at: at.addingTimeInterval(20), limit: 20, leaseTTL: 30)
        #expect(retry.count == 1)
        let current = try #require(retry.first)
        #expect(current.deliveryID == chest.deliveryID)
        #expect(current.apnsID == chest.apnsID)
        #expect(current.collapseID == chest.collapseID)
        #expect(current.presentation == chest.presentation)
        #expect(current.levelUpNotification == chest.levelUpNotification)
        #expect(current.levelUpNotices == chest.levelUpNotices && current.levelUpNotices.count == 3)
        #expect(current.attempt == 2)
        #expect(try await outbox.complete(chest, result: .accepted, at: at.addingTimeInterval(21), retryAt: nil) == .staleLease)
        #expect(try await reopened.complete(current, result: .accepted, at: at.addingTimeInterval(21), retryAt: nil) == .applied)
    }

    @Test("Expiry and invalid tokens terminate each remaining skill without cross-user delivery")
    func expiryAndTokenRevision() async throws {
        let database = try IronroadDatabase.inMemory()
        try await register(database, platform: .ios)
        _ = try await scoreAndFinalize(database)
        let outbox = SQLiteProgressionNotificationOutbox(database: database)
        let claims = try await outbox.claimDue(at: at, limit: 1, leaseTTL: 30)
        let first = try #require(claims.first)
        #expect(first.levelUpNotification != nil)
        #expect(try await outbox.complete(first, result: .invalidToken(reason: "unregistered"), at: at, retryAt: nil) == .applied)
        #expect(try await outbox.claimDue(at: at.addingTimeInterval(1), limit: 20, leaseTTL: 30).isEmpty)
        let states = try await database.writer.read { db in
            try String.fetchAll(db, sql: "SELECT state FROM level_up_push_delivery ORDER BY state")
        }
        #expect(states == ["cancelled", "cancelled", "dead_letter"])
        let expiredDB = try IronroadDatabase.inMemory()
        try await register(expiredDB, platform: .ios)
        _ = try await scoreAndFinalize(expiredDB)
        #expect(try await SQLiteProgressionNotificationOutbox(database: expiredDB)
            .claimDue(at: at.addingTimeInterval(86_400), limit: 20, leaseTTL: 30).isEmpty)
        let expiredStates = try await expiredDB.writer.read { db in
            try String.fetchAll(db, sql: "SELECT state FROM level_up_push_delivery ORDER BY state")
        }
        #expect(expiredStates == ["cancelled", "cancelled", "cancelled"])
    }

    @Test("Equal-time notices drain in canonical skill order, Fitness last, despite opposite delivery IDs")
    func deterministicSkillOrder() async throws {
        let database = try IronroadDatabase.inMemory()
        try await register(database, platform: .ios)
        // Chest 30 and back 17 lift the weighted Power level from 1 to 6, so
        // a third notice follows the two skills.
        try await NotificationPersistenceTestSupport.score(database: database, workoutID: "fanout", eventID: eventID,
            xpBySkill: [.chest: Double(LevelCurve.xp(forLevel: 30)), .back: Double(LevelCurve.xp(forLevel: 17))])
        let ids = ReverseNoticeDeliveryIDs()
        _ = try await NotificationPersistenceTestSupport.finalize(database: database, workoutID: "fanout",
            finalizedAt: at, deliveryCreationEnabled: true, deliveryIDGenerator: { ids.next() })
        let claims = try await SQLiteProgressionNotificationOutbox(database: database)
            .claimDue(at: at, limit: 20, leaseTTL: 30)
        #expect(claims.map(\.levelUpNotification?.subject) == [.skill(.chest), .skill(.back), .fitness])
        #expect(claims.map(\.levelUpNotification?.finalLevel) == [30, 17, 6])
        #expect(claims.map(\.deliveryID) == ["z-first-chest", "m-second-back", "a-third-fitness"])
    }

    @Test("Failure after creating notices and deliveries rolls back with the canonical receipt")
    func atomicFanoutRollback() async throws {
        let database = try IronroadDatabase.inMemory()
        try await register(database, platform: .ios)
        try await NotificationPersistenceTestSupport.score(database: database, workoutID: "fanout", eventID: eventID,
            xpBySkill: [.chest: Double(LevelCurve.xp(forLevel: 30)), .triceps: Double(LevelCurve.xp(forLevel: 2))])
        let xpBefore = try await database.writer.read { db in
            try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT * FROM xp_event ORDER BY id")
        }
        await #expect(throws: SQLiteTerminalOutcomeInjectedFailure.afterDeliveries) {
            try await NotificationPersistenceTestSupport.finalize(database: database, workoutID: "fanout",
                finalizedAt: at, deliveryCreationEnabled: true, terminalOutcomeFailpoint: .afterDeliveries)
        }
        #expect(try await counts(database) == [1, 2, 1, 0, 0, 0, 0])
        let pending = try await database.writer.read { db in
            try String.fetchOne(db, sql: "SELECT state FROM game_event WHERE event_id = ?", arguments: [eventID])
        }
        #expect(pending == "pending")
        _ = try await NotificationPersistenceTestSupport.finalize(database: database, workoutID: "fanout",
            finalizedAt: at, deliveryCreationEnabled: true)
        #expect(try await counts(database) == [1, 2, 1, 1, 3, 3, 0])
        let xpAfter = try await database.writer.read { db in
            try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT * FROM xp_event ORDER BY id")
        }
        #expect(xpAfter == xpBefore)
    }

    @Test("The v38 rebuild keeps every notice and delivery, including the stable fitness subject")
    func rebuildPreservesNoticesAndDeliveries() async throws {
        let database = try IronroadDatabase.inMemory()
        try await register(database, platform: .ios)
        try await register(database, platform: .watchos)
        _ = try await scoreAndFinalize(database)
        let before = try await database.writer.read { db in
            (notices: try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT * FROM workout_level_up_notice ORDER BY notification_id"),
             deliveries: try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT * FROM level_up_push_delivery ORDER BY delivery_id"))
        }
        #expect(before.notices.count == 3 && before.deliveries.count == 6)
        // Re-run the rebuild on real rows exactly as the migrator runs it:
        // foreign keys off around the transaction, then the whole-database
        // check. The delivery table's foreign key must follow the rename.
        try await database.writer.writeWithoutTransaction { db in
            try db.execute(sql: "PRAGMA foreign_keys = OFF")
            defer { try? db.execute(sql: "PRAGMA foreign_keys = ON") }
            try db.inTransaction {
                try migrateFitnessLevelNotices(in: db)
                return .commit
            }
            #expect(try Row.fetchAll(db, sql: "PRAGMA foreign_key_check").isEmpty)
        }
        // Snapshots cross the closure boundary as Sendable values; a `#expect`
        // inside the read closure hides its `try` from the closure's inferred
        // signature and does not compile.
        let after = try await database.writer.read { db in
            (notices: try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT * FROM workout_level_up_notice ORDER BY notification_id"),
             deliveries: try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT * FROM level_up_push_delivery ORDER BY delivery_id"),
             triggers: try Int.fetchOne(db, sql: """
                SELECT COUNT(*) FROM sqlite_master WHERE type = 'trigger'
                AND name = 'prevent_pending_workout_level_up_notice_insert'
                """))
        }
        #expect(after.notices == before.notices)
        #expect(after.deliveries == before.deliveries)
        #expect(after.triggers == 1)
        try await database.writer.write { db in
            #expect(throws: DatabaseError.self) {
                try db.execute(sql: """
                    INSERT INTO workout_level_up_notice (user_id, notification_id, event_id, skill,
                        final_level, content_version, presentation_json)
                    VALUES ('owner', ?, ?, 'unknown', 3, 1, '{}')
                    """, arguments: [eventID + ".level.unknown", eventID])
            }
        }
        // The retained deliveries still claim and complete through the
        // renamed table with their original identities.
        let claims = try await SQLiteProgressionNotificationOutbox(database: database)
            .claimDue(at: at, limit: 20, leaseTTL: 30)
        #expect(Set(claims.map(\.collapseID)) == [eventID + ".level.chest", eventID + ".level.triceps", eventID + ".level.fitness"])
        #expect(claims.count == 6)
    }

    private var ownerInstallation: String { "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa" }

    private func register(_ database: IronroadDatabase, platform: PushPlatform, user: UserID = .owner) async throws {
        let installation = user == .owner ? ownerInstallation : "bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb"
        let token = user == .owner ? "01020304" : "05060708"
        guard case .updated = try await SQLiteDevicePushRegistrationStore(database: database).register(
            installationID: installation, platform: platform, environment: .sandbox,
            token: PushToken(hexadecimal: token), expectedRevision: nil, appVersion: "1", at: at, for: user)
        else { throw PushContractError.unavailable }
    }

    private func scoreAndFinalize(_ database: IronroadDatabase, enabled: Bool = true,
                                  xp: [Skill: Double]? = nil) async throws -> WorkoutOutcomePayload {
        try await NotificationPersistenceTestSupport.score(database: database, workoutID: "fanout", eventID: eventID,
            xpBySkill: xp ?? [.chest: Double(LevelCurve.xp(forLevel: 30)), .triceps: Double(LevelCurve.xp(forLevel: 2))])
        return try await NotificationPersistenceTestSupport.finalize(database: database, workoutID: "fanout",
            finalizedAt: at, deliveryCreationEnabled: enabled)
    }

    private func counts(_ database: IronroadDatabase) async throws -> [Int] {
        try await database.writer.read { db in
            try ["xp_award", "xp_event", "game_event", "event_receipt", "workout_level_up_notice",
                 "level_up_push_delivery", "push_delivery"].map { table in
                try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM \(table)") ?? -1
            }
        }
    }
}

private final class ReverseNoticeDeliveryIDs: @unchecked Sendable {
    private let lock = NSLock()
    private var ids = ["z-first-chest", "m-second-back", "a-third-fitness"]
    func next() -> String { lock.withLock { ids.removeFirst() } }
}
