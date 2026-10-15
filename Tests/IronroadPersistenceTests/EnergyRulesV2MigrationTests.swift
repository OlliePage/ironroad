import Foundation
import GRDB
import Testing

@testable import IronroadPersistence

@Suite("v73 Energy rules v2 migration")
struct EnergyRulesV2MigrationTests {
    private func populatedV72() throws -> DatabaseQueue {
        var configuration = Configuration()
        // Production's Linux SQLite; a rename must not rewrite child foreign keys.
        configuration.prepareDatabase { db in try db.execute(sql: "PRAGMA legacy_alter_table = OFF") }
        let queue = try DatabaseQueue(configuration: configuration)
        try IronroadDatabase.migrator.migrate(queue, upTo: "v72-workout-calculation-receipts")
        try queue.write { db in
            for id in ["kept", "deleted"] {
                try db.execute(sql: "INSERT INTO xp_award(user_id,workout_id,kind,occurred_at) VALUES ('owner',?,'earned',100)", arguments: [id])
                try db.execute(sql: "INSERT INTO workout_log(user_id,workout_id,title,ended_at) VALUES ('owner',?,'Migration',100)", arguments: [id])
                try db.execute(sql: """
                    INSERT INTO recovery_energy_workout_debit(user_id,workout_id,started_at,occurred_at,title,cost,formula_version)
                    VALUES ('owner',?,50,100,'Migration',19,1)
                    """, arguments: [id])
            }
            // A deleted tail row leaves the AUTOINCREMENT high-water above MAX(sequence).
            try db.execute(sql: "DELETE FROM recovery_energy_workout_debit WHERE workout_id = 'deleted'")
            try db.execute(sql: """
                INSERT INTO recovery_energy_xp_outcome(user_id,workout_id,challenge,status,deadline_at,pre_workout_balance,tier,
                    multiplier_numerator,multiplier_denominator,formula_version,evidence_version,energy_rules_version,
                    issued_energy_rules_version,finalization_policy,store_instance_id,ledger_revision,workout_cursor,computed_at,
                    evidence_status,finalized_at)
                VALUES ('owner','kept','challenge','applied',1000,12,'lowEnergy',3,4,1,1,1,1,'energyEvidence','store',3,1,90,'complete',95)
                """)
            try db.execute(sql: """
                INSERT INTO recovery_energy_snapshot(user_id,snapshot_id,schema_version,store_instance_id,ledger_revision,
                    energy_rules_version,balance,as_of,workout_cursor,passive_anchor,received_at,body_sha256)
                VALUES ('owner','9e2d35e7-100a-42de-8bab-dc09e81cb705',1,'store',3,1,41,90,1,10,91,?)
                """, arguments: [String(repeating: "a", count: 64)])
            try db.execute(sql: """
                INSERT INTO recovery_energy_check(user_id,workout_id,operation_key,evidence_sha256,final_totals_json,source,changed,
                    from_status,from_tier,from_balance,from_multiplier_numerator,from_multiplier_denominator,to_tier,to_balance,
                    to_multiplier_numerator,to_multiplier_denominator,debit_high_water,challenge,store_instance_id,ledger_revision,
                    workout_cursor,computed_at,checked_at)
                VALUES ('owner','kept','op',?,'{}','phoneAttestation',0,'applied','lowEnergy',12,3,4,'lowEnergy',12,3,4,1,
                    'challenge','store',3,1,90,96)
                """, arguments: [String(repeating: "b", count: 64)])
        }
        return queue
    }

    /// The debit gains two nullable columns, so it is compared on its original ones.
    private func rowsSQL(_ table: String) -> String {
        table == "recovery_energy_workout_debit"
            ? "SELECT rowid AS row_id, sequence, workout_id, occurred_at, title, cost, formula_version, started_at, user_id FROM \(table) ORDER BY rowid"
            : "SELECT rowid AS row_id, * FROM \(table) ORDER BY rowid"
    }

    private let tables = ["recovery_energy_workout_debit", "recovery_energy_xp_outcome",
                          "recovery_energy_snapshot", "recovery_energy_check"]

    @Test func everyRowSurvivesAndForeignKeysStayIntact() throws {
        let queue = try populatedV72()
        let before = try queue.read { db in
            try tables.map { try SQLiteTestRowSnapshot.fetchAll(db, sql: rowsSQL($0)) }
        }
        let triggerBefore = try queue.read { db in
            try String.fetchOne(db, sql: "SELECT sql FROM sqlite_master WHERE name = 'energy_check_adjustment_owner'")
        }
        // Up to v73 only: v76 adds snapshot columns and is checked on its own.
        try IronroadDatabase.migrator.migrate(queue, upTo: "v73-energy-rules-v2")
        try queue.read { db in
            for (table, rows) in zip(tables, before) {
                #expect(try SQLiteTestRowSnapshot.fetchAll(db, sql: rowsSQL(table)) == rows)
            }
            #expect(try Int.fetchOne(db, sql: """
                SELECT COUNT(*) FROM recovery_energy_workout_debit
                WHERE effort_xp IS NOT NULL OR effort_reference_xp IS NOT NULL
                """) == 0)
            #expect(try Row.fetchAll(db, sql: "PRAGMA foreign_key_check").isEmpty)
            #expect(try String.fetchOne(db, sql: "SELECT sql FROM sqlite_master WHERE name = 'energy_check_adjustment_owner'")
                    == triggerBefore)
            #expect(try String.fetchAll(db, sql: "SELECT name FROM sqlite_master WHERE name LIKE '%_v73'").isEmpty)
            #expect(try db.indexes(on: "recovery_energy_xp_outcome").contains { $0.name == "idx_energy_outcome_user_workout" })
            #expect(try db.indexes(on: "recovery_energy_snapshot").contains { $0.name == "idx_recovery_energy_snapshot_user_as_of" })
            #expect(try db.indexes(on: "recovery_energy_check").contains { $0.name == "idx_recovery_energy_check_workout" })
            let debitColumns = try db.columns(in: "recovery_energy_workout_debit").map(\.name)
            #expect(debitColumns.contains("effort_xp") && debitColumns.contains("effort_reference_xp"))
            // Child foreign keys still name the parent tables, never the temporary names.
            let outcomeSQL = try String.fetchOne(db, sql: "SELECT sql FROM sqlite_master WHERE name = 'recovery_energy_xp_outcome'") ?? ""
            #expect(outcomeSQL.contains("REFERENCES recovery_energy_workout_debit"))
            #expect(!outcomeSQL.contains("_v73"))
        }
    }

    @Test func debtAndLargerCostsAreAcceptedAndTheDebitCursorNeverReusesASequence() throws {
        let queue = try populatedV72()
        try IronroadDatabase.migrator.migrate(queue)
        try queue.write { db in
            try db.execute(sql: "INSERT INTO xp_award(user_id,workout_id,kind,occurred_at) VALUES ('owner','hard','earned',200)")
            try db.execute(sql: "INSERT INTO workout_log(user_id,workout_id,title,ended_at) VALUES ('owner','hard','Hard',200)")
            try db.execute(sql: """
                INSERT INTO recovery_energy_workout_debit(user_id,workout_id,started_at,occurred_at,title,cost,formula_version,
                    effort_xp,effort_reference_xp)
                VALUES ('owner','hard',150,200,'Hard',150,2,59043,50000)
                """)
            #expect(try Int64.fetchOne(db, sql: "SELECT sequence FROM recovery_energy_workout_debit WHERE workout_id = 'hard'") == 3)
            try db.execute(sql: "UPDATE recovery_energy_snapshot SET balance = -25")
            try db.execute(sql: "UPDATE recovery_energy_xp_outcome SET pre_workout_balance = -25, tier = 'exhausted'")
            try db.execute(sql: "UPDATE recovery_energy_check SET from_balance = -25, to_balance = -25")
            #expect(throws: DatabaseError.self) { try db.execute(sql: "UPDATE recovery_energy_snapshot SET balance = -26") }
            #expect(throws: DatabaseError.self) {
                try db.execute(sql: "UPDATE recovery_energy_workout_debit SET cost = 151 WHERE workout_id = 'hard'")
            }
            try db.execute(sql: "INSERT INTO recovery_energy_rules_epoch(effective_from, schema_version, recorded_at) VALUES (300, 2, 300)")
        }
    }
}
