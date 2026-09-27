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
