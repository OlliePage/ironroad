import Foundation
import GRDB
import QuietSQLite
import Testing

@testable import IronroadPersistence

@Suite("Database schema")
struct DatabaseTests {

    /// While it counts, these tests take three times as long on Linux: see
    /// `Tests/QuietSQLite`. One database is open here, so 0 means not counting.
    @Test("SQLite isn't counting memory while the tests run")
    func memoryIsNotCounted() throws {
        let database = try IronroadDatabase.inMemory()
        #expect(quietSQLiteBytesCounted() == 0)
        #expect(try database.writer.read { try $0.tableExists("ingest") })
    }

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
        #expect(tables.contains("skill_decay_event"))
        #expect(tables.contains("journey_spend"))
        #expect(tables.contains("muscle_memory_event"))
        #expect(tables.contains("derived_award"))
        #expect(tables.contains("skill_pet"))
        #expect(tables.contains("session_drop"))
        #expect(tables.contains("shop_transaction"))
        #expect(tables.contains("workout_revision"))
        #expect(tables.contains("reconciliation_cursor"))
        #expect(tables.contains("journey_node_event"))
        #expect(tables.contains("clue_scroll"))
        #expect(tables.contains("journey_gather"))
        #expect(tables.contains("workout_exercise_attribution"))
        #expect(tables.contains("session_drop_roll"))
        #expect(tables.contains("projection_run"))
    }

    @Test("v23-scoring-version adds scoring_version to workout_log and derived_award, and deleted_at to workout_log")
    func v23AddedColumnsExist() throws {
        let database = try IronroadDatabase.inMemory()

        func column(_ name: String, on table: String) throws -> Row {
            try #require(try database.writer.read { db in
                try Row.fetchAll(db, sql: "SELECT * FROM pragma_table_info('\(table)')")
                    .first { $0["name"] as String == name }
            })
        }

        let workoutLogVersion = try column("scoring_version", on: "workout_log")
        #expect(workoutLogVersion["type"] as String == "INTEGER")
        #expect(workoutLogVersion["notnull"] as Int == 1)
        #expect(workoutLogVersion["dflt_value"] as String? == "1")

        let workoutLogDeletedAt = try column("deleted_at", on: "workout_log")
        #expect(workoutLogDeletedAt["type"] as String == "DOUBLE")
        #expect(workoutLogDeletedAt["notnull"] as Int == 0)
        #expect(workoutLogDeletedAt["dflt_value"] as String? == nil)

        let derivedAwardVersion = try column("scoring_version", on: "derived_award")
        #expect(derivedAwardVersion["type"] as String == "INTEGER")
        #expect(derivedAwardVersion["notnull"] as Int == 1)
        #expect(derivedAwardVersion["dflt_value"] as String? == "1")
    }

    @Test("v23-scoring-version's three new tables carry the plan's exact columns, plus v84's table version")
    func v23NewTablesHaveExpectedColumns() throws {
        let database = try IronroadDatabase.inMemory()
        let expectedColumns: [String: [String]] = [
            "workout_exercise_attribution": [
                "user_id", "workout_id", "exercise_index", "skill", "share"
            ],
            "session_drop_roll": [
                "user_id", "workout_id", "entry_index", "roll", "table_version"
            ],
            "projection_run": [
                "id", "user_id", "reason", "from_workout_id", "started_at",
                "finished_at", "workouts_replayed", "levels_changed_json"
            ]
        ]

        try database.writer.read { db in
            for (table, expected) in expectedColumns {
                let names = try String.fetchAll(
                    db,
                    sql: "SELECT name FROM pragma_table_info('\(table)') ORDER BY cid"
                )
                #expect(names == expected, "\(table) columns")
            }

            #expect(try foreignKeyShape(
                table: "workout_exercise_attribution", in: db
            ) == [
                "workout_id->workout_exercise.workout_id|RESTRICT|RESTRICT",
                "exercise_index->workout_exercise.exercise_index|RESTRICT|RESTRICT"
            ])
        }
    }

    @Test("clue_scroll carries nullable roll and chance columns, bounded by CHECK constraints (fixer pass M4)")
    func clueScrollHasRollAndChanceColumns() async throws {
        let database = try IronroadDatabase.inMemory()
        let columns = try await database.writer.read { db in
            try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT * FROM pragma_table_info('clue_scroll') ORDER BY cid")
        }
        let rollColumn = try #require(columns.first { $0["name"] as String == "roll" })
        let chanceColumn = try #require(columns.first { $0["name"] as String == "chance" })
        #expect(rollColumn["notnull"] as Int == 0)
        #expect(chanceColumn["notnull"] as Int == 0)

        func insert(sourceRef: String, roll: Double?, chance: Double?) async throws {
            try await database.writer.write { db in
                try db.execute(
                    sql: """
                        INSERT INTO clue_scroll (
                            user_id, source, source_ref, template, params_json, condition_text,
                            target, issued_at, reward_json, roll, chance
                        ) VALUES ('owner', 'event', ?, 'sessions_since_issue', '{}', 'text', 3, 0, '[]', ?, ?)
                        """,
                    arguments: [sourceRef, roll, chance]
                )
            }
        }

        // Both NULL (the event seam's own shape) and a valid roll/chance
        // pair both insert cleanly.
        try await insert(sourceRef: "ref-null", roll: nil, chance: nil)
        try await insert(sourceRef: "ref-ok", roll: 0.05, chance: 0.1)

        // `roll` must be strictly less than 1.
        await #expect(throws: (any Error).self) {
            try await insert(sourceRef: "ref-bad-roll", roll: 1.0, chance: 0.5)
        }
        // `chance` must not exceed 1.
        await #expect(throws: (any Error).self) {
            try await insert(sourceRef: "ref-bad-chance", roll: 0.05, chance: 1.5)
        }
        // `chance` must be strictly positive.
        await #expect(throws: (any Error).self) {
            try await insert(sourceRef: "ref-zero-chance", roll: 0, chance: 0)
        }

        let rowCount = try await database.writer.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM clue_scroll")
        }
        #expect(rowCount == 2)
    }

    @Test("clue_scroll has no expiry column after v29")
    func clueScrollHasNoExpiryColumn() throws {
        let database = try IronroadDatabase.inMemory()
        try database.writer.read { db in
            let columns = try db.columns(in: "clue_scroll").map(\.name)
            #expect(!columns.contains("expires_at"))
            #expect(columns.contains("issued_at"))
            #expect(columns.contains("completed_at"))
        }
    }

    @Test("journey_gather's table_id is bounded by a CHECK constraint against an empty string (fixer item 2)")
    func journeyGatherTableIDCannotBeEmpty() async throws {
        let database = try IronroadDatabase.inMemory()

        func insert(tableID: String, leg: Int) async throws {
            try await database.writer.write { db in
                try db.execute(
                    sql: """
                        INSERT INTO journey_gather
                            (user_id, region_id, leg, table_id, spend_ordinal, items_json, occurred_at)
                        VALUES ('owner', 'lowlands', ?, ?, 1, '[]', 0)
                        """,
                    arguments: [leg, tableID]
                )
            }
        }

        try await insert(tableID: "orchard", leg: 4)
        await #expect(throws: (any Error).self) {
            try await insert(tableID: "", leg: 10)
        }

        let rowCount = try await database.writer.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM journey_gather")
        }
        #expect(rowCount == 1)
    }

    @Test("journey_gather carries no index beyond its own unique constraint (fixer item 7)")
    func journeyGatherHasNoRedundantIndex() throws {
        let database = try IronroadDatabase.inMemory()
        let indexes = try database.writer.read { db in
            try String.fetchAll(
                db,
                sql: """
                    SELECT name FROM sqlite_master
                    WHERE type = 'index' AND tbl_name = 'journey_gather'
                    """
            )
        }
        // The leftmost prefix of `UNIQUE (user_id, region_id, leg,
        // spend_ordinal)` already serves any lookup by
        // `(user_id, region_id, leg)`; nothing reads this table any other
        // way, so `idx_journey_gather_user_leg` was dropped.
        #expect(!indexes.contains("idx_journey_gather_user_leg"))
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

    @Test("An in-memory database holds what one migrated on disk holds")
    func inMemoryMatchesAMigratedFile() throws {
        let path = NSTemporaryDirectory() + "migrated-\(UUID().uuidString).sqlite"
        defer { removeDatabaseFiles(at: path) }

        let inMemory = try contents(of: IronroadDatabase.inMemory())
        #expect(try inMemory == contents(of: IronroadDatabase(path: path)))
        #expect(
            inMemory["grdb_migrations"]?.count
                == IronroadDatabase.registeredMigrationIdentifiers.count
        )
    }

    @Test("Each in-memory database is its own")
    func inMemoryDatabasesAreSeparate() throws {
        let first = try IronroadDatabase.inMemory()
        try first.writer.write { db in
            try db.execute(sql: """
                INSERT INTO ingest (workout_id, state, since, user_id)
                VALUES ('w1', 'inFlight', 0, 'owner')
                """)
        }

        let second = try IronroadDatabase.inMemory()
        #expect(try contents(of: first)["ingest"]?.count == 1)
        #expect(try contents(of: second)["ingest"]?.count == 0)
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
            // A real v1 database has every v1 table. Forging only the two this
            // assertion reads made the fixture unrepresentative, and v9 - the
            // first migration to touch every table - caught it.
            try db.execute(sql: """
                CREATE TABLE ingest (
                    workout_id TEXT PRIMARY KEY NOT NULL,
                    state TEXT NOT NULL,
                    since DOUBLE NOT NULL,
                    error TEXT
                );
                CREATE TABLE rolling_best (
                    exercise_id TEXT PRIMARY KEY NOT NULL,
                    peak DOUBLE NOT NULL,
                    reference_value DOUBLE NOT NULL,
                    last_observation DOUBLE NOT NULL
                );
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
                CREATE UNIQUE INDEX idx_xp_event_unique
                    ON xp_event (workout_id, skill, kind);
                CREATE INDEX idx_xp_event_skill ON xp_event (skill);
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
                .workout(id: "legacy", for: .owner)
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
                // v73 widened the column for v2 effort costs (up to 150).
                ("large-cost", 151, 1),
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
                INSERT INTO xp_award (workout_id, kind, occurred_at) VALUES
                    ('legacy-pending', 'earned', 100),
                    ('legacy-terminal', 'earned', 200)
                """)
            try db.execute(sql: """
                INSERT INTO xp_event
                    (workout_id, skill, xp, kind, occurred_at) VALUES
                    ('legacy-pending', 'chest', 100.25, 'earned', 100),
                    ('legacy-terminal', 'triceps', 75.5, 'earned', 200)
                """)
            try db.execute(sql: """
                INSERT INTO workout_log
                    (workout_id, title, started_at, ended_at) VALUES
                    ('legacy-pending', 'Legacy pending', 40, 100),
                    ('legacy-terminal', 'Legacy terminal', 140, 200)
                """)
            try db.execute(sql: """
                INSERT INTO workout_exercise
                    (workout_id, exercise_index, title, template_id) VALUES
                    ('legacy-pending', 0, 'Bench press', 'bench'),
                    ('legacy-terminal', 0, 'Cable press', 'cable')
                """)
            try db.execute(sql: """
                INSERT INTO workout_set (
                    workout_id, exercise_index, set_index, set_type,
                    weight_kg, repetitions, is_scored, message
                ) VALUES
                    ('legacy-pending', 0, 0, 'normal', 100, 5, 1, NULL),
                    ('legacy-terminal', 0, 0, 'normal', 25, 12, 1, 'clean')
                """)
            try db.execute(sql: """
                INSERT INTO workout_set_xp (
                    workout_id, exercise_index, set_index, skill, xp
                ) VALUES
                    ('legacy-pending', 0, 0, 'chest', 100.25),
                    ('legacy-terminal', 0, 0, 'triceps', 75.5)
                """)
            try db.execute(sql: """
                INSERT INTO recovery_energy_workout_debit
                    (workout_id, started_at, occurred_at, title, cost,
                     formula_version) VALUES
                    ('legacy-pending', 40, 100, 'Legacy pending', 20, 1),
                    ('legacy-terminal', 140, 200, 'Legacy terminal', 30, 1)
                """)
            try db.execute(sql: """
                INSERT INTO recovery_energy_xp_outcome (
                    workout_id, challenge, status, deadline_at,
                    pre_workout_balance, tier,
                    multiplier_numerator, multiplier_denominator,
                    formula_version, energy_rules_version, store_instance_id,
                    ledger_revision, workout_cursor, computed_at,
                    evidence_status, finalized_at, evidence_version,
                    issued_energy_rules_version
                ) VALUES
                    ('legacy-pending', 'legacy-pending-challenge', 'pending',
                     300, NULL, NULL, 1, 1, 1, NULL, NULL, NULL, NULL, NULL,
                     NULL, NULL, 1, 1),
                    ('legacy-terminal', 'legacy-terminal-challenge', 'applied',
                     300, 90, 'freshLegs', 11, 10, 1, 1, 'legacy-store', 7,
                     2, 190, 'complete', 200, 1, 1)
                """)
            try db.execute(sql: """
                INSERT INTO equipment_drop (
                    item_id, slot, source_workout_id, base_workout_xp,
                    roll, chance, acquired_at, equipped_at
                ) VALUES
                    ('legacy-pending-item', 'head', 'legacy-pending', 100.25,
                     0.25, 0.5, 100, NULL),
                    ('legacy-terminal-item', 'hands', 'legacy-terminal', 75.5,
                     0.75, 0.8, 200, 205)
                """)
        }

        let before = try queue.read(snapshotV8WorkoutState)

        try migrator.migrate(queue)

        let facts = try queue.read { db -> ([String: [[DatabaseValue]]], [Int?], Int, Int, Int) in
            let markers = try Row.fetchAll(
                db,
                sql: """
                    SELECT event_schema_version
                    FROM recovery_energy_xp_outcome
                    ORDER BY workout_id
                    """
            ).map { $0["event_schema_version"] as Int? }
            let events = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM game_event") ?? -1
            let revision = try Int.fetchOne(db, sql: "SELECT revision FROM notification_preference WHERE singleton_id = 1") ?? -1
            let enabledCount = try Int.fetchOne(db, sql: """
                SELECT workout_summaries + level_ups + loot_ready
                     + zero_xp_diagnostics + decay_warnings + bonus_events
                FROM notification_preference WHERE singleton_id = 1
                """) ?? -1
            return (
                try snapshotV8WorkoutState(db), markers, events,
                revision, enabledCount
            )
        }
        #expect(facts.0 == before)
        #expect(facts.1 == [nil, nil])
        #expect(facts.2 == 0)
        #expect(facts.3 == 1)
        #expect(facts.4 == 6)
    }

    @Test("v9 declares its complete relational shape and indexed read paths")
    func workoutOutcomeSchemaAndQueryPlans() throws {
        let database = try IronroadDatabase.inMemory()
        let expectedColumns: [String: [String]] = [
            "game_event": ["user_id", 
                "event_id", "schema_version", "source", "source_workout_id",
                "workout_id", "workout_title", "occurred_at", "created_at",
                "state", "finalized_at", "energy_status", "energy_tier",
                "multiplier_numerator", "multiplier_denominator", "total_xp",
                "total_level_before", "total_level_after"
            ],
            "game_event_skill_award": ["schema_version", "user_id",
                "event_id", "ordinal", "skill", "xp_awarded",
                "total_xp_before", "total_xp_after", "level_before",
                "level_after", "muscle_memory_bonus_xp"
            ],
            "game_event_presentation": ["user_id", 
                "event_id", "content_version", "category",
                "category_identifier", "title", "body", "icon_token",
                "action_identifier", "action_title", "route"
            ],
            "event_receipt": ["user_id", "event_id", "created_at", "seen_at"],
            "notification_preference": ["user_id", 
                "singleton_id", "schema_version", "workout_summaries",
                "level_ups", "loot_ready", "zero_xp_diagnostics",
                "decay_warnings", "bonus_events", "revision", "updated_at"
            ],
            "device_push_registration": ["user_id",
                "installation_id", "platform", "environment", "topic",
                "token", "revision", "app_version", "enabled", "updated_at",
                "time_zone", "disabled_reason", "sign_in_id"
            ],
            "push_delivery": ["user_id",
                "delivery_id", "event_id", "installation_id", "platform",
                "registration_revision", "apns_id", "collapse_id", "state",
                "attempts", "created_at", "due_at", "expires_at", "lease_id",
                "lease_expires_at", "completed_at", "provider_status",
                "failure_kind", "failure_reason", "silent_sent"
            ]
        ]
        let expectedTypes: [String: [String]] = [
            "game_event": ["TEXT", 
                "TEXT", "INTEGER", "TEXT", "TEXT", "TEXT", "TEXT",
                "DOUBLE", "DOUBLE", "TEXT", "DOUBLE", "TEXT", "TEXT",
                "INTEGER", "INTEGER", "DOUBLE", "INTEGER", "INTEGER"
            ],
            "game_event_skill_award": ["INTEGER", "TEXT",
                "TEXT", "INTEGER", "TEXT", "DOUBLE", "DOUBLE", "DOUBLE",
                "INTEGER", "INTEGER", "DOUBLE"
            ],
            "game_event_presentation": ["TEXT", 
                "TEXT", "INTEGER", "TEXT", "TEXT", "TEXT", "TEXT", "TEXT",
                "TEXT", "TEXT", "TEXT"
            ],
            "event_receipt": ["TEXT", "TEXT", "DOUBLE", "DOUBLE"],
            "notification_preference": ["TEXT", 
                "INTEGER", "INTEGER", "INTEGER", "INTEGER", "INTEGER",
                "INTEGER", "INTEGER", "INTEGER", "INTEGER", "DOUBLE"
            ],
            "device_push_registration": ["TEXT",
                "TEXT", "TEXT", "TEXT", "TEXT", "BLOB", "INTEGER", "TEXT",
                "INTEGER", "DOUBLE", "TEXT", "TEXT", "TEXT"
            ],
            "push_delivery": ["TEXT",
                "TEXT", "TEXT", "TEXT", "TEXT", "INTEGER", "TEXT", "TEXT",
                "TEXT", "INTEGER", "DOUBLE", "DOUBLE", "DOUBLE", "TEXT",
                "DOUBLE", "DOUBLE", "INTEGER", "TEXT", "TEXT", "INTEGER"
            ]
        ]
        let nullableColumns: [String: Set<String>] = [
            "game_event": [
                "finalized_at", "energy_status", "energy_tier",
                "multiplier_numerator", "multiplier_denominator", "total_xp",
                "total_level_before", "total_level_after"
            ],
            "event_receipt": ["seen_at"],
            "device_push_registration": ["disabled_reason", "sign_in_id"],
            "push_delivery": [
                "lease_id", "lease_expires_at", "completed_at",
                "provider_status", "failure_kind", "failure_reason"
            ]
        ]
        let primaryKeys: [String: [String: Int]] = [
            "game_event": ["event_id": 1],
            "game_event_skill_award": ["event_id": 1, "skill": 2],
            "game_event_presentation": ["event_id": 1],
            "event_receipt": ["event_id": 1],
            "notification_preference": ["user_id": 1, "singleton_id": 2],
            "device_push_registration": [
                "installation_id": 1, "platform": 2
            ],
            "push_delivery": ["delivery_id": 1]
        ]

        try database.writer.read { db in
            for (table, expected) in expectedColumns {
                let rows = try Row.fetchAll(
                    db,
                    sql: "SELECT * FROM pragma_table_info('\(table)') ORDER BY cid"
                )
                #expect(rows.map { $0["name"] as String } == expected)
                #expect(rows.map { $0["type"] as String } == expectedTypes[table])
                for row in rows {
                    let name: String = row["name"]
                    let expectedNotNull = !(nullableColumns[table] ?? []).contains(name)
                    #expect((row["notnull"] as Int == 1) == expectedNotNull)
                    let defaultValue: String? = row["dflt_value"]
                    // user_id defaults to the owner: the column is added to
                    // tables that already have rows in no database yet, but the
                    // default is what lets existing insert paths keep working
                    // until each store threads the identity explicitly.
                    let expectedDefault: String?
                    if name == "user_id" {
                        expectedDefault = "'owner'"
                    } else if table == "push_delivery" && name == "attempts" {
                        expectedDefault = "0"
                    } else if table == "push_delivery" && name == "silent_sent" {
                        // D4 follow-up (quiet hours ignored in-app): additive
                        // column, no CHECK possible on ADD COLUMN; see
                        // v56-quiet-hours-silent-push.
                        expectedDefault = "0"
                    } else if table == "game_event_skill_award" && name == "schema_version" {
                        expectedDefault = "1"
                    } else if table == "device_push_registration" && name == "time_zone" {
                        // The fallback until a phone reports a real zone
                        // (D4, quiet hours); see v51-device-time-zone.
                        expectedDefault = "'Europe/London'"
                    } else if table == "game_event_skill_award" && name == "muscle_memory_bonus_xp" {
                        expectedDefault = "0"
                    } else {
                        expectedDefault = nil
                    }
                    #expect(defaultValue == expectedDefault)
                    let expectedPrimaryKey = primaryKeys[table]?[name] ?? 0
                    #expect(row["pk"] as Int == expectedPrimaryKey)
                }
            }
            #expect(try String.fetchAll(
                db,
                sql: """
                    SELECT name
                    FROM pragma_table_info('recovery_energy_xp_outcome')
                    ORDER BY cid
                    """
            ).suffix(12) == ["event_schema_version", "finalization_policy", "evidence_source", "energy_snapshot_row",
                "estimate_debit_high_water", "check_closes_at", "check_confirmed_at", "scored_status", "scored_tier",
                "scored_balance", "scored_multiplier_numerator", "scored_multiplier_denominator"])

            #expect(try foreignKeyShape(table: "game_event", in: db) == [
                "workout_id->workout_log.workout_id|RESTRICT|RESTRICT"
            ])
            let terminalChildren = [
                "game_event_skill_award", "game_event_presentation",
                "event_receipt"
            ]
            for table in terminalChildren {
                var expected: Set<String> = [
                    "event_id->game_event.event_id|RESTRICT|RESTRICT"
                ]
                if table == "game_event_skill_award" {
                    expected.insert("user_id->game_event.user_id|RESTRICT|RESTRICT")
                    expected.insert("schema_version->game_event.schema_version|RESTRICT|RESTRICT")
                }
                #expect(try foreignKeyShape(table: table, in: db) == expected)
            }
            #expect(try foreignKeyShape(table: "push_delivery", in: db) == [
                "event_id->game_event.event_id|RESTRICT|RESTRICT",
                "installation_id->device_push_registration.installation_id|RESTRICT|RESTRICT",
                "platform->device_push_registration.platform|RESTRICT|RESTRICT"
            ])

            let indexes: [String: [String]] = [
                "idx_game_event_terminal_order": [
                    "state", "finalized_at", "event_id"
                ],
                "idx_event_receipt_unseen": ["seen_at", "event_id"],
                "idx_device_push_active_token": ["user_id", 
                    "environment", "topic", "token"
                ],
                "idx_device_push_active": [
                    "enabled", "environment", "platform"
                ],
                "idx_push_delivery_due": ["state", "due_at", "expires_at"]
            ]
            for (index, expected) in indexes {
                let actual = try String.fetchAll(
                    db,
                    sql: "SELECT name FROM pragma_index_info('\(index)') ORDER BY seqno"
                )
                #expect(actual == expected)
            }
            let activeToken = try #require(try Row.fetchOne(
                db,
                sql: """
                    SELECT `unique`, partial
                    FROM pragma_index_list('device_push_registration')
                    WHERE name = 'idx_device_push_active_token'
                    """
            ))
            #expect(activeToken["unique"] as Int == 1)
            #expect(activeToken["partial"] as Int == 1)

            let eventSQL = normalisedSchemaSQL(try #require(try String.fetchOne(
                db,
                sql: "SELECT sql FROM sqlite_master WHERE type = 'table' AND name = 'game_event'"
            )))
            #expect(eventSQL.contains(
                "unique (source, source_workout_id, schema_version)"
            ))
            #expect(eventSQL.contains("state = 'pending'"))
            #expect(eventSQL.contains("state = 'terminal'"))
            let awardSQL = normalisedSchemaSQL(try #require(try String.fetchOne(
                db,
                sql: "SELECT sql FROM sqlite_master WHERE type = 'table' AND name = 'game_event_skill_award'"
            )))
            #expect(awardSQL.contains("primary key (event_id, skill)"))
            #expect(awardSQL.contains("unique (event_id, ordinal)"))
            let deliverySQL = normalisedSchemaSQL(try #require(try String.fetchOne(
                db,
                sql: "SELECT sql FROM sqlite_master WHERE type = 'table' AND name = 'push_delivery'"
            )))
            #expect(deliverySQL.contains("apns_id text not null unique"))
            #expect(deliverySQL.contains(
                "unique ( event_id, installation_id, platform, registration_revision )"
            ))
            #expect(deliverySQL.contains(
                "state = 'leased' and lease_id is not null"
            ))

            let plans: [(String, String)] = [
                ("idx_game_event_terminal_order", """
                    SELECT event.event_id
                    FROM game_event event
                    JOIN event_receipt receipt
                      ON receipt.event_id = event.event_id
                    WHERE event.state = 'terminal'
                      AND receipt.seen_at IS NULL
                    ORDER BY event.finalized_at ASC, event.event_id ASC
                    LIMIT 21
                    """),
                ("idx_event_receipt_unseen", """
                    SELECT COUNT(*)
                    FROM game_event event
                    JOIN event_receipt receipt
                      ON receipt.event_id = event.event_id
                    WHERE event.state = 'terminal'
                      AND receipt.seen_at IS NULL
                    """),
                ("idx_device_push_active", """
                    SELECT installation_id FROM device_push_registration
                    WHERE enabled = 1 AND environment = 'sandbox'
                      AND platform = 'ios'
                    """),
                ("idx_push_delivery_due", """
                    SELECT delivery.delivery_id
                    FROM push_delivery delivery
                    JOIN device_push_registration registration
                      ON registration.installation_id = delivery.installation_id
                     AND registration.platform = delivery.platform
                     AND registration.revision = delivery.registration_revision
                     AND registration.enabled = 1
                    WHERE delivery.expires_at > 100
                      AND (
                        (delivery.state IN ('pending', 'retry_wait')
                            AND delivery.due_at <= 100)
                        OR (delivery.state = 'leased'
                            AND delivery.lease_expires_at <= 100)
                      )
                    ORDER BY delivery.due_at ASC,
                             delivery.created_at ASC,
                             delivery.delivery_id ASC
                    LIMIT 20
                    """)
            ]
            for (index, query) in plans {
                let plan = try queryPlan(query, in: db)
                #expect(plan.contains(index))
            }
        }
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
                    UPDATE game_event SET finalized_at = 101
                    WHERE event_id = 'evt_0123456789abcdef0123456789abcdef'
                    """)
            }
        }

        // Even a structurally valid child is forbidden while the event is
        // pending; the trigger is independent of presentation validation.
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
                        'Pending title', 'Body', 'adventureLog',
                        'VIEW_WORKOUT', 'View workout', 'workout_outcome'
                    )
                    """)
            }
        }

        try database.writer.write { db in
            try db.execute(sql: """
                UPDATE game_event
                SET state = 'terminal', finalized_at = 101,
                    energy_status = 'applied', energy_tier = 'normal',
                    multiplier_numerator = 1, multiplier_denominator = 1,
                    total_xp = 100, total_level_before = 15,
                    total_level_after = 16
                WHERE event_id = 'evt_0123456789abcdef0123456789abcdef'
                """)
        }
        let completeTerminal = try database.writer.read { db in
            try Row.fetchOne(
                db,
                sql: """
                    SELECT state, finalized_at, energy_status, energy_tier,
                           multiplier_numerator, multiplier_denominator,
                           total_xp, total_level_before, total_level_after
                    FROM game_event
                    WHERE event_id = 'evt_0123456789abcdef0123456789abcdef'
                    """
            )
        }
        #expect(completeTerminal?["state"] as String? == "terminal")
        #expect(completeTerminal?["total_level_after"] as Int? == 16)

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

    @Test("v54 deletes only coin balances from bag_item and open pile_item rows, leaving other stacks, recovered pile history and all history untouched")
    func coinsRetiredMigrationDeletesOnlyCoinBalances() throws {
        let queue = try DatabaseQueue()
        let migrator = IronroadDatabase.migrator
        try migrator.migrate(queue, upTo: "v49-visitor-arrival-push")
        try queue.write { db in
            try db.execute(sql: """
                INSERT INTO fight (user_id, species_id, seed, rules_version, input_json, opened_at)
                VALUES ('alice', 'moor_bandit', '000000000000002a', 2, '{}', 1788270000)
                """)
            try db.execute(sql: """
                INSERT INTO bag_item (user_id, item_id, quantity, updated_at) VALUES
                    ('alice', 'coins', 40, 1788270000),
                    ('alice', 'bread', 3, 1788270000),
                    ('bob', 'coins', 12, 1788270000),
                    ('bob', 'stew', 1, 1788270000)
                """)
            try db.execute(sql: """
                INSERT INTO pile_item (user_id, fight_id, item_id, quantity, dropped_at) VALUES
                    ('alice', 1, 'coins', 8, 1788270000),
                    ('alice', 1, 'bread', 1, 1788270000)
                """)
            // A pile that was already recovered before this migration ran:
            // its coin row is closed history (already folded into the bag,
            // or already shown to the player as lost), not a live balance,
            // so it must survive untouched — same principle as `fight_drop`
            // and `shop_transaction` below.
            try db.execute(sql: """
                INSERT INTO pile_item (user_id, fight_id, item_id, quantity, dropped_at, recovered_at) VALUES
                    ('alice', 1, 'coins', 5, 1788270000, 1788280000)
                """)
            try db.execute(sql: """
                INSERT INTO fight_drop (fight_id, user_id, item_id, quantity) VALUES
                    (1, 'alice', 'coins', 6),
                    (1, 'alice', 'bread', 2)
                """)
            try db.execute(sql: """
                INSERT INTO shop_transaction
                    (user_id, transaction_id, kind, item_id, quantity, coins, day, occurred_at)
                VALUES
                    ('alice', 'txn-1', 'sell', 'bread', 1, 5, 1, 1788270000)
                """)
        }

        try migrator.migrate(queue)

        let (bag, pile, drops, shop, migrations) = try queue.read { db -> ([Row], [Row], [Row], [Row], [String]) in
            let bag = try Row.fetchAll(
                db, sql: "SELECT user_id, item_id, quantity FROM bag_item ORDER BY user_id, item_id"
            )
            let pile = try Row.fetchAll(
                db, sql: """
                    SELECT user_id, item_id, quantity, (recovered_at IS NOT NULL) AS recovered
                    FROM pile_item ORDER BY user_id, item_id, recovered
                    """
            )
            let drops = try Row.fetchAll(
                db, sql: "SELECT item_id, quantity FROM fight_drop ORDER BY item_id"
            )
            let shop = try Row.fetchAll(
                db, sql: "SELECT item_id, coins FROM shop_transaction ORDER BY item_id"
            )
            let migrations = try String.fetchAll(db, sql: "SELECT identifier FROM grdb_migrations")
            return (bag, pile, drops, shop, migrations)
        }
        #expect(migrations.contains("v54-coins-retired"))

        // The coin balance is gone from bag_item and from every open
        // (unrecovered) pile ...
        #expect(!bag.contains { ($0["item_id"] as String) == "coins" })
        #expect(!pile.contains { ($0["item_id"] as String) == "coins" && !($0["recovered"] as Bool) })
        // ... but every other row survives unchanged, exactly as it was,
        // including a recovered pile's own coin history.
        #expect(bag.map { "\($0["user_id"] as String):\($0["item_id"] as String):\($0["quantity"] as Int)" }
            == ["alice:bread:3", "bob:stew:1"])
        #expect(pile.map {
            "\($0["user_id"] as String):\($0["item_id"] as String):\($0["quantity"] as Int):"
                + ($0["recovered"] as Bool ? "recovered" : "open")
        } == ["alice:bread:1:open", "alice:coins:5:recovered"])
        // History is untouched: neither `fight_drop` nor `shop_transaction`
        // loses or changes a row, coins included — only the live, spendable
        // balance (and an open pile's coins) goes.
        #expect(drops.map { "\($0["item_id"] as String):\($0["quantity"] as Int)" }
            == ["bread:2", "coins:6"])
        #expect(shop.map { "\($0["item_id"] as String):\($0["coins"] as Int)" } == ["bread:5"])
    }
}

private func snapshotV8WorkoutState(
    _ db: Database
) throws -> [String: [[DatabaseValue]]] {
    let queries: [String: String] = [
        "xp_award": """
            SELECT workout_id, kind, occurred_at
            FROM xp_award ORDER BY workout_id, kind
            """,
        "xp_event": """
            SELECT id, workout_id, skill, xp, kind, occurred_at
            FROM xp_event ORDER BY id
            """,
        "workout_log": """
            SELECT workout_id, kind, title, started_at, ended_at
            FROM workout_log ORDER BY workout_id
            """,
        "workout_exercise": """
            SELECT workout_id, exercise_index, title, template_id
            FROM workout_exercise ORDER BY workout_id, exercise_index
            """,
        "workout_set": """
            SELECT workout_id, exercise_index, set_index, set_type,
                   weight_kg, repetitions, distance_metres, duration_seconds,
                   rpe, is_scored, message
            FROM workout_set
            ORDER BY workout_id, exercise_index, set_index
            """,
        "workout_set_xp": """
            SELECT workout_id, exercise_index, set_index, skill, xp
            FROM workout_set_xp
            ORDER BY workout_id, exercise_index, set_index, skill
            """,
        "recovery_energy_workout_debit": """
            SELECT sequence, workout_id, occurred_at, title, cost,
                   formula_version, started_at
            FROM recovery_energy_workout_debit ORDER BY sequence
            """,
        "recovery_energy_xp_outcome": """
            SELECT workout_id, challenge, status, deadline_at,
                   pre_workout_balance, tier, multiplier_numerator,
                   multiplier_denominator, formula_version,
                   energy_rules_version, store_instance_id, ledger_revision,
                   workout_cursor, computed_at, evidence_status, finalized_at,
                   evidence_version, issued_energy_rules_version
            FROM recovery_energy_xp_outcome ORDER BY workout_id
            """,
        "equipment_drop": """
            SELECT item_id, slot, source_workout_id, base_workout_xp, roll,
                   chance, acquired_at, equipped_at
            FROM equipment_drop ORDER BY item_id
            """
    ]
    var snapshot: [String: [[DatabaseValue]]] = [:]
    for (table, sql) in queries {
        snapshot[table] = try Row.fetchAll(db, sql: sql).map {
            Array($0.databaseValues)
        }
    }
    return snapshot
}

private func foreignKeyShape(
    table: String,
    in db: Database
) throws -> Set<String> {
    try Set(Row.fetchAll(
        db,
        sql: "SELECT * FROM pragma_foreign_key_list('\(table)')"
    ).map { row in
        let from: String = row["from"]
        let parent: String = row["table"]
        let to: String = row["to"]
        let onUpdate: String = row["on_update"]
        let onDelete: String = row["on_delete"]
        return "\(from)->\(parent).\(to)|\(onUpdate)|\(onDelete)"
    })
}

private func normalisedSchemaSQL(_ sql: String) -> String {
    sql.split(whereSeparator: { $0.isWhitespace })
        .joined(separator: " ")
        .lowercased()
}

private func queryPlan(_ query: String, in db: Database) throws -> String {
    try Row.fetchAll(db, sql: "EXPLAIN QUERY PLAN \(query)")
        .map { $0["detail"] as String }
        .joined(separator: " ")
}

/// The schema, and every row of every table.
private func contents(of database: IronroadDatabase) throws -> [String: [Row]] {
    try database.writer.write { db in
        // The one value a migration takes from the clock.
        try db.execute(sql: "UPDATE kinetics_policy SET enabled_at = 0")

        var contents = [
            "sqlite_master": try Row.fetchAll(
                db,
                sql: "SELECT type, name, tbl_name, sql FROM sqlite_master ORDER BY type, name"
            )
        ]
        let tables = try String.fetchAll(
            db, sql: "SELECT name FROM sqlite_master WHERE type = 'table'"
        )
        for table in tables {
            contents[table] = try Row.fetchAll(db, sql: "SELECT * FROM \"\(table)\"")
        }
        return contents
    }
}

private func removeDatabaseFiles(at path: String) {
    let fileManager = FileManager.default
    for suffix in ["", "-shm", "-wal"] {
        try? fileManager.removeItem(atPath: path + suffix)
    }
}
