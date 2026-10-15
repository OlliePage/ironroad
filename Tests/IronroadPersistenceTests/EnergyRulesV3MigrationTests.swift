import Foundation
import GRDB
import Testing

@testable import IronroadPersistence

@Suite("v76 Energy rules v3 migration")
struct EnergyRulesV3MigrationTests {
    private func populatedV75() throws -> DatabaseQueue {
        var configuration = Configuration()
        // Production's Linux SQLite; a rename must not rewrite child foreign keys.
        configuration.prepareDatabase { db in try db.execute(sql: "PRAGMA legacy_alter_table = OFF") }
        let queue = try DatabaseQueue(configuration: configuration)
        try IronroadDatabase.migrator.migrate(queue, upTo: "v75-gear-drop-roll")
        try queue.write { db in
            try db.execute(sql: "INSERT INTO xp_award(user_id,workout_id,kind,occurred_at) VALUES ('owner','kept','earned',100)")
            try db.execute(sql: "INSERT INTO workout_log(user_id,workout_id,title,ended_at) VALUES ('owner','kept','Migration',100)")
            try db.execute(sql: """
                INSERT INTO recovery_energy_workout_debit(user_id,workout_id,started_at,occurred_at,title,cost,formula_version)
                VALUES ('owner','kept',50,100,'Migration',122,2)
                """)
            try db.execute(sql: """
                INSERT INTO recovery_energy_xp_outcome(user_id,workout_id,challenge,status,deadline_at,pre_workout_balance,tier,
                    multiplier_numerator,multiplier_denominator,formula_version,evidence_version,energy_rules_version,
                    issued_energy_rules_version,finalization_policy,store_instance_id,ledger_revision,workout_cursor,computed_at,
                    evidence_status,finalized_at)
                VALUES ('owner','kept','challenge','applied',1000,-23,'exhausted',1,4,1,1,2,2,'energyEvidence','store',3,1,90,'complete',95)
                """)
            try db.execute(sql: """
                INSERT INTO recovery_energy_snapshot(user_id,snapshot_id,schema_version,store_instance_id,ledger_revision,
                    energy_rules_version,balance,as_of,workout_cursor,passive_anchor,received_at,body_sha256)
                VALUES ('owner','9e2d35e7-100a-42de-8bab-dc09e81cb705',1,'store',3,2,-23,90,1,10,91,?)
                """, arguments: [String(repeating: "a", count: 64)])
            try db.execute(sql: """
                INSERT INTO recovery_energy_check(user_id,workout_id,operation_key,evidence_sha256,final_totals_json,source,changed,
                    from_status,from_tier,from_balance,from_multiplier_numerator,from_multiplier_denominator,to_tier,to_balance,
                    to_multiplier_numerator,to_multiplier_denominator,debit_high_water,challenge,store_instance_id,ledger_revision,
                    workout_cursor,computed_at,checked_at)
                VALUES ('owner','kept','op',?,'{}','phoneAttestation',0,'applied','exhausted',-23,1,4,'exhausted',-23,1,4,1,
                    'challenge','store',3,1,90,96)
                """, arguments: [String(repeating: "b", count: 64)])
            try db.execute(sql: """
                INSERT INTO workout_calculation_receipt(user_id,workout_id,receipt_schema_version,recorded_at,completeness,
                    scoring_version,source_workout_json,energy_outcome_json,energy_status,energy_multiplier_numerator,
                    energy_multiplier_denominator,energy_formula_version,intervening_debits_json)
                VALUES ('owner','kept',1,100,'sourceInputsUnavailable',1,'{}','{}','applied',1,4,1,'[]')
                """)
        }
        return queue
    }

    @Test func checksSurviveTheRebuildAndTheNewSourceNeedsItsReading() throws {
        let queue = try populatedV75()
        let (checks, trigger, receiptTriggers) = try queue.read { db in
            (try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT rowid AS row_id, * FROM recovery_energy_check ORDER BY rowid"),
             try String.fetchOne(db, sql: "SELECT sql FROM sqlite_master WHERE name = 'energy_check_adjustment_owner'"),
             try String.fetchAll(db, sql: "SELECT sql FROM sqlite_master WHERE type = 'trigger' AND sql LIKE '%workout_calculation_receipt%' ORDER BY name"))
        }
        try IronroadDatabase.migrator.migrate(queue)
        try queue.write { db in
            #expect(try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT rowid AS row_id, * FROM recovery_energy_check ORDER BY rowid") == checks)
            #expect(try String.fetchOne(db, sql: "SELECT sql FROM sqlite_master WHERE name = 'energy_check_adjustment_owner'") == trigger)
            #expect(try Row.fetchAll(db, sql: "PRAGMA foreign_key_check").isEmpty)
            #expect(try String.fetchAll(db, sql: "SELECT name FROM sqlite_master WHERE name LIKE '%_v76'").isEmpty)
            #expect(try db.indexes(on: "recovery_energy_check").contains { $0.name == "idx_recovery_energy_check_workout" })
            #expect(try Row.fetchOne(db, sql: """
                SELECT sleep_source, time_zone_identifier, cost_revision_cursor FROM recovery_energy_snapshot
                """)?.databaseValues.allSatisfy(\.isNull) == true)
            #expect(try db.columns(in: "workout_calculation_receipt").contains { $0.name == "assumed_night_count" && !$0.isNotNull })
            #expect(try String.fetchAll(db, sql: "SELECT sql FROM sqlite_master WHERE type = 'trigger' AND sql LIKE '%workout_calculation_receipt%' ORDER BY name") == receiptTriggers)
            #expect(try Row.fetchOne(db, sql: "SELECT energy_multiplier_denominator, assumed_night_count FROM workout_calculation_receipt")
                == ["energy_multiplier_denominator": 4, "assumed_night_count": nil])
            // Still immutable, and the new column keeps its CHECK.
            #expect(throws: DatabaseError.self) { try db.execute(sql: "UPDATE workout_calculation_receipt SET assumed_night_count = 1") }
            #expect(throws: DatabaseError.self) {
                try db.execute(sql: """
                    INSERT INTO workout_log(user_id,workout_id,title,ended_at) VALUES ('owner','negative','Migration',100);
                    INSERT INTO workout_calculation_receipt(user_id,workout_id,receipt_schema_version,recorded_at,completeness,
                        scoring_version,source_workout_json,energy_outcome_json,energy_status,energy_multiplier_numerator,
                        energy_multiplier_denominator,energy_formula_version,intervening_debits_json,assumed_night_count)
                    VALUES ('owner','negative',1,100,'sourceInputsUnavailable',1,'{}','{}','applied',1,4,1,'[]',-1)
                    """)
            }

            #expect(throws: DatabaseError.self) {
                try db.execute(sql: "UPDATE recovery_energy_check SET source = 'rulesRevision'")
            }
            try db.execute(sql: "UPDATE recovery_energy_check SET source = 'rulesRevision', snapshot_row = 1")
            #expect(throws: DatabaseError.self) { try db.execute(sql: "UPDATE recovery_energy_check SET source = 'guess'") }

            #expect(throws: DatabaseError.self) { try db.execute(sql: "UPDATE recovery_energy_snapshot SET sleep_source = 'guessed'") }
            #expect(throws: DatabaseError.self) { try db.execute(sql: "UPDATE recovery_energy_snapshot SET time_zone_identifier = ''") }
            #expect(throws: DatabaseError.self) { try db.execute(sql: "UPDATE recovery_energy_snapshot SET cost_revision_cursor = -1") }
            try db.execute(sql: "UPDATE recovery_energy_snapshot SET sleep_source = 'assumed', time_zone_identifier = 'Europe/London', cost_revision_cursor = 1")

            let revision = """
                INSERT INTO recovery_energy_debit_revision(user_id,workout_id,revised_cost,formula_version,reason,operation_key,recorded_at)
                VALUES ('owner',?,19,1,'rules v2 withdrawn 14 Oct 2026','energy-reprice:test',200)
                """
            try db.execute(sql: revision, arguments: ["kept"])
            // One revision per workout, and never for a workout with no debit.
            #expect(throws: DatabaseError.self) { try db.execute(sql: revision, arguments: ["kept"]) }
            #expect(throws: DatabaseError.self) { try db.execute(sql: revision, arguments: ["missing"]) }
        }
    }
}
