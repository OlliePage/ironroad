import Foundation
import GRDB
import Testing
@testable import IronroadPersistence

@Suite("Lift history migration")
struct LiftHistoryMigrationTests {
    @Test("The four lift history tables exist and cascade from workout to set")
    func tables() async throws {
        let database = try IronroadDatabase.inMemory()
        try await database.writer.write { db in
            for table in ["lift_history_import", "lift_history_workout", "lift_history_exercise", "lift_history_set"] {
                #expect(try db.tableExists(table), "\(table)")
            }
            try db.execute(sql: "INSERT INTO lift_history_workout (user_id, workout_id, ended_at, imported_at) VALUES ('owner', 'w', 1, 2)")
            try db.execute(sql: "INSERT INTO lift_history_exercise (user_id, workout_id, exercise_index, title, template_id) VALUES ('owner', 'w', 0, 'Bench Press (Barbell)', 'BB')")
            try db.execute(sql: "INSERT INTO lift_history_set (user_id, workout_id, exercise_index, set_index, set_type, weight_kg, repetitions) VALUES ('owner', 'w', 0, 0, 'normal', 100, 5)")
            try db.execute(sql: "DELETE FROM lift_history_workout WHERE workout_id = 'w'")
            #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM lift_history_set") == 0)
        }
    }

    @Test("An import finished before re-scans existed is due its confirming scan, with its cursor kept")
    func rescanBackfill() throws {
        let queue = try DatabaseQueue()
        let migrator = IronroadDatabase.migrator
        try migrator.migrate(queue, upTo: "v57-lift-history")
        try queue.write { db in
            try db.execute(sql: """
                INSERT INTO lift_history_import (user_id, next_page, page_count, started_at, completed_at)
                VALUES ('owner', 28, 27, 100, 200), ('other', 5, 27, 300, NULL), ('failed-first', 3, 27, NULL, NULL)
                """)
            try db.execute(sql: """
                INSERT INTO lift_history_workout (user_id, workout_id, ended_at, imported_at)
                VALUES ('failed-first', 'a', 1, 150), ('failed-first', 'b', 1, 160)
                """)
        }
        try migrator.migrate(queue)
        try queue.read { db in
            let owner = try #require(try Row.fetchOne(db, sql: """
                SELECT next_page, scan_started_at, scan_completed_at, scans_completed
                FROM lift_history_import WHERE user_id = 'owner'
                """))
            #expect(owner["next_page"] as Int? == 28)
            #expect(owner["scan_started_at"] as Double? == 100)
            #expect(owner["scan_completed_at"] as Double? == 200)
            #expect(owner["scans_completed"] as Int? == 1)
            let other = try #require(try Row.fetchOne(db, sql: """
                SELECT scan_started_at, scan_completed_at, scans_completed FROM lift_history_import WHERE user_id = 'other'
                """))
            #expect(other["scan_started_at"] as Double? == 300)
            #expect(other["scan_completed_at"] as Double? == nil)
            #expect(other["scans_completed"] as Int? == 0)
            // A row first written by a failure has no started_at; its scan
            // began no later than its oldest copy, so nothing copied so far
            // is mistaken for unseen.
            let failedFirst = try Double.fetchOne(
                db, sql: "SELECT scan_started_at FROM lift_history_import WHERE user_id = 'failed-first'"
            )
            #expect(failedFirst == 150)
        }
    }

    @Test("History tables reference nothing in the scoring trace")
    func noScoringForeignKeys() async throws {
        let database = try IronroadDatabase.inMemory()
        try await database.writer.read { db in
            for table in ["lift_history_workout", "lift_history_exercise", "lift_history_set"] {
                let targets = try db.foreignKeys(on: table).map(\.destinationTable)
                #expect(targets.allSatisfy { $0.hasPrefix("lift_history_") }, "\(table) → \(targets)")
            }
        }
    }
}
