import Foundation
import GRDB
import Testing

@testable import IronroadPersistence

@Suite("Database schema")
struct DatabaseTests {

    @Test("Migrations create every table")
    func migrationsRun() throws {
        let database = try IronroadDatabase.inMemory()
        let tables = try database.writer.read { db in
            try String.fetchAll(
                db,
                sql: "SELECT name FROM sqlite_master WHERE type = 'table' ORDER BY name"
            )
        }

        #expect(tables.contains("ingest"))
        #expect(tables.contains("rolling_best"))
        #expect(tables.contains("xp_award"))
        #expect(tables.contains("xp_event"))
        #expect(tables.contains("exercise_template"))
        #expect(tables.contains("workout_log"))
        #expect(tables.contains("workout_exercise"))
        #expect(tables.contains("workout_set"))
        #expect(tables.contains("workout_set_xp"))
        #expect(tables.contains("recovery_energy_workout_debit"))
        #expect(tables.contains("equipment_drop"))
        #expect(tables.contains("game_event"))
        #expect(tables.contains("game_event_skill_award"))
        #expect(tables.contains("game_event_presentation"))
        #expect(tables.contains("event_receipt"))
        #expect(tables.contains("notification_preference"))
        #expect(tables.contains("device_push_registration"))
        #expect(tables.contains("push_delivery"))
    }

    @Test("The skill ledger has a reverse-chronological lookup index")
    func skillLedgerIndexExists() throws {
        let database = try IronroadDatabase.inMemory()
        let indexes = try database.writer.read { db in
            try String.fetchAll(
                db,
                sql: "SELECT name FROM sqlite_master WHERE type = 'index' ORDER BY name"
            )
        }

        #expect(indexes.contains("idx_xp_event_skill_recent"))
    }

    @Test("Migrating twice is safe")
    func migrationsAreIdempotent() throws {
        let path = NSTemporaryDirectory() + "ironroad-\(UUID().uuidString).sqlite"
        defer { removeDatabaseFiles(at: path) }

        _ = try IronroadDatabase(path: path)
        _ = try IronroadDatabase(path: path)
    }

    @Test("The workout-history migration is additive over a v1 award")
    func workoutHistoryMigrationPreservesLegacyAward() async throws {
        let path = NSTemporaryDirectory() + "ironroad-v1-\(UUID().uuidString).sqlite"
        defer { removeDatabaseFiles(at: path) }

        var legacyQueue: DatabaseQueue? = try DatabaseQueue(path: path)
        var legacyMigrator = DatabaseMigrator()
        legacyMigrator.registerMigration("v1") { db in
            try db.execute(sql: """
                CREATE TABLE xp_award (
                    workout_id TEXT NOT NULL,
                    kind TEXT NOT NULL,
                    occurred_at DOUBLE NOT NULL,
                    PRIMARY KEY (workout_id, kind)
                );
                CREATE TABLE xp_event (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    workout_id TEXT NOT NULL,
                    skill TEXT NOT NULL,
                    xp DOUBLE NOT NULL,
                    kind TEXT NOT NULL,
                    occurred_at DOUBLE NOT NULL
                );
                INSERT INTO xp_award (workout_id, kind, occurred_at)
                    VALUES ('legacy', 'earned', 1788270000);
                INSERT INTO xp_event (workout_id, skill, xp, kind, occurred_at)
                    VALUES ('legacy', 'chest', 100, 'earned', 1788270000);
                """)
        }
        try legacyMigrator.migrate(try #require(legacyQueue))
        legacyQueue = nil

        let database = try IronroadDatabase(path: path)
        let detail = try #require(
            try await SQLiteWorkoutHistoryStore(database: database)
                .workout(id: "legacy")
        )
        #expect(detail.totalXP == 100)
        #expect(detail.detailsAvailable == false)
        #expect(detail.exercises.isEmpty)
        #expect(detail.recoveryEnergyDebit == nil)
        let debitCount = try await database.writer.read { db in
            try Int.fetchOne(
                db,
                sql: "SELECT COUNT(*) FROM recovery_energy_workout_debit"
            ) ?? 0
        }
        #expect(debitCount == 0)
    }

    @Test("The Energy debit migration is additive, constrained, and persists")
    func recoveryEnergyDebitMigration() throws {
        let path = NSTemporaryDirectory()
            + "ironroad-energy-\(UUID().uuidString).sqlite"
        defer { removeDatabaseFiles(at: path) }

        do {
            let database = try IronroadDatabase(path: path)
            try database.writer.write { db in
                try db.execute(sql: """
                    INSERT INTO xp_award (workout_id, kind, occurred_at)
                    VALUES ('parent', 'earned', 100)
                    """)
                try db.execute(sql: """
                    INSERT INTO workout_log
                        (workout_id, title, started_at, ended_at)
                    VALUES ('parent', 'Push Day', 40, 100)
                    """)
                try db.execute(sql: """
                    INSERT INTO recovery_energy_workout_debit
                        (workout_id, occurred_at, title, cost, formula_version)
                    VALUES ('parent', 100, 'Push Day', 20, 1)
                    """)
            }

            #expect(throws: (any Error).self) {
                try database.writer.write { db in
                    try db.execute(sql: """
                        INSERT INTO recovery_energy_workout_debit
                            (workout_id, occurred_at, title, cost, formula_version)
                        VALUES ('missing', 100, 'Missing', 20, 1)
                    """)
                }
            }
            #expect(throws: (any Error).self) {
                try database.writer.write { db in
                    try db.execute(sql: """
                        INSERT INTO recovery_energy_workout_debit
                            (workout_id, occurred_at, title, cost, formula_version)
                        VALUES ('parent', 100, 'Push Day', 20, 1)
                        """)
                }
            }
            try database.writer.write { db in
                for id in ["negative-cost", "large-cost", "bad-version"] {
                    try db.execute(
                        sql: """
                            INSERT INTO xp_award (workout_id, kind, occurred_at)
                            VALUES (?, 'earned', 100)
                            """,
                        arguments: [id]
                    )
                    try db.execute(
                        sql: """
                            INSERT INTO workout_log
                                (workout_id, title, started_at, ended_at)
                            VALUES (?, 'Invalid', 40, 100)
                            """,
                        arguments: [id]
                    )
                }
            }
            for (id, cost, version) in [
                ("negative-cost", -1, 1),
                ("large-cost", 101, 1),
                ("bad-version", 20, 0)
            ] {
                #expect(throws: (any Error).self) {
                    try database.writer.write { db in
                        try db.execute(sql: """
                            INSERT INTO recovery_energy_workout_debit
                                (workout_id, occurred_at, title, cost, formula_version)
                            VALUES (?, 100, 'Invalid', ?, ?)
                            """, arguments: [id, cost, version])
                    }
                }
            }
        }

        let reopened = try IronroadDatabase(path: path)
        let row = try reopened.writer.read { db in
            try Row.fetchOne(
                db,
                sql: """
                    SELECT sequence, workout_id, cost, formula_version
                    FROM recovery_energy_workout_debit
                    """
            )
        }
        #expect(row?["sequence"] as Int64? == 1)
        #expect(row?["workout_id"] as String? == "parent")
        #expect(row?["cost"] as Int? == 20)
        #expect(row?["formula_version"] as Int? == 1)

        let migrations = try reopened.writer.read { db in
            try String.fetchAll(
                db,
                sql: "SELECT identifier FROM grdb_migrations"
            )
        }
        #expect(migrations.contains("v4-recovery-energy-workout-debits"))
    }

    @Test("Energy XP migration leaves legacy v4 debits at unlabeled 1x")
    func recoveryEnergyXPMigrationDoesNotBackfillLegacyDebits() throws {
        let queue = try DatabaseQueue()
        let migrator = IronroadDatabase.migrator
        try migrator.migrate(
            queue,
            upTo: "v4-recovery-energy-workout-debits"
        )
        try queue.write { db in
            try db.execute(sql: """
                INSERT INTO xp_award (workout_id, kind, occurred_at)
                VALUES ('legacy-energy', 'earned', 100)
                """)
            try db.execute(sql: """
                INSERT INTO xp_event
                    (workout_id, skill, xp, kind, occurred_at)
                VALUES ('legacy-energy', 'chest', 100, 'earned', 100)
                """)
            try db.execute(sql: """
                INSERT INTO workout_log
                    (workout_id, title, started_at, ended_at)
                VALUES ('legacy-energy', 'Legacy', 40, 100)
                """)
            try db.execute(sql: """
                INSERT INTO recovery_energy_workout_debit
                    (workout_id, occurred_at, title, cost, formula_version)
                VALUES ('legacy-energy', 100, 'Legacy', 20, 1)
                """)
        }

        try migrator.migrate(queue)

        let facts = try queue.read { db -> (Int, Double) in
            let outcomeCount = try Int.fetchOne(
                db,
                sql: """
                    SELECT COUNT(*)
                    FROM recovery_energy_xp_outcome
                    WHERE workout_id = 'legacy-energy'
                    """
            ) ?? -1
            let effectiveXP = try Double.fetchOne(
                db,
                sql: """
                    SELECT event.xp * COALESCE(
                        outcome.multiplier_numerator * 1.0
                            / outcome.multiplier_denominator,
                        1.0
                    )
                    FROM xp_event event
                    LEFT JOIN recovery_energy_xp_outcome outcome
                      ON outcome.workout_id = event.workout_id
                    WHERE event.workout_id = 'legacy-energy'
                    """
            ) ?? -1
            return (outcomeCount, effectiveXP)
        }
        #expect(facts.0 == 0)
        #expect(facts.1 == 100)
    }

    @Test("v6 drops only synthetic pending challenges and v7 versions every retained row")
    func recoveryEnergyXPDeadlineMigration() throws {
        let queue = try DatabaseQueue()
        let migrator = IronroadDatabase.migrator
        try migrator.migrate(queue, upTo: "v5-recovery-energy-xp")
        let runtimeChallenge = UUID().uuidString.lowercased()
        try queue.write { db in
            for workoutID in [
                "synthetic-legacy",
                "runtime-pending",
                "terminal-applied",
                "terminal-neutral"
            ] {
                try db.execute(
                    sql: """
                        INSERT INTO xp_award (workout_id, kind, occurred_at)
                        VALUES (?, 'earned', 100)
                        """,
                    arguments: [workoutID]
                )
                try db.execute(
                    sql: """
                        INSERT INTO workout_log
                            (workout_id, title, started_at, ended_at)
                        VALUES (?, 'Pending', 40, 100)
                        """,
                    arguments: [workoutID]
                )
                try db.execute(
                    sql: """
                        INSERT INTO recovery_energy_workout_debit
                            (workout_id, started_at, occurred_at, title, cost,
                             formula_version)
                        VALUES (?, 40, 100, 'Pending', 20, 1)
                        """,
                    arguments: [workoutID]
                )
            }
            try db.execute(
                sql: """
                    INSERT INTO recovery_energy_xp_outcome (
                        workout_id, challenge, status,
                        multiplier_numerator, multiplier_denominator,
                        formula_version
                    ) VALUES ('synthetic-legacy', ?, 'pending', 1, 1, 1)
                    """,
                arguments: [String(repeating: "a", count: 48)]
            )
            try db.execute(
                sql: """
                    INSERT INTO recovery_energy_xp_outcome (
                        workout_id, challenge, status,
                        multiplier_numerator, multiplier_denominator,
                        formula_version
                    ) VALUES ('runtime-pending', ?, 'pending', 1, 1, 1)
                    """,
                    arguments: [runtimeChallenge]
            )
            try db.execute(
                sql: """
                    INSERT INTO recovery_energy_xp_outcome (
                        workout_id, challenge, status, pre_workout_balance,
                        tier, multiplier_numerator, multiplier_denominator,
                        formula_version, energy_rules_version,
                        store_instance_id, ledger_revision, workout_cursor,
                        computed_at, evidence_status, finalized_at
                    ) VALUES (
                        'terminal-applied', ?, 'applied', 9, 'exhausted',
                        1, 4, 1, 1, 'legacy-store', 3, 4, 80,
                        'complete', 90
                    )
                    """,
                arguments: [String(repeating: "b", count: 48)]
            )
            try db.execute(
                sql: """
                    INSERT INTO recovery_energy_xp_outcome (
                        workout_id, challenge, status, pre_workout_balance,
                        tier, multiplier_numerator, multiplier_denominator,
                        formula_version, energy_rules_version,
                        store_instance_id, ledger_revision, workout_cursor,
                        computed_at, evidence_status, finalized_at
                    ) VALUES (
                        'terminal-neutral', ?, 'neutralUnavailable', NULL, NULL,
                        1, 1, 1, 1, 'legacy-store', 3, 4, 85,
                        'recoveryUnavailable', 95
                    )
                    """,
                arguments: [String(repeating: "c", count: 48)]
            )
        }

        let beforeMigration = Date().timeIntervalSince1970
        try migrator.migrate(
            queue,
            upTo: "v6-recovery-energy-xp-deadline"
        )
        let afterMigration = Date().timeIntervalSince1970

        let rows = try queue.read { db in
            try Row.fetchAll(
                db,
                sql: """
                    SELECT workout_id, challenge, status, deadline_at,
                           finalized_at
                    FROM recovery_energy_xp_outcome
                    ORDER BY workout_id
                    """
            )
        }
        #expect(rows.count == 3)
        let byWorkout = Dictionary(uniqueKeysWithValues: rows.map { row in
            (row["workout_id"] as String, row)
        })
        #expect(byWorkout["synthetic-legacy"] == nil)

        let runtime = try #require(byWorkout["runtime-pending"])
        #expect(runtime["challenge"] as String? == runtimeChallenge)
        #expect(runtime["status"] as String? == "pending")
        #expect(runtime["finalized_at"] as Double? == nil)
        let deadline = try #require(runtime["deadline_at"] as Double?)
        #expect(deadline >= beforeMigration + 86_400)
        #expect(deadline <= afterMigration + 86_400)

        let applied = try #require(byWorkout["terminal-applied"])
        #expect(applied["challenge"] as String?
            == String(repeating: "b", count: 48))
        #expect(applied["status"] as String? == "applied")
        #expect(applied["deadline_at"] as Double? == 90)
        #expect(applied["finalized_at"] as Double? == 90)

        let neutral = try #require(byWorkout["terminal-neutral"])
        #expect(neutral["challenge"] as String?
            == String(repeating: "c", count: 48))
        #expect(neutral["status"] as String? == "neutralUnavailable")
        #expect(neutral["deadline_at"] as Double? == 95)
        #expect(neutral["finalized_at"] as Double? == 95)

        try migrator.migrate(queue)
        let versionedRows = try queue.read { db in
            try Row.fetchAll(
                db,
                sql: """
                    SELECT workout_id, status, evidence_version,
                           issued_energy_rules_version
                    FROM recovery_energy_xp_outcome
                    ORDER BY workout_id
                    """
            )
        }
        #expect(versionedRows.count == 3)
        for row in versionedRows {
            #expect(row["evidence_version"] as Int? == 1)
            #expect(row["issued_energy_rules_version"] as Int? == 1)
        }
        #expect(
            versionedRows.map { $0["status"] as String }
                == ["pending", "applied", "neutralUnavailable"]
        )
    }

    @Test("A workout and kind can only have one award sentinel")
    func workoutKindAwardUniqueness() throws {
        let database = try IronroadDatabase.inMemory()

        try database.writer.write { db in
            try db.execute(
                sql: """
                    INSERT INTO xp_award (workout_id, kind, occurred_at)
                    VALUES ('w1', 'earned', 0)
                    """
            )
        }

        #expect(throws: (any Error).self) {
            try database.writer.write { db in
                try db.execute(
                    sql: """
                        INSERT INTO xp_award (workout_id, kind, occurred_at)
                        VALUES ('w1', 'earned', 1)
                        """
                )
            }
        }
    }

    @Test("The same workout may record earned and granted awards separately")
    func earnedAndGrantedCoexist() throws {
        let database = try IronroadDatabase.inMemory()
        try database.writer.write { db in
            try db.execute(sql: """
                INSERT INTO xp_award (workout_id, kind, occurred_at)
                VALUES ('w1', 'earned', 0), ('w1', 'granted', 0)
                """)
        }

        let count = try database.writer.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM xp_award") ?? 0
        }
        #expect(count == 2)
    }

    @Test("A workout, skill and kind can only have one XP event")
    func xpEventUniqueness() throws {
        let database = try IronroadDatabase.inMemory()

        try database.writer.write { db in
            try db.execute(sql: """
                INSERT INTO xp_award (workout_id, kind, occurred_at)
                VALUES ('w1', 'earned', 0)
                """)
            try db.execute(sql: """
                INSERT INTO xp_event (workout_id, skill, xp, kind, occurred_at)
                VALUES ('w1', 'chest', 100.0, 'earned', 0)
                """)
        }

        #expect(throws: (any Error).self) {
            try database.writer.write { db in
                try db.execute(sql: """
                    INSERT INTO xp_event (workout_id, skill, xp, kind, occurred_at)
                    VALUES ('w1', 'chest', 100.0, 'earned', 0)
                    """)
            }
        }
    }

    @Test("XP events require their workout-kind award sentinel")
    func xpEventRequiresAward() throws {
        let database = try IronroadDatabase.inMemory()

        #expect(throws: (any Error).self) {
            try database.writer.write { db in
                try db.execute(sql: """
                    INSERT INTO xp_event (workout_id, skill, xp, kind, occurred_at)
                    VALUES ('w1', 'chest', 100.0, 'earned', 0)
                    """)
            }
        }
    }

    @Test("The schema rejects negative XP")
    func negativeXPRejected() throws {
        let database = try IronroadDatabase.inMemory()
        try database.writer.write { db in
            try db.execute(sql: """
                INSERT INTO xp_award (workout_id, kind, occurred_at)
                VALUES ('w1', 'earned', 0)
                """)
        }

        #expect(throws: (any Error).self) {
            try database.writer.write { db in
                try db.execute(sql: """
                    INSERT INTO xp_event (workout_id, skill, xp, kind, occurred_at)
                    VALUES ('w1', 'chest', -0.1, 'earned', 0)
                    """)
            }
        }
    }

    @Test("Exercise templates preserve custom status including unknown")
    func customTemplateStatusPreserved() throws {
        let database = try IronroadDatabase.inMemory()
        try database.writer.write { db in
            try db.execute(sql: """
                INSERT INTO exercise_template (id, is_custom, fetched_at)
                VALUES ('standard', 0, 0), ('custom', 1, 0), ('unknown', NULL, 0)
                """)
        }

        let statuses = try database.writer.read { db -> [String: Int?] in
            let rows = try Row.fetchAll(
                db,
                sql: "SELECT id, is_custom FROM exercise_template ORDER BY id"
            )
            return rows.reduce(into: [:]) { result, row in
                let id: String = row["id"]
                let isCustom: Int? = row["is_custom"]
                result[id] = isCustom
            }
        }

        #expect(statuses["standard"] == 0)
        #expect(statuses["custom"] == 1)
        #expect(statuses.keys.contains("unknown"))
        guard case .some(.none) = statuses["unknown"] else {
            Issue.record("Expected the unknown custom status to round-trip as SQL NULL")
            return
        }
    }

    @Test("v9 is additive and fences legacy Energy rows from notifications")
    func testMigrationDoesNotBackfillLegacyAwards() throws {
        let queue = try DatabaseQueue()
        let migrator = IronroadDatabase.migrator
        try migrator.migrate(queue, upTo: "v8-equipment-drops")
        try queue.write { db in
            try db.execute(sql: """
                INSERT INTO xp_award (workout_id, kind, occurred_at)
                VALUES ('legacy-v8', 'earned', 100)
                """)
            try db.execute(sql: """
                INSERT INTO xp_event (workout_id, skill, xp, kind, occurred_at)
                VALUES ('legacy-v8', 'chest', 100, 'earned', 100)
                """)
            try db.execute(sql: """
                INSERT INTO workout_log (workout_id, title, started_at, ended_at)
                VALUES ('legacy-v8', 'Legacy workout', 40, 100)
                """)
            try db.execute(sql: """
                INSERT INTO recovery_energy_workout_debit
                    (workout_id, started_at, occurred_at, title, cost, formula_version)
                VALUES ('legacy-v8', 40, 100, 'Legacy workout', 20, 1)
                """)
            try db.execute(sql: """
                INSERT INTO recovery_energy_xp_outcome (
                    workout_id, challenge, status, deadline_at,
                    multiplier_numerator, multiplier_denominator,
                    formula_version, evidence_version,
                    issued_energy_rules_version
                ) VALUES ('legacy-v8', 'legacy-challenge', 'pending', 200, 1, 1, 1, 1, 1)
                """)
        }

        try migrator.migrate(queue)

        let facts = try queue.read { db -> (Double, Int?, Int, Int, Int) in
            let xp = try Double.fetchOne(
                db,
                sql: "SELECT xp FROM xp_event WHERE workout_id = 'legacy-v8'"
            ) ?? -1
            let marker = try Int.fetchOne(
                db,
                sql: "SELECT event_schema_version FROM recovery_energy_xp_outcome WHERE workout_id = 'legacy-v8'"
            )
            let events = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM game_event") ?? -1
            let revision = try Int.fetchOne(db, sql: "SELECT revision FROM notification_preference WHERE singleton_id = 1") ?? -1
            let enabledCount = try Int.fetchOne(db, sql: """
                SELECT workout_summaries + level_ups + loot_ready
                     + zero_xp_diagnostics + decay_warnings + bonus_events
                FROM notification_preference WHERE singleton_id = 1
                """) ?? -1
            return (xp, marker, events, revision, enabledCount)
        }
        #expect(facts.0 == 100)
        #expect(facts.1 == nil)
        #expect(facts.2 == 0)
        #expect(facts.3 == 1)
        #expect(facts.4 == 6)
    }

    @Test("v9 constraints reject partial terminal and unsafe presentation rows")
    func workoutOutcomeConstraints() throws {
        let database = try IronroadDatabase.inMemory()
        try database.writer.write { db in
            try db.execute(sql: """
                INSERT INTO xp_award (workout_id, kind, occurred_at)
                VALUES ('w-v9', 'earned', 100)
                """)
            try db.execute(sql: """
                INSERT INTO workout_log (workout_id, title, started_at, ended_at)
                VALUES ('w-v9', 'Workout', 40, 100)
                """)
        }

        #expect(throws: (any Error).self) {
            try database.writer.write { db in
                try db.execute(sql: """
                    INSERT INTO game_event (
                        event_id, schema_version, source, source_workout_id,
                        workout_id, workout_title, occurred_at, created_at,
                        state, finalized_at
                    ) VALUES (
                        'evt_0123456789abcdef0123456789abcdef', 1, 'hevy',
                        'w-v9', 'w-v9', 'Workout', 100, 100, 'terminal', 101
                    )
                    """)
            }
        }

        try database.writer.write { db in
            try db.execute(sql: """
                INSERT INTO game_event (
                    event_id, schema_version, source, source_workout_id,
                    workout_id, workout_title, occurred_at, created_at, state
                ) VALUES (
                    'evt_0123456789abcdef0123456789abcdef', 1, 'hevy',
                    'w-v9', 'w-v9', 'Workout', 100, 100, 'pending'
                )
                """)
        }

        #expect(throws: (any Error).self) {
            try database.writer.write { db in
                try db.execute(sql: """
                    INSERT INTO game_event_presentation (
                        event_id, content_version, category,
                        category_identifier, title, body, icon_token,
                        action_identifier, action_title, route
                    ) VALUES (
                        'evt_0123456789abcdef0123456789abcdef', 1,
                        'workoutSummary', 'IRONROAD_WORKOUT_SUMMARY_V1',
                        'Bad' || char(10) || 'title', 'Body', 'adventureLog',
                        'VIEW_WORKOUT', 'View workout', 'workout_outcome'
                    )
                    """)
            }
        }
    }
}

private func removeDatabaseFiles(at path: String) {
    let fileManager = FileManager.default
    for suffix in ["", "-shm", "-wal"] {
        try? fileManager.removeItem(atPath: path + suffix)
    }
}
