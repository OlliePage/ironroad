import Foundation
import GRDB
import IronroadCore
import Testing
@testable import IronroadPersistence

@Suite struct SQLitePersonalBestTests {
    func fixture() async throws -> IronroadDatabase {
        let database = try IronroadDatabase.inMemory()
        try await database.writer.write { db in
            try db.execute(sql: "INSERT INTO exercise_template (id,title,type,primary_muscle_group,secondary_muscle_groups,is_custom,fetched_at) VALUES ('BB','Bench Press (Barbell)','weight_reps','chest','[]',0,0)")
            for (id, instant, weight, user) in [("old", 1.0, 80.0, "owner"), ("new", 2.0, 90.0, "owner"), ("other-old", 1.0, 100.0, "other"), ("other-new", 2.0, 90.0, "other")] {
                try db.execute(sql: "INSERT INTO xp_award (workout_id,kind,occurred_at,user_id) VALUES (?,'earned',?,?)", arguments: [id,instant,user])
                try db.execute(sql: "INSERT INTO workout_log (workout_id,kind,title,ended_at,user_id) VALUES (?,'earned','Workout',?,?)", arguments: [id,instant,user])
                try db.execute(sql: "INSERT INTO workout_exercise (workout_id,exercise_index,title,template_id,user_id) VALUES (?,0,'Bench','BB',?)", arguments: [id,user])
                try db.execute(sql: "INSERT INTO workout_set (workout_id,exercise_index,set_index,set_type,weight_kg,repetitions,is_scored,user_id) VALUES (?,0,0,'normal',?,1,1,?)", arguments: [id,weight,user])
            }
        }
        return database
    }
    @Test func completeHistoryOnlyAccountScopedAndReadOnly() async throws {
        let database = try await fixture()
        let store = SQLiteLiftRecordsStore(database: database)
        #expect(try await store.newBests(workoutIDs: ["new"], historyEnabled: true, for: .owner).isEmpty)
        let importer = SQLiteLiftHistoryImportStore(database: database)
        try await importer.complete(at: Date(timeIntervalSince1970: 10), for: .owner)
        try await importer.complete(at: Date(timeIntervalSince1970: 10), for: UserID("other"))
        let before = try await SQLiteEnergyCheckTests().snapshot(database)
        let result = try await store.newBests(workoutIDs: ["new"], historyEnabled: true, for: .owner)
        #expect(result["new"]?.first?.previousEstimatedOneRepMaxKilograms == 80)
        #expect(result["new"]?.first?.estimatedOneRepMaxKilograms == 90)
        #expect(try await store.newBests(workoutIDs: ["other-new", "new"], historyEnabled: true, for: UserID("other")).isEmpty)
        #expect(try await store.newBests(workoutIDs: ["new"], historyEnabled: false, for: .owner).isEmpty)
        #expect(try await store.workoutCounts(workoutID: "new", historyEnabled: true, for: .owner)?.lines.first?.newBest == result["new"]?.first)
        #expect(try await SQLiteEnergyCheckTests().snapshot(database) == before)
        try await importer.beginRescan(at: Date(timeIntervalSince1970: 20), for: .owner)
        #expect(try await store.newBests(workoutIDs: ["new"], historyEnabled: true, for: .owner).isEmpty)
        try await importer.complete(at: Date(timeIntervalSince1970: 30), for: .owner)
        #expect(!(try await store.newBests(workoutIDs: ["new"], historyEnabled: true, for: .owner)).isEmpty)
    }
    @Test func rollingEffortStateNeverChangesTheReadTimeRecord() async throws {
        let database = try await fixture()
        let store = SQLiteLiftRecordsStore(database: database)
        let importer = SQLiteLiftHistoryImportStore(database: database)
        try await importer.complete(at: Date(timeIntervalSince1970: 10), for: .owner)
        let expected = try await store.newBests(workoutIDs: ["new"], historyEnabled: true, for: .owner)
        try await database.writer.write { db in
            try db.execute(sql: "INSERT INTO rolling_best (user_id,exercise_id,peak,reference_value,last_observation) VALUES ('owner','BB',1000000,0.01,0)")
        }
        #expect(try await store.newBests(workoutIDs: ["new"], historyEnabled: true, for: .owner) == expected)
        try await importer.recordFailure("provider", at: Date(timeIntervalSince1970: 11), for: .owner)
        #expect(try await store.newBests(workoutIDs: ["new"], historyEnabled: true, for: .owner).isEmpty)
        #expect(try await store.workoutCounts(workoutID: "new", historyEnabled: true, for: .owner)?.lines.first?.newBest == nil)
        try await importer.complete(at: Date(timeIntervalSince1970: 12), for: .owner)
        #expect(try await store.newBests(workoutIDs: ["new"], historyEnabled: true, for: .owner) == expected)
    }
    @Test func editsDeletesAndImportedDuplicatesUseCurrentObservationTruth() async throws {
        let database = try await fixture()
        let store = SQLiteLiftRecordsStore(database: database)
        try await SQLiteLiftHistoryImportStore(database: database).complete(at: Date(timeIntervalSince1970: 10), for: .owner)
        try await database.writer.write { db in
            try db.execute(sql: "INSERT INTO lift_history_workout (user_id,workout_id,ended_at,imported_at) VALUES ('owner','old',1,10)")
            try db.execute(sql: "INSERT INTO lift_history_exercise (user_id,workout_id,exercise_index,title,template_id) VALUES ('owner','old',0,'Bench','BB')")
            try db.execute(sql: "INSERT INTO lift_history_set (user_id,workout_id,exercise_index,set_index,set_type,weight_kg,repetitions) VALUES ('owner','old',0,0,'normal',1000,1)")
        }
        #expect(try await store.newBests(workoutIDs: ["new"], historyEnabled: true, for: .owner)["new"]?.first?.previousEstimatedOneRepMaxKilograms == 80)
        try await database.writer.write { db in
            try db.execute(sql: "UPDATE workout_set SET weight_kg=100 WHERE user_id='owner' AND workout_id='old'")
        }
        #expect(try await store.newBests(workoutIDs: ["new"], historyEnabled: true, for: .owner).isEmpty)
        try await database.writer.write { db in
            try db.execute(sql: "UPDATE workout_log SET deleted_at=20 WHERE user_id='owner' AND workout_id='old'")
        }
        #expect(try await store.newBests(workoutIDs: ["new"], historyEnabled: true, for: .owner).isEmpty)
        #expect(try await store.workoutCounts(workoutID: "old", historyEnabled: true, for: .owner) == nil)
    }
}
