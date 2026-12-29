import Foundation
import GRDB
import IronroadCore
import Testing

@testable import IronroadPersistence

@Suite("Workout outcome snapshot migration")
struct WorkoutOutcomeSnapshotMigrationTests {
    private let terminalID = "evt_11111111111111111111111111111111"
    private let pendingID = "evt_22222222222222222222222222222222"
    private let tables = ["game_event", "game_event_skill_award", "game_event_presentation", "event_receipt",
                          "push_delivery", "device_push_registration", "recovery_energy_xp_outcome"]

    @Test("Per-skill migration leaves old pending, leased and accepted alerts frozen and never fans them out")
    func perSkillMigrationPreservesExistingDeliveries() throws {
        let queue = try oldDatabase()
        try IronroadDatabase.migrator.migrate(queue, upTo: "v35-workout-import-recovery")
        try queue.write { db in
            try db.execute(sql: """
                INSERT INTO device_push_registration (installation_id, platform, environment, topic, token,
                    revision, app_version, enabled, updated_at)
                VALUES ('33333333-3333-3333-3333-333333333333', 'ios', 'sandbox', 'uk.co.ollie.ironroad',
                    ?, 1, 'test', 1, 150)
                """, arguments: [Data([3])])
            try db.execute(sql: """
                INSERT INTO push_delivery (delivery_id, event_id, installation_id, platform, registration_revision,
                    apns_id, collapse_id, state, attempts, created_at, due_at, expires_at, completed_at)
                VALUES ('accepted-before-v36', ?, '33333333-3333-3333-3333-333333333333', 'ios', 1,
                    '33333333-3333-3333-3333-333333333333', ?, 'accepted', 1, 200, 200, 1000, 250)
                """, arguments: [terminalID, terminalID])
        }
        let names = try queue.read { db in
            try String.fetchAll(db, sql: "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%' AND name <> 'grdb_migrations' ORDER BY name")
        }
        // Three columns land on pre-existing tables after this fixture's
        // `before` snapshot is taken, each from a different branch that
        // merged around the same time: `v51-device-time-zone` (D4, quiet
        // hours) adds `device_push_registration.time_zone`;
        // `v52-muscle-memory-bonus-award` (`sh-muscle-memory-tag`) adds
        // `game_event_skill_award.muscle_memory_bonus_xp`; and
        // `v56-quiet-hours-silent-push` (D4 follow-up, in-app ignores quiet
        // hours) adds `push_delivery.silent_sent`. All three are excluded
        // here, from both the "before" and "after" snapshot, so this stays a
        // like-for-like comparison over every column that existed when the
        // row was written; each new column's value on this pre-existing row
        // is asserted directly, below, rather than folded into the
        // byte-for-byte comparison every other column still gets.
        let columnsAddedAfterV35: [String: Set<String>] = [
            // v80-push-disabled-reason and v102-sign-in-devices (NULL on a row that predates them).
            "device_push_registration": ["time_zone", "disabled_reason", "sign_in_id"],
            "game_event_skill_award": ["muscle_memory_bonus_xp"],
            "push_delivery": ["silent_sent"],
            // v73-energy-rules-v2 (effort audit columns, NULL on old debits).
            "recovery_energy_workout_debit": ["effort_xp", "effort_reference_xp"],
            "recovery_energy_xp_outcome": ["evidence_source", "energy_snapshot_row", "estimate_debit_high_water",
                "check_closes_at", "check_confirmed_at", "scored_status", "scored_tier", "scored_balance",
                "scored_multiplier_numerator", "scored_multiplier_denominator"]
        ]
        func allOldRows() throws -> [String: [SQLiteTestRowSnapshot]] {
            try queue.read { db in
                try Dictionary(uniqueKeysWithValues: try names.map { table in
                    let excluded = columnsAddedAfterV35[table] ?? []
                    let kept = try db.columns(in: table).map(\.name).filter { !excluded.contains($0) }
                    let projected = (["rowid"] + kept).joined(separator: ", ")
                    return (table, try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT \(projected) FROM \(table) ORDER BY rowid"))
                })
            }
        }
        let before = try allOldRows()
        for _ in 0..<2 {
            try IronroadDatabase.migrator.migrate(queue)
            #expect(try allOldRows() == before)
            #expect(try queue.read { db in
                try Double.fetchOne(db, sql: "SELECT muscle_memory_bonus_xp FROM game_event_skill_award WHERE event_id = ?", arguments: [terminalID])
            } == 0)
            try queue.read { db in
                let timeZone: String? = try String.fetchOne(
                    db, sql: "SELECT time_zone FROM device_push_registration WHERE installation_id = ?",
                    arguments: ["33333333-3333-3333-3333-333333333333"]
                )
                #expect(timeZone == "Europe/London")
                let disabledReason: String? = try String.fetchOne(
                    db, sql: "SELECT disabled_reason FROM device_push_registration WHERE installation_id = ?",
                    arguments: ["33333333-3333-3333-3333-333333333333"]
                )
                #expect(disabledReason == nil)
                let silentSent: Int? = try Int.fetchOne(
                    db, sql: "SELECT silent_sent FROM push_delivery WHERE delivery_id = ?",
                    arguments: ["accepted-before-v36"]
                )
                #expect(silentSent == 0)
                #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM workout_level_up_notice") == 0)
                #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM level_up_push_delivery") == 0)
                #expect(try Int.fetchOne(db, sql: "PRAGMA foreign_keys") == 1)
                #expect(try String.fetchOne(db, sql: "PRAGMA integrity_check") == "ok")
                try db.checkForeignKeys()
                let targets = try Row.fetchAll(db, sql: "PRAGMA foreign_key_list(push_delivery)").map { $0["table"] as String }
                #expect(targets == ["device_push_registration", "device_push_registration", "game_event"])
                let receipt = try #require(try readStoredWorkoutOutcome(eventID: terminalID, for: .owner, from: db))
                #expect(receipt.schemaVersion == 1 && receipt.seenAt == Date(timeIntervalSince1970: 250))
                #expect(receipt.presentation.body == "Chest is now level 3.")
            }
        }
    }

    @Test("Failed per-skill migration leaves no new table, index or trigger")
    func perSkillMigrationRollback() throws {
        let queue = try oldDatabase()
        try IronroadDatabase.migrator.migrate(queue, upTo: "v35-workout-import-recovery")
        let before = try queue.read { db in
            try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT * FROM sqlite_master ORDER BY type, name")
        }
        enum Injected: Error { case afterCreate }
        var failing = DatabaseMigrator()
        failing.registerMigration("test-v36-failure") { db in
            try migratePerSkillLevelUpNotifications(in: db)
            throw Injected.afterCreate
        }
        #expect(throws: Injected.self) { try failing.migrate(queue) }
        try queue.read { db in
            #expect(try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT * FROM sqlite_master ORDER BY type, name") == before)
            #expect(try Int.fetchOne(db, sql: "PRAGMA foreign_keys") == 1)
            try db.checkForeignKeys()
        }
    }

    @Test("Upgrade preserves old terminal receipts, seen state, pending shells and leased deliveries")
    func preservesVersionOneRowsAndForeignKeys() throws {
        let queue = try oldDatabase()
        let columns = try queue.read { db in try Dictionary(uniqueKeysWithValues: tables.map { ($0, try db.columns(in: $0).map(\.name)) }) }
        let before = try snapshot(queue, columns: columns)
        try IronroadDatabase.migrator.migrate(queue)
        #expect(try snapshot(queue, columns: columns) == before)
        try queue.read { db in
            #expect(try Int.fetchOne(db, sql: "PRAGMA foreign_keys") == 1)
            try db.checkForeignKeys()
            for child in ["game_event_skill_award", "game_event_presentation", "event_receipt", "push_delivery"] {
                let targets = try Row.fetchAll(db, sql: "PRAGMA foreign_key_list(\(child))").map { $0["table"] as String }
                #expect(targets.contains("game_event"))
                #expect(!targets.contains { $0.contains("_new") || $0.contains("_old") })
            }
            #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM game_event_progression") == 0)
            let receipt = try #require(try readStoredWorkoutOutcome(eventID: terminalID, for: .owner, from: db))
            #expect(receipt.schemaVersion == 1 && receipt.progression == nil)
            #expect(receipt.presentation.contentVersion == 1 && receipt.seenAt == Date(timeIntervalSince1970: 250))
            #expect(throws: DatabaseError.self) {
                try db.execute(sql: "UPDATE game_event SET total_level_after = 15 WHERE event_id = ?", arguments: [terminalID])
            }
            #expect(throws: DatabaseError.self) {
                try db.execute(sql: "UPDATE game_event_skill_award SET total_xp_after = 0 WHERE event_id = ?", arguments: [terminalID])
            }
        }
    }

    @Test("A failed deferred rebuild rolls back every table and trigger and restores foreign keys")
    func failedMigrationRestoresOriginalSchema() throws {
        let queue = try oldDatabase()
        let columns = try queue.read { db in try Dictionary(uniqueKeysWithValues: tables.map { ($0, try db.columns(in: $0).map(\.name)) }) }
        let before = try snapshot(queue, columns: columns)
        let schema = try queue.read { db in try Row.fetchAll(db, sql: "SELECT type, name, tbl_name, sql FROM sqlite_master ORDER BY type, name") }
        enum Injected: Error { case afterRebuild }
        var failing = DatabaseMigrator()
        failing.registerMigration("test-failed-outcome-snapshot", foreignKeyChecks: .deferred) { db in
            try migrateWorkoutOutcomeSnapshots(in: db)
            throw Injected.afterRebuild
        }
        #expect(throws: Injected.self) { try failing.migrate(queue) }
        #expect(try snapshot(queue, columns: columns) == before)
        try queue.read { db in
            #expect(try Row.fetchAll(db, sql: "SELECT type, name, tbl_name, sql FROM sqlite_master ORDER BY type, name") == schema)
            #expect(try Int.fetchOne(db, sql: "PRAGMA foreign_keys") == 1)
            try db.checkForeignKeys()
            #expect(throws: DatabaseError.self) {
                try db.execute(sql: "DELETE FROM game_event WHERE event_id = ?", arguments: [terminalID])
            }
        }
    }

    private func snapshot(_ queue: DatabaseQueue, columns: [String: [String]]) throws -> [String: [Row]] {
        try queue.read { db in
            try Dictionary(uniqueKeysWithValues: tables.map { table in
                (table, try Row.fetchAll(db, sql: "SELECT rowid, \(columns[table]!.joined(separator: ", ")) FROM \(table) ORDER BY rowid"))
            })
        }
    }

    private func oldDatabase() throws -> DatabaseQueue {
        let queue = try DatabaseQueue()
        try IronroadDatabase.migrator.migrate(queue, upTo: "v33-workout-xp-policy")
        try queue.write { db in
            for (workoutID, eventID) in [("terminal", terminalID), ("pending", pendingID)] {
                try db.execute(sql: "INSERT INTO xp_award (workout_id, kind, occurred_at, user_id) VALUES (?, 'earned', 100, 'owner')", arguments: [workoutID])
                try db.execute(sql: "INSERT INTO workout_log (workout_id, title, started_at, ended_at, user_id) VALUES (?, 'Old workout', 0, 100, 'owner')", arguments: [workoutID])
                try writeRecoveryEnergyWorkoutDebit(.init(workoutID: workoutID, startedAt: Date(timeIntervalSince1970: 0),
                    occurredAt: Date(timeIntervalSince1970: 100), title: "Old workout", cost: 20, formulaVersion: 1),
                    pendingXPDeadlineAt: Date(timeIntervalSince1970: 1_000), finalizationPolicy: .energyEvidence, to: db, for: .owner)
                try db.execute(sql: "UPDATE recovery_energy_xp_outcome SET event_schema_version = 1 WHERE workout_id = ?", arguments: [workoutID])
                try db.execute(sql: """
                    INSERT INTO game_event (user_id, event_id, schema_version, source, source_workout_id, workout_id,
                        workout_title, occurred_at, created_at, state)
                    VALUES ('owner', ?, 1, 'hevy', ?, ?, 'Old workout', 100, 150, 'pending')
                    """, arguments: [eventID, workoutID, workoutID])
            }
            _ = try finalizeNeutralUnavailable(workoutID: "terminal", finalizedAt: Date(timeIntervalSince1970: 200), for: .owner, in: db)
            try db.execute(sql: """
                UPDATE game_event SET state = 'terminal', finalized_at = 200, energy_status = 'neutralUnavailable',
                    multiplier_numerator = 1, multiplier_denominator = 1, total_xp = 100,
                    total_level_before = 16, total_level_after = 17 WHERE event_id = ?
                """, arguments: [terminalID])
            try db.execute(sql: """
                INSERT INTO game_event_skill_award
                    (event_id, ordinal, skill, xp_awarded, total_xp_before, total_xp_after, level_before, level_after)
                VALUES (?, 0, 'chest', 100, 100, 200, 2, 3)
                """, arguments: [terminalID])
            try db.execute(sql: """
                INSERT INTO game_event_presentation
                    (event_id, content_version, category, category_identifier, title, body, icon_token, action_identifier, action_title, route)
                VALUES (?, 1, 'levelUp', 'IRONROAD_LEVEL_UP_V1', 'Level up!', 'Chest is now level 3.',
                    'skill.chest', 'VIEW_LEVELS', 'View levels', 'workout_outcome')
                """, arguments: [terminalID])
            try db.execute(sql: "INSERT INTO event_receipt (event_id, created_at, seen_at) VALUES (?, 200, 250)", arguments: [terminalID])
            for (index, state) in ["pending", "leased"].enumerated() {
                let installation = index == 0 ? "11111111-1111-1111-1111-111111111111" : "22222222-2222-2222-2222-222222222222"
                try db.execute(sql: """
                    INSERT INTO device_push_registration
                        (installation_id, platform, environment, topic, token, revision, app_version, enabled, updated_at)
                    VALUES (?, 'ios', 'sandbox', 'uk.co.ollie.ironroad', ?, 1, 'test', 1, 150)
                    """, arguments: [installation, Data([UInt8(index + 1)])])
                try db.execute(sql: """
                    INSERT INTO push_delivery
                        (delivery_id, event_id, installation_id, platform, registration_revision, apns_id, collapse_id,
                         state, attempts, created_at, due_at, expires_at, lease_id, lease_expires_at)
                    VALUES (?, ?, ?, 'ios', 1, ?, ?, ?, ?, 200, 200, 1000, ?, ?)
                    """, arguments: ["delivery-\(index)", terminalID, installation, installation, terminalID,
                        state, index, index == 1 ? "lease" : nil, index == 1 ? 500.0 : nil])
            }
        }
        return queue
    }
}
