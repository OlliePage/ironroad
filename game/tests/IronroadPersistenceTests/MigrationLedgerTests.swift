import Foundation
import GRDB
import Testing

@testable import IronroadPersistence

/// Pins the migration ledger the deploy gates read.
///
/// `tools/scripts/rehearse-sqlite-migrations.sh` and
/// `docs/operations/production-runbook.md` both name the migration ledger.
/// Both drifted: the script's hard-coded expectation stopped at
/// `v8-equipment-drops` while the database went on to register eleven
/// migrations, so every rehearsal failed and the runbook sent an operator to
/// a migration name (`v9-workout-outcomes-and-push`) that no longer existed.
///
/// This is the one test that pins the ledger's exact identifiers and order
/// against `IronroadDatabase.registeredMigrationIdentifiers` — the single
/// place both the script and this test now read from — so the next migration
/// that is added but not accounted for fails here first, in a few seconds,
/// rather than as a failing rehearsal or a stale runbook nobody notices.
@Suite("Migration ledger")
struct MigrationLedgerTests {

    /// The exact, ordered ledger this branch expects. Deliberately literal
    /// here — pinning the list is the whole point of this test — but nowhere
    /// else: the script and the runbook both read
    /// `IronroadDatabase.registeredMigrationIdentifiers` instead of repeating
    /// this list.
    static let expectedIdentifiers = [
        "v1",
        "v2-workout-history",
        "v3-skill-ledger-index",
        "v4-recovery-energy-workout-debits",
        "v5-recovery-energy-xp",
        "v6-recovery-energy-xp-deadline",
        "v7-recovery-energy-xp-evidence-version",
        "v8-equipment-drops",
        "v9-user-scoping",
        "v10-workout-outcomes-and-push",
        "v11-fights",
        "v12-skill-decay",
        "v13-journey-spend-log",
        "v14-muscle-memory",
        "v15-derived-awards",
        "v16-skill-pets",
        "v17-session-drop",
        "v18-shop-transaction",
        "v19-workout-reconciliation",
        "v20-journey-node-event",
        "v21-clue-scroll",
        "v22-journey-gather",
        "v23-scoring-version",
        "v33-workout-xp-policy",
        "v29-scroll-rules",
        "v34-scoring-replay-inputs",
        "v24-correction-event",
        "v25-body-mass",
        "v35-workout-import-recovery",
        "v36-per-skill-level-up-notifications",
        "v37-kinetics-forge",
        "v38-fitness-level-notices",
        "v39-random-events",
        "v40-decay-pause",
        "v41-decay-digest",
        "v42-health-outcome-source",
        "v43-repeat-equipment-drops",
        "v45-open-encounters",
        "v48-lamp-spend",
        "v49-visitor-arrival-push",
        "v50-equipment-pilot-discovery",
        "v51-device-time-zone",
        "v52-muscle-memory-bonus-award",
        "v54-coins-retired",
        "v55-outcome-sealed-reward",
        "v56-quiet-hours-silent-push",
        "v57-lift-history",
        "v58-lift-history-rescan",
        "v59-activity-awards",
        "v60-activity-revision-and-settlement",
        "v61-activity-energy",
        "v62-diaries",
        "v63-diary-tier-push",
        "v64-activity-revision-related-id",
        "v65-activity-correction-operation",
        "v66-xp-forecast",
        "v67-xp-forecast-nudges",
        "v68-operator-item-grant",
        "v69-energy-snapshots",
        "v70-energy-cached-scoring",
        "v71-energy-checks",
        "v72-workout-calculation-receipts",
        "v73-energy-rules-v2",
        "v74-lifting-reattribution",
        "v75-gear-drop-roll",
        "v76-energy-rules-v3",
        "v77-item-mixing",
        "v78-bonus-weekends",
        "v79-random-event-progress",
        "v80-push-disabled-reason",
        "v81-fight-submission-result",
        "v82-comeback-source",
        "v83-worn-gear-record",
        "v84-drop-table-version-and-drinking",
        "v86-accounts",
        "v87-activity-chests",
        "v88-activity-graded-levels",
        "v90-sign-in-keys",
        "v91-account-usage",
        "v92-watch-key",
        "v93-mindful-sitting",
        "v94-random-event-seen",
        "v95-logged-workout",
        "v96-decay-speed",
        "v97-activity-track",
        "v98-workout-sources",
        "v99-train-routine",
        "v100-own-exercise",
        "v101-routine-library",
        "v102-sign-in-devices",
        "v103-player-name",
        "v104-data-left-out",
        "v106-hevy-per-player",
        "v107-kinetics-ledger",
        "v108-journey-region",
        "v109-fight-leg",
        "v110-whetstone",
        "v111-health-visitors",
        "v112-planned-outing",
        "v113-achievement-rank",
        "v115-journey-shortcut",
        "v116-gear-wear",
        "v117-outing-target",
        "v118-open-fight-plays",
        "v119-race-winner",
        "v120-journey-fork",
        "v121-xp-history",
        "v122-paid-target",
        "v123-smith-wager",
        "v125-rival-profile",
        "v126-row-rival-outcome",
        "v127-row-rival-return",
        "v124-rook-wagers",
        "v128-rook-positive-ev",
        "v129-rook-keepsakes",
        "v130-logged-workout-retry",
        "v131-rook-larger-stakes"
    ]

    @Test("Retry index upgrades a populated workout store without changing its records")
    func retryIndexUpgrade() throws {
        let queue = try DatabaseQueue()
        let migrations = IronroadDatabase.migrator
        try migrations.migrate(queue, upTo: "v129-rook-keepsakes")
        try queue.write { db in
            try db.execute(sql: "INSERT INTO account (user_id, local_tag, joined_at) VALUES ('owner', ?, 0)",
                           arguments: [String(repeating: "a", count: 64)])
            try db.execute(sql: """
                INSERT INTO logged_workout (workout_id, user_id, body, started_at, ended_at, received_at)
                VALUES ('lift', 'owner', X'7B7D', 1, 2, 3)
                """)
        }
        try migrations.migrate(queue)
        try queue.read { db in
            let body = try Data.fetchOne(db, sql: "SELECT body FROM logged_workout WHERE user_id = 'owner' AND workout_id = 'lift'")
            #expect(body == Data("{}".utf8))
            #expect(try db.indexes(on: "logged_workout").contains {
                $0.columns == ["user_id", "ended_at", "workout_id"]
            })
            #expect(try Row.fetchAll(db, sql: "PRAGMA foreign_key_check").isEmpty)
            #expect(try String.fetchOne(db, sql: "PRAGMA integrity_check") == "ok")
        }
    }

    @Test("The combined store upgrades the profile release and the isolated workout-wager schema without replacing either ledger",
          arguments: [true, false])
    func upgradeRivalStores(profileFirst: Bool) throws {
        let queue = try DatabaseQueue()
        let migrations = IronroadDatabase.migrator
        if profileFirst {
            try migrations.migrate(queue, upTo: "v127-row-rival-return")
            try queue.write { db in
                try db.execute(sql: """
                    INSERT INTO row_rival_outcome (user_id,run_id,ghost_id,ghost_run_id,line,factor,met_at,meeting_id)
                    VALUES ('owner','row','prior','ghost',5000,1.03,1,'visit')
                    """)
            }
        } else {
            try migrations.migrate(queue, upTo: "v123-smith-wager")
            var isolated = DatabaseMigrator()
            isolated.registerMigration("v124-rook-wagers") { db in try migrateRookWagers(in: db) }
            try isolated.migrate(queue)
            try queue.write { db in
                try db.execute(sql: "INSERT INTO rook_training (user_id,event_id,units) VALUES ('owner','trained',500)")
                try db.execute(sql: """
                    INSERT INTO rook_wager (user_id,id,workout_id,state,expires_at,stake,transfer)
                    VALUES ('owner','paid','done','won',123,4,6), ('owner','open','pending','accepted',124,5,0)
                    """)
            }
        }
        try migrations.migrate(queue)
        try queue.read { db in
            let identifiers = try migrations.appliedIdentifiers(db)
            #expect(identifiers == Set(Self.expectedIdentifiers))
            let problems = try AccountTableManifest.problems(in: db)
            #expect(problems.isEmpty)
            if profileFirst {
                let meeting = try String.fetchOne(db, sql: "SELECT meeting_id FROM row_rival_outcome")
                #expect(meeting == "visit")
            } else {
                let units = try Int.fetchOne(db, sql: "SELECT units FROM rook_training")
                #expect(units == 500)
                #expect(try Int.fetchOne(db, sql: "SELECT transfer FROM rook_wager WHERE id = 'paid'") == 6)
                #expect(try Int.fetchOne(db, sql: "SELECT stake FROM rook_wager WHERE state = 'accepted'") == 5)
            }
        }
    }

    @Test("Larger stakes keep every wager so far, and one open at a time")
    func largerStakesUpgrade() throws {
        let queue = try DatabaseQueue()
        let migrations = IronroadDatabase.migrator
        try migrations.migrate(queue, upTo: "v130-logged-workout-retry")
        try queue.write { db in
            try db.execute(sql: """
                INSERT INTO rook_wager (user_id,id,workout_id,state,expires_at,stake,base_win,transfer,submitted,detail)
                VALUES ('owner','first','a','won',1,4,NULL,6,1,X'01'), ('owner','won','b','won',2,4,7,9,1,X'02'),
                       ('owner','lost','c','lost',3,3,8,-3,1,NULL), ('owner','open','d','accepted',4,2,9,0,0,X'04')
                """)
        }
        let before = try queue.read { try Row.fetchAll($0, sql: "SELECT id,state,stake,base_win,transfer,submitted,detail FROM rook_wager ORDER BY id") }
        try migrations.migrate(queue)
        try queue.write { db in
            #expect(try Row.fetchAll(db, sql: "SELECT id,state,stake,base_win,transfer,submitted,detail FROM rook_wager ORDER BY id") == before)
            #expect(try Int.fetchAll(db, sql: "SELECT DISTINCT size FROM rook_wager") == [1])
            func add(_ id: String, _ rest: String) throws {
                try db.execute(sql: "INSERT INTO rook_wager (user_id,id,workout_id,state,expires_at,stake,base_win,size,transfer) VALUES ('owner','\(id)','\(id)',\(rest))")
            }
            #expect(throws: DatabaseError.self) { try add("second", "'offered',5,4,7,1,0") }
            #expect(throws: DatabaseError.self) { try add("small", "'won',5,8,14,1,14") }
            #expect(throws: DatabaseError.self) { try add("over", "'won',5,40,70,10,91") }
            try add("large", "'won',5,40,70,10,90")
        }
    }

    @Test func energyChecksMigrationPreservesPopulatedV70() throws {
        let queue = try DatabaseQueue()
        try IronroadDatabase.migrator.migrate(queue, upTo: "v70-energy-cached-scoring")
        try queue.write { db in
            for (id, status, policy, cached) in [("pending", "pending", "energyEvidence", false),
                ("neutral", "neutralUnavailable", "immediateNeutral", false),
                ("provisional", "neutralUnavailable", "energyEvidence", true)] {
                try db.execute(sql: "INSERT INTO xp_award(user_id,workout_id,kind,occurred_at) VALUES ('owner',?,'earned',100)", arguments: [id])
                try db.execute(sql: "INSERT INTO workout_log(user_id,workout_id,title,ended_at) VALUES ('owner',?,'Migration',100)", arguments: [id])
                try db.execute(sql: "INSERT INTO recovery_energy_workout_debit(user_id,workout_id,occurred_at,title,cost,formula_version) VALUES ('owner',?,100,'Migration',10,1)", arguments: [id])
                try db.execute(sql: """
                    INSERT INTO recovery_energy_xp_outcome(user_id,workout_id,challenge,status,deadline_at,multiplier_numerator,multiplier_denominator,
                        formula_version,evidence_version,issued_energy_rules_version,finalization_policy,evidence_status,finalized_at,evidence_source,
                        scored_status,scored_multiplier_numerator,scored_multiplier_denominator,check_closes_at)
                    VALUES ('owner',?,?,?,1000,1,1,1,1,1,?,?,?,?,?,?,?,?)
                    """, arguments: [id,id,status,policy,status == "pending" ? nil : "recoveryUnavailable",status == "pending" ? nil : 100,
                        cached ? "none" : nil,cached ? "neutralUnavailable" : nil,cached ? 1 : nil,cached ? 1 : nil,cached ? 604900 : nil])
            }
        }
        let before = try queue.read { try SQLiteTestRowSnapshot.fetchAll($0, sql: "SELECT * FROM recovery_energy_xp_outcome ORDER BY workout_id") }
        try IronroadDatabase.migrator.migrate(queue)
        try queue.read { db throws -> Void in
            #expect(try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT * FROM recovery_energy_xp_outcome ORDER BY workout_id") == before)
            #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM recovery_energy_check") == 0)
            #expect(try Row.fetchAll(db, sql: "PRAGMA foreign_key_check").isEmpty)
        }
    }

    @Test("v70 adds nullable original evidence and empty immutable accounting without legacy backfill")
    func cachedEnergyMigrationIsAdditive() throws {
        let queue = try DatabaseQueue()
        try IronroadDatabase.migrator.migrate(queue, upTo: "v69-energy-snapshots")
        try queue.write { db in
            try db.execute(sql: "INSERT INTO xp_award (user_id, workout_id, kind, occurred_at) VALUES ('owner', 'legacy', 'earned', 100)")
            try db.execute(sql: "INSERT INTO workout_log (user_id, workout_id, title, ended_at) VALUES ('owner', 'legacy', 'Legacy', 100)")
            try db.execute(sql: "INSERT INTO recovery_energy_workout_debit (user_id, workout_id, occurred_at, title, cost, formula_version) VALUES ('owner', 'legacy', 100, 'Legacy', 10, 1)")
            try db.execute(sql: "INSERT INTO recovery_energy_xp_outcome (user_id, workout_id, challenge, status, deadline_at, multiplier_numerator, multiplier_denominator, formula_version, evidence_version, issued_energy_rules_version, finalization_policy) VALUES ('owner', 'legacy', 'challenge', 'pending', 86500, 1, 1, 1, 1, 1, 'energyEvidence')")
        }
        let before = try queue.read { try Row.fetchOne($0, sql: "SELECT * FROM recovery_energy_xp_outcome")! }
        try IronroadDatabase.migrator.migrate(queue)
        try queue.write { db in
            let after = try #require(try Row.fetchOne(db, sql: "SELECT * FROM recovery_energy_xp_outcome"))
            for column in before.columnNames { #expect(after[column] as DatabaseValue == before[column] as DatabaseValue) }
            for column in ["evidence_source", "energy_snapshot_row", "estimate_debit_high_water", "check_closes_at", "check_confirmed_at", "scored_status", "scored_tier", "scored_balance", "scored_multiplier_numerator", "scored_multiplier_denominator"] {
                #expect(after[column] as DatabaseValue == .null)
            }
            for table in ["energy_history_source", "energy_history_origin_amount", "energy_history_adjustment"] {
                #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM \(table)") == 0)
            }
            try db.execute(sql: "INSERT INTO energy_history_source (user_id, source_kind, source_id, schema_version, captured_at, occurred_at, capture_reason, display_json) VALUES ('owner', 'balanceClamp', 'chest', 1, 100, 100, 'beforeEnergyCheck', '{}')")
            for (index, kind) in ["award", "decay"].enumerated() {
                try db.execute(sql: "INSERT INTO energy_history_adjustment (user_id, operation_key, operation_kind, occurred_at, source_kind, source_id, skill, component, amount, after_amount, revision) VALUES ('owner', ?, ?, 100, 'balanceClamp', 'chest', 'chest', 'clamp', -10, 0, ?)", arguments: [kind + ":fixture", kind, index + 1])
            }
            #expect(try Row.fetchAll(db, sql: "PRAGMA foreign_key_check").isEmpty)
        }
    }

    @Test("v69 preserves every populated v68 table and schema")
    func energySnapshotsAreAdditive() throws {
        let queue = try DatabaseQueue()
        try IronroadDatabase.migrator.migrate(queue, upTo: "v68-operator-item-grant")
        try queue.write { db in
            try db.execute(sql: "INSERT INTO xp_award (user_id, workout_id, kind, occurred_at) VALUES ('owner', 'fixture', 'earned', 100)")
            try db.execute(sql: "INSERT INTO workout_log (user_id, workout_id, title, started_at, ended_at) VALUES ('owner', 'fixture', 'Fixture', 90, 100)")
            try db.execute(sql: "INSERT INTO recovery_energy_workout_debit (user_id, workout_id, occurred_at, title, cost, formula_version) VALUES ('owner', 'fixture', 100, 'Fixture', 10, 1)")
            try db.execute(sql: "INSERT INTO operator_item_grant (user_id, item_id, quantity, operation_id, granted_at) VALUES ('owner', 'fixture', 2, 'test', 100)")
        }
        let before = try queue.read { db -> [(String, [Row])] in
            try Row.fetchAll(db, sql: "SELECT name, sql, type FROM sqlite_schema WHERE type IN ('table', 'index', 'trigger') AND (name NOT LIKE 'sqlite_%' OR name = 'sqlite_sequence') AND name <> 'grdb_migrations' ORDER BY name").map { row in
                let name: String = row["name"], sql: String? = row["sql"], type: String = row["type"]
                return (name + ":" + (sql ?? ""), type == "table" ? try Row.fetchAll(db, sql: "SELECT * FROM \(name) ORDER BY rowid") : [])
            }
        }
        try IronroadDatabase.migrator.migrate(queue, upTo: "v69-energy-snapshots")
        try queue.read { db throws -> Void in
            for (schema, rows) in before {
                let name = String(schema.prefix { $0 != ":" })
                let sql: String? = try String.fetchOne(db, sql: "SELECT sql FROM sqlite_schema WHERE name = ?", arguments: [name])
                #expect(schema == name + ":" + (sql ?? ""))
                if try String.fetchOne(db, sql: "SELECT type FROM sqlite_schema WHERE name = ?", arguments: [name]) == "table" {
                    #expect(try Row.fetchAll(db, sql: "SELECT * FROM \(name) ORDER BY rowid") == rows)
                }
            }
            #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM sqlite_schema WHERE name IN ('recovery_energy_snapshot', 'idx_recovery_energy_snapshot_user_as_of')") == 2)
            #expect(try String.fetchOne(db, sql: "SELECT identifier FROM grdb_migrations ORDER BY rowid DESC LIMIT 1") == "v69-energy-snapshots")
        }
    }

    @Test("The registered ledger is exactly the expected identifiers, in order")
    func registeredLedgerMatchesExpected() throws {
        #expect(
            IronroadDatabase.registeredMigrationIdentifiers == Self.expectedIdentifiers
        )
    }

    @Test("A database migrated to head reports the same ledger from grdb_migrations")
    func appliedLedgerMatchesExpected() throws {
        let database = try IronroadDatabase.inMemory()
        let applied = try database.writer.read { db in
            try String.fetchAll(
                db,
                sql: "SELECT identifier FROM grdb_migrations ORDER BY rowid"
            )
        }
        #expect(applied == Self.expectedIdentifiers)
    }

    @Test("A deployed v33 schema upgrades through the previously reserved S1 migrations")
    func deployedPolicySchemaUpgradesThroughReservedVersions() throws {
        let queue = try DatabaseQueue()
        try IronroadDatabase.migrator.migrate(queue, upTo: "v22-journey-gather")
        // This is the actual W1 schema change, applied before v23 existed in
        // the deployed binary. Its migration record follows real DDL.
        var deployed = DatabaseMigrator()
        deployed.registerMigration("v33-workout-xp-policy") { db in
            try db.execute(sql: "ALTER TABLE recovery_energy_xp_outcome ADD COLUMN finalization_policy TEXT NOT NULL DEFAULT 'energyEvidence'")
        }
        try deployed.migrate(queue)
        let before = try queue.read { db in try db.columns(in: "workout_log").map(\.name) }
        #expect(!before.contains("scoring_version"))
        try IronroadDatabase.migrator.migrate(queue)
        try queue.read { db in
            let applied = try String.fetchAll(db, sql: "SELECT identifier FROM grdb_migrations ORDER BY rowid")
            #expect(Set(applied) == Set(Self.expectedIdentifiers))
            #expect(try db.columns(in: "workout_log").contains { $0.name == "scoring_version" })
            #expect(try db.columns(in: "recovery_energy_xp_outcome").filter { $0.name == "finalization_policy" }.count == 1)
            #expect(try db.tableExists("workout_scoring_input"))
            #expect(try db.tableExists("body_mass_reading"))
            #expect(try String.fetchAll(db, sql: "PRAGMA foreign_key_check").isEmpty)
        }
    }

    /// Review finding 1/7 (PR #187, 28 Sep 2026): v60 used to rename the
    /// *live* `projection_run` table first, then create the new one, copy,
    /// and drop the renamed original. On SQLite 3.26+ with
    /// `legacy_alter_table=0` — production's Linux libsqlite3, not Apple's
    /// system SQLite, which is why the macOS suite never caught it — a
    /// rename while `PRAGMA foreign_keys = OFF` (this migration's own
    /// `.deferred`) rewrites every child table's `REFERENCES projection_run`
    /// clause to the renamed name, and the subsequent `DROP TABLE` leaves
    /// `body_mass_reading` and `correction_event` referencing a table that no
    /// longer exists. v60 now creates the new table under its own name,
    /// copies, drops the *old* table, then renames the new one into place —
    /// v34's own order for the same rebuild. This seeds real rows in every
    /// table the review named, migrates through v59–v61, and asserts row ids
    /// survive, no foreign key is left dangling, and no table's schema text
    /// still names a temporary or renamed table.
    @Test("v59-v61 preserve projection_run's foreign keys and row ids across a real upgrade")
    func v60RebuildsProjectionRunWithoutBreakingForeignKeys() throws {
        // Re-review finding 7 (PR #187, 28 Sep 2026): a plain `DatabaseQueue`
        // uses Apple's system SQLite, whose `legacy_alter_table` defaults to
        // on, so a rename never rewrites a child table's foreign key and this
        // test could not fail for the bug it names on a Mac. Forcing
        // `legacy_alter_table = OFF` reproduces production's Linux libsqlite3
        // behaviour (the same PRAGMA the reviewer's own GRDB probe used), so
        // this is the only thing that actually exercises the rename hazard
        // the old v60 order had.
        var configuration = Configuration()
        configuration.prepareDatabase { db in try db.execute(sql: "PRAGMA legacy_alter_table = OFF") }
        let queue = try DatabaseQueue(configuration: configuration)
        try IronroadDatabase.migrator.migrate(queue, upTo: "v58-lift-history-rescan")
        try queue.write { db in
            try db.execute(sql: """
                INSERT INTO projection_run
                    (id, user_id, reason, from_workout_id, started_at, finished_at, workouts_replayed, levels_changed_json)
                VALUES
                    (1, 'owner', 'weigh_in', NULL, 100.0, 101.0, 0, '{}'),
                    (2, 'owner', 'rescore', NULL, 200.0, 201.0, 1, '{}')
                """)
            try db.execute(sql: """
                INSERT INTO body_mass_reading
                    (id, user_id, reading_id, kilograms, measured_at, source, received_at, projection_run_id)
                VALUES
                    (1, 'owner', 'reading-1', 80.0, 150.0, 'manual', 150.0, 1)
                """)
            try db.execute(sql: """
                INSERT INTO correction_event
                    (user_id, event_id, schema_version, cause, cause_key, projection_run_id, source_workout_id,
                     occurred_at, finalized_at, skills_json, presentation_json)
                VALUES
                    ('owner', 'evt_00000000000000000000000000000001', 1, 'weigh_in', 'weigh-in:1', 1, NULL,
                     100.0, 105.0, '{}', '{}')
                """)
            try db.execute(sql: """
                INSERT INTO scoring_rescore_operation (user_id, operation_id, target_scoring_version, projection_run_id)
                VALUES ('owner', 'op-1', 5, 2)
                """)
        }

        try IronroadDatabase.migrator.migrate(queue)

        try queue.read { db in
            #expect(try String.fetchAll(db, sql: "PRAGMA foreign_key_check").isEmpty)

            let runIDs = try Int64.fetchAll(db, sql: "SELECT id FROM projection_run ORDER BY id")
            #expect(runIDs == [1, 2])
            #expect(try Int64.fetchOne(db, sql: "SELECT projection_run_id FROM body_mass_reading WHERE id = 1") == 1)
            #expect(try Int64.fetchOne(db, sql: """
                SELECT projection_run_id FROM correction_event WHERE event_id = 'evt_00000000000000000000000000000001'
                """) == 1)
            #expect(try Int64.fetchOne(db, sql: "SELECT projection_run_id FROM scoring_rescore_operation WHERE operation_id = 'op-1'") == 2)

            let schemas = try String.fetchAll(db, sql: """
                SELECT sql FROM sqlite_master WHERE sql IS NOT NULL AND type = 'table'
                """)
            for schema in schemas {
                #expect(!schema.contains("projection_run_v34"), "a table still names the old renamed table: \(schema)")
                #expect(!schema.contains("projection_run_rebuilt"), "a table still names the rebuild's temporary table: \(schema)")
            }
        }

        // A post-migration weigh-in insert (the shape a real weigh-in write
        // uses) must still succeed against the rebuilt table.
        try queue.write { db in
            try db.execute(sql: """
                INSERT INTO projection_run
                    (id, user_id, reason, from_workout_id, started_at, finished_at, workouts_replayed, levels_changed_json)
                VALUES (3, 'owner', 'weigh_in', NULL, 300.0, 301.0, 0, '{}')
                """)
            try db.execute(sql: """
                INSERT INTO body_mass_reading
                    (id, user_id, reading_id, kilograms, measured_at, source, received_at, projection_run_id)
                VALUES (2, 'owner', 'reading-2', 81.0, 300.0, 'manual', 300.0, 3)
                """)
        }
    }

    /// Minor fix 10 (PR #228 review, 28 Sep 2026): v64 (a plain, nullable
    /// `ADD COLUMN`) and v65 (a plain `CREATE TABLE`) had no upgrade test —
    /// neither renames a table or touches a foreign key, so both are
    /// portable in principle, but nothing proved it. `legacy_alter_table =
    /// OFF` reproduces production's Linux libsqlite3, the same pragma
    /// `v60RebuildsProjectionRunWithoutBreakingForeignKeys` above forces for
    /// the same reason. Renumbered from v63/v64 to v64/v65 (28 Sep 2026):
    /// PR #240 landed `v63-diary-tier-push` on master first, so this
    /// migrates through it too, on the way to v65 — no rehearsal had applied
    /// the old names, so the rename is safe.
    @Test("v64 and v65 upgrade a real v62 schema under production's stricter ALTER TABLE pragma")
    func v64AndV65UpgradeUnderLegacyAlterTableOff() throws {
        var configuration = Configuration()
        configuration.prepareDatabase { db in try db.execute(sql: "PRAGMA legacy_alter_table = OFF") }
        let queue = try DatabaseQueue(configuration: configuration)
        try IronroadDatabase.migrator.migrate(queue, upTo: "v62-diaries")
        try queue.write { db in
            try db.execute(sql: """
                INSERT INTO activity (
                    user_id, activity_id, activity_type, occurred_at, scoring_version, rules_version,
                    revision, scored_record_id, method, explanation, speed_factor, founding_base_xp,
                    settle_after, energy_workout_id
                ) VALUES (
                    'owner', 'activity-hevy-w-4', 'rowing', 100.0, 6, 6,
                    1, 'hevy-w-4', 'performanceDistance', 'scoredFromDistance', 1.0, 700.0,
                    200.0, NULL
                )
                """)
            try db.execute(sql: """
                INSERT INTO activity_revision (
                    user_id, activity_id, revision, cause, cause_key, scored_record_id, method,
                    base_xp_json, recorded_at
                ) VALUES ('owner', 'activity-hevy-w-4', 1, 'initial', 'test:1', 'hevy-w-4', 'performanceDistance', '{}', 100.0)
                """)
        }
        try IronroadDatabase.migrator.migrate(queue)
        try queue.read { db in
            let foreignKeyViolations = try String.fetchAll(db, sql: "PRAGMA foreign_key_check")
            #expect(foreignKeyViolations.isEmpty)
            let revisionColumns = try db.columns(in: "activity_revision").map(\.name)
            #expect(revisionColumns.contains("related_activity_id"))
            #expect(try db.tableExists("activity_correction_operation"))
            let operationColumns = try db.columns(in: "activity_correction_operation").map(\.name).sorted()
            #expect(operationColumns == [
                "activity_id", "applied_at", "credited_xp_json", "digest", "exercise_index",
                "knock_on_xp_json", "operation_id", "user_id", "workout_id"
            ])
            // The existing row survives the ADD COLUMN with the new column
            // reading nil, exactly the v61 pattern (`MigrationPortabilityTests`).
            let survivingRevisionCount = try Int64.fetchOne(db, sql: """
                SELECT COUNT(*) FROM activity_revision WHERE user_id = 'owner' AND activity_id = 'activity-hevy-w-4'
                """)
            #expect(survivingRevisionCount == 1)
        }
        // A post-migration insert into the new table (the shape apply's own
        // write uses) must succeed.
        try queue.write { db in
            try db.execute(sql: """
                INSERT INTO activity_correction_operation (
                    user_id, operation_id, workout_id, exercise_index, digest, activity_id,
                    credited_xp_json, knock_on_xp_json, applied_at
                ) VALUES ('owner', 'op-1', 'incident', 4, 'digest', 'activity-hevy-incident-4', '{}', '{}', 300.0)
                """)
        }
    }

    /// Requested for the master merge (28 Sep 2026): a deploy that has
    /// already taken PR #240's `v63-diary-tier-push` — the state every real
    /// database will actually be in by the time this branch ships — must
    /// still reach v65 cleanly. `v64AndV65UpgradeUnderLegacyAlterTableOff`
    /// above proves the upgrade from v62; this proves it from v63, so the
    /// diary tier/whole-diary push tables that migration adds are also
    /// present and untouched by this branch's two migrations landing after
    /// them.
    @Test("A database already at v63-diary-tier-push upgrades through to v65")
    func v63UpgradesThroughToV65() throws {
        var configuration = Configuration()
        configuration.prepareDatabase { db in try db.execute(sql: "PRAGMA legacy_alter_table = OFF") }
        let queue = try DatabaseQueue(configuration: configuration)
        try IronroadDatabase.migrator.migrate(queue, upTo: "v63-diary-tier-push")
        try queue.write { db in
            try db.execute(sql: """
                INSERT INTO activity (
                    user_id, activity_id, activity_type, occurred_at, scoring_version, rules_version,
                    revision, scored_record_id, method, explanation, speed_factor, founding_base_xp,
                    settle_after, energy_workout_id
                ) VALUES (
                    'owner', 'activity-hevy-w-4', 'rowing', 100.0, 6, 6,
                    1, 'hevy-w-4', 'performanceDistance', 'scoredFromDistance', 1.0, 700.0,
                    200.0, NULL
                )
                """)
            try db.execute(sql: """
                INSERT INTO activity_revision (
                    user_id, activity_id, revision, cause, cause_key, scored_record_id, method,
                    base_xp_json, recorded_at
                ) VALUES ('owner', 'activity-hevy-w-4', 1, 'initial', 'test:1', 'hevy-w-4', 'performanceDistance', '{}', 100.0)
                """)
        }
        try IronroadDatabase.migrator.migrate(queue)
        try queue.read { db in
            #expect(try String.fetchAll(db, sql: "PRAGMA foreign_key_check").isEmpty)
            let applied = try String.fetchAll(db, sql: "SELECT identifier FROM grdb_migrations ORDER BY rowid")
            #expect(Set(applied) == Set(Self.expectedIdentifiers))
            #expect(try db.columns(in: "activity_revision").map(\.name).contains("related_activity_id"))
            #expect(try db.tableExists("activity_correction_operation"))
            // v63's own tables survive this branch's later migrations
            // untouched — the whole point of registering after, not before.
            #expect(try db.tableExists("diary_tier_notice"))
            #expect(try db.tableExists("diary_tier_push_delivery"))
        }
    }

    /// Every push delivery table has a foreign key to the registration table,
    /// so v80 must add its column in place: the root page is the proof that
    /// the table was not rebuilt. A device switched off before v80 keeps a
    /// NULL reason, which means "not recorded".
    @Test("v80 adds the reason in place and changes no existing row, table or foreign key")
    func v80AddsDisabledReasonInPlace() throws {
        var configuration = Configuration()
        configuration.prepareDatabase { db in try db.execute(sql: "PRAGMA legacy_alter_table = OFF") }
        let queue = try DatabaseQueue(configuration: configuration)
        try IronroadDatabase.migrator.migrate(queue, upTo: "v79-random-event-progress")
        let phone = "11111111-1111-1111-1111-111111111111"
        let watch = "22222222-2222-2222-2222-222222222222"
        try queue.write { db in
            try db.execute(sql: """
                INSERT INTO device_push_registration (user_id, installation_id, platform, environment,
                    topic, token, revision, app_version, enabled, updated_at, time_zone)
                VALUES
                    ('owner', ?, 'ios', 'production', 'uk.co.ollie.ironroad', x'0102', 3, '1.0', 1, 100, 'Europe/Paris'),
                    ('second', ?, 'watchos', 'sandbox', 'uk.co.ollie.ironroad.watch', x'0304', 5, '1.0', 0, 200, 'Europe/London')
                """, arguments: [phone, watch])
            for (user, installation, platform) in [("owner", phone, "ios"), ("second", watch, "watchos")] {
                try db.execute(sql: """
                    INSERT INTO bonus_weekend_notice (user_id, starts_at, event_id, finalized_at, presentation_json)
                    VALUES (?, 1000, ?, 1000, '{}')
                    """, arguments: [user, "evt-\(user)"])
                try db.execute(sql: """
                    INSERT INTO bonus_weekend_push_delivery (user_id, delivery_id, event_id, installation_id,
                        platform, registration_revision, apns_id, collapse_id, state, created_at, due_at, expires_at)
                    VALUES (?, ?, ?, ?, ?, 3, ?, 'collapse', 'pending', 1000, 1000, 2000)
                    """, arguments: [user, "delivery-\(user)", "evt-\(user)", installation, platform, installation])
            }
        }
        func registrations() throws -> [SQLiteTestRowSnapshot] {
            try queue.read { db in
                try SQLiteTestRowSnapshot.fetchAll(db, sql: """
                    SELECT rowid, user_id, installation_id, platform, environment, topic, token, revision,
                           app_version, enabled, updated_at, time_zone
                    FROM device_push_registration ORDER BY rowid
                    """)
            }
        }
        // Every other table's rows, and every definition with its root page.
        func everythingElse() throws -> [String: [SQLiteTestRowSnapshot]] {
            try queue.read { db in
                var contents = ["sqlite_schema": try SQLiteTestRowSnapshot.fetchAll(db, sql: """
                    SELECT type, name, tbl_name, rootpage,
                           CASE WHEN name = 'device_push_registration' THEN '' ELSE sql END AS sql
                    FROM sqlite_schema ORDER BY type, name
                    """)]
                for table in try String.fetchAll(db, sql: """
                    SELECT name FROM sqlite_schema WHERE type = 'table'
                      AND name NOT IN ('device_push_registration', 'grdb_migrations')
                    """) {
                    contents[table] = try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT * FROM \(table) ORDER BY rowid")
                }
                return contents
            }
        }
        let registrationsBefore = try registrations()
        let everythingElseBefore = try everythingElse()
        #expect(registrationsBefore.count == 2)
        #expect(everythingElseBefore["bonus_weekend_push_delivery"]?.count == 2)

        try IronroadDatabase.migrator.migrate(queue, upTo: "v80-push-disabled-reason")

        #expect(try registrations() == registrationsBefore)
        #expect(try everythingElse() == everythingElseBefore)
        try queue.write { db in
            let column = try #require(try db.columns(in: "device_push_registration").last)
            #expect(column.name == "disabled_reason" && column.type == "TEXT" && !column.isNotNull)
            #expect(try Int.fetchOne(db, sql: """
                SELECT COUNT(*) FROM device_push_registration WHERE disabled_reason IS NULL
                """) == 2)
            #expect(try Row.fetchAll(db, sql: "PRAGMA foreign_key_check").isEmpty)
            #expect(try String.fetchOne(db, sql: "PRAGMA integrity_check") == "ok")
            // The deliveries still hold their registrations in place.
            #expect(throws: DatabaseError.self) {
                try db.execute(sql: "DELETE FROM device_push_registration WHERE installation_id = ?", arguments: [phone])
            }
        }
    }
}
