import Foundation
import GRDB
import IronroadCore
import Testing

@testable import IronroadPersistence

@Suite("Outcome source migration")
struct OutcomeSourceMigrationTests {
    private let terminalID = "evt_11111111111111111111111111111111"
    private let pendingID = "evt_22222222222222222222222222222222"
    private let healthID = "evt_33333333333333333333333333333333"
    private let legacyAwardID = "derived-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2"
    private let oldCheck = "source TEXT NOT NULL CHECK (source = 'hevy')"
    private let newCheck = "source TEXT NOT NULL CHECK (source IN ('hevy', 'healthKit'))"

    @Test("Widening the source keeps every row, index, trigger and foreign key, and creates no result")
    func preservesEverything() throws {
        let queue = try v41Database()
        let before = try state(queue)
        // Up to this migration only: a later one may add a table, which is
        // not this migration's doing.
        try IronroadDatabase.migrator.migrate(queue, upTo: "v42-health-outcome-source")
        let after = try state(queue)
        #expect(after.rows == before.rows)
        #expect(after.schema == before.schema)
        #expect(after.table == before.table.replacingOccurrences(of: oldCheck, with: newCheck))
        #expect(after.table != before.table)
        // The structural comparison above is scoped to v42 alone. What
        // follows exercises the shared, current `readStoredWorkoutOutcome`,
        // which (since `v52-muscle-memory-bonus-award`) expects a fully
        // migrated database — exactly what production always runs against —
        // so the database is carried the rest of the way to head first.
        try IronroadDatabase.migrator.migrate(queue)
        let checks = try queue.read { db -> (Int?, String?, [String], [[String]]) in
            try db.checkForeignKeys()
            let receipt = try readStoredWorkoutOutcome(eventID: terminalID, for: .owner, from: db)
            return (try Int.fetchOne(db, sql: "PRAGMA foreign_keys"),
                    try String.fetchOne(db, sql: "PRAGMA integrity_check"),
                    [receipt?.presentation.body ?? "missing"],
                    try ["game_event_skill_award", "game_event_presentation", "event_receipt", "push_delivery",
                         "game_event_progression", "workout_level_up_notice"].map { child in
                        try Row.fetchAll(db, sql: "PRAGMA foreign_key_list(\(child))").map { $0["table"] as String }
                    })
        }
        #expect(checks.0 == 1)
        #expect(checks.1 == "ok")
        #expect(checks.2 == ["Chest is now level 3."])
        for targets in checks.3 {
            #expect(targets.contains("game_event"))
            #expect(!targets.contains { $0.contains("_v42") })
        }
    }

    @Test("After the upgrade a result may come from Apple Health, and from no unknown source")
    func acceptsOnlyKnownSources() throws {
        let queue = try v41Database()
        try IronroadDatabase.migrator.migrate(queue)
        try queue.write { db in
            try db.execute(sql: """
                INSERT INTO game_event (user_id, event_id, schema_version, source, source_workout_id, workout_id,
                    workout_title, occurred_at, created_at, state)
                VALUES ('owner', ?, 1, 'healthKit', ?, ?, 'Mindful minutes', 100, 150, 'pending')
                """, arguments: [healthID, legacyAwardID, legacyAwardID])
        }
        #expect(throws: DatabaseError.self) {
            try queue.write { db in
                try db.execute(sql: """
                    INSERT INTO game_event (user_id, event_id, schema_version, source, source_workout_id, workout_id,
                        workout_title, occurred_at, created_at, state)
                    VALUES ('owner', 'evt_44444444444444444444444444444444', 1, 'strava', 'terminal', 'terminal',
                        'Run', 100, 150, 'pending')
                    """)
            }
        }
    }

    @Test("A failed rebuild restores every table, index, trigger and foreign key")
    func failedRebuildRollsBack() throws {
        let queue = try v41Database()
        let before = try state(queue)
        enum Injected: Error { case afterRebuild }
        var failing = DatabaseMigrator()
        failing.registerMigration("test-failed-outcome-source", foreignKeyChecks: .deferred) { db in
            try migrateOutcomeSources(in: db)
            throw Injected.afterRebuild
        }
        #expect(throws: Injected.self) { try failing.migrate(queue) }
        let after = try state(queue)
        #expect(after.rows == before.rows)
        #expect(after.schema == before.schema)
        #expect(after.table == before.table)
        #expect(try queue.read { db in try Int.fetchOne(db, sql: "PRAGMA foreign_keys") } == 1)
    }

    private func state(_ queue: DatabaseQueue) throws
        -> (rows: [String: [SQLiteTestRowSnapshot]], schema: [SQLiteTestRowSnapshot], table: String) {
        try queue.read { db in
            let names = try String.fetchAll(db, sql: """
                SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%'
                  AND name <> 'grdb_migrations' ORDER BY name
                """)
            let rows = try Dictionary(uniqueKeysWithValues: names.map {
                ($0, try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT rowid, * FROM \($0) ORDER BY rowid"))
            })
            // `equipment_drop` is also excluded: `it-repeat-drops` Task 2's
            // `v43-repeat-equipment-drops` migration rebuilds it (and drops
            // the `source_workout_id` column's old autoindex) independently
            // of this migration, so its schema legitimately changes across
            // the same "migrate to head" call this test drives.
            // v45 adds two columns and an index to `fight`; only those are set aside.
            let schema = try SQLiteTestRowSnapshot.fetchAll(db, sql: """
                SELECT type, name, tbl_name, REPLACE(sql, ', abandoned_at DOUBLE, abandoned_reason TEXT', '') AS sql FROM sqlite_master
                WHERE name <> 'game_event' AND tbl_name <> 'equipment_drop' AND name <> 'idx_fight_one_open_encounter'
                ORDER BY type, name
                """)
            let table = try String.fetchOne(db, sql: "SELECT sql FROM sqlite_master WHERE type = 'table' AND name = 'game_event'") ?? ""
            return (rows, schema, table)
        }
    }

    /// A v41 database (the last migration before this one) holding a
    /// terminal and a pending Hevy result, their receipt, presentation,
    /// award, deliveries, a per-skill notice with its delivery, and one
    /// Health award recorded before stage 1 (which must stay silent).
    private func v41Database() throws -> DatabaseQueue {
        let queue = try DatabaseQueue()
        try IronroadDatabase.migrator.migrate(queue, upTo: "v41-decay-digest")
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
            try db.execute(sql: """
                INSERT INTO device_push_registration
                    (installation_id, platform, environment, topic, token, revision, app_version, enabled, updated_at)
                VALUES ('11111111-1111-1111-1111-111111111111', 'ios', 'sandbox', 'uk.co.ollie.ironroad', ?, 1, 'test', 1, 150)
                """, arguments: [Data([1])])
            try db.execute(sql: """
                INSERT INTO push_delivery (delivery_id, event_id, installation_id, platform, registration_revision,
                    apns_id, collapse_id, state, attempts, created_at, due_at, expires_at)
                VALUES ('delivery-0', ?, '11111111-1111-1111-1111-111111111111', 'ios', 1,
                    '11111111-1111-1111-1111-111111111111', ?, 'pending', 0, 200, 200, 1000)
                """, arguments: [terminalID, terminalID])
            let noticeID = terminalID + ".level.chest"
            try db.execute(sql: """
                INSERT INTO workout_level_up_notice (user_id, notification_id, event_id, skill, final_level, content_version, presentation_json)
                VALUES ('owner', ?, ?, 'chest', 3, 1, '{"title":"Congratulations!"}')
                """, arguments: [noticeID, terminalID])
            try db.execute(sql: """
                INSERT INTO level_up_push_delivery (user_id, delivery_id, event_id, notification_id, installation_id, platform,
                    registration_revision, apns_id, collapse_id, state, attempts, created_at, due_at, expires_at)
                VALUES ('owner', 'level-delivery-0', ?, ?, '11111111-1111-1111-1111-111111111111', 'ios', 1,
                    '44444444-4444-4444-4444-444444444444', ?, 'pending', 0, 200, 200, 1000)
                """, arguments: [terminalID, noticeID, noticeID])
            // A Health award from before stage 1: marker, history, earned row, idempotency row.
            try db.execute(sql: "INSERT INTO xp_award (workout_id, kind, occurred_at, user_id) VALUES (?, 'earned', 300, 'owner')", arguments: [legacyAwardID])
            try db.execute(sql: "INSERT INTO workout_log (workout_id, title, started_at, ended_at, user_id) VALUES (?, 'Mindful minutes', 300, 300, 'owner')", arguments: [legacyAwardID])
            try db.execute(sql: "INSERT INTO xp_event (workout_id, skill, xp, kind, occurred_at, user_id) VALUES (?, 'prayer', 408, 'earned', 300, 'owner')", arguments: [legacyAwardID])
            try db.execute(sql: """
                INSERT INTO derived_award (user_id, award_id, source, skill, xp, occurred_at, formula_version, received_at, scoring_version)
                VALUES ('owner', ?, 'healthkit.mindful-minutes', 'prayer', 408, 300, 1, 300, 1)
                """, arguments: [legacyAwardID])
        }
        return queue
    }
}
