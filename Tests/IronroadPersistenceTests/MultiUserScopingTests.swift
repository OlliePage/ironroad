import Foundation
import GRDB
@testable import IronroadCore
@testable import IronroadPersistence
import Testing

@Suite("Multi-user scoping migration")
struct MultiUserScopingTests {
    /// Every table whose rows belong to one person. `exercise_template` is
    /// deliberately absent: it caches Hevy's global library and is shared.
    private static let scopedTables = [
        "ingest", "rolling_best", "xp_award", "xp_event",
        "workout_log", "workout_exercise", "workout_set", "workout_set_xp",
        "recovery_energy_workout_debit", "recovery_energy_xp_outcome",
        "equipment_drop"
    ]

    private func queue(upTo migration: String? = nil) throws -> DatabaseQueue {
        var configuration = Configuration()
        configuration.prepareDatabase { db in
            try db.execute(sql: "PRAGMA foreign_keys = ON")
        }
        let queue = try DatabaseQueue(configuration: configuration)
        if let migration {
            try IronroadDatabase.migrator.migrate(queue, upTo: migration)
        } else {
            try IronroadDatabase.migrator.migrate(queue)
        }
        return queue
    }

    /// equipment_drop -> workout_log -> xp_award, so seed the whole chain.
    private func seedWorkout(_ db: Database, id: String, user: String? = nil) throws {
        let scoped = try db.columns(in: "workout_log").map(\.name).contains("user_id")
        if scoped, let user {
            try db.execute(sql: """
                INSERT INTO xp_award (workout_id, kind, occurred_at, user_id)
                VALUES (?, 'earned', 0.0, ?)
                """, arguments: [id, user])
            try db.execute(sql: """
                INSERT INTO workout_log
                  (workout_id, kind, title, started_at, ended_at, user_id)
                VALUES (?, 'earned', 'W', 0.0, 1.0, ?)
                """, arguments: [id, user])
        } else {
            try db.execute(sql: """
                INSERT INTO xp_award (workout_id, kind, occurred_at)
                VALUES (?, 'earned', 0.0)
                """, arguments: [id])
            try db.execute(sql: """
                INSERT INTO workout_log
                  (workout_id, kind, title, started_at, ended_at)
                VALUES (?, 'earned', 'W', 0.0, 1.0)
                """, arguments: [id])
        }
    }

    private func insertDrop(
        _ db: Database, user: String, itemID: String, workoutID: String,
        slot: String = "weapon", equipped: Bool = false
    ) throws {
        try db.execute(sql: """
            INSERT INTO equipment_drop
              (item_id, slot, source_workout_id, base_workout_xp, roll, chance,
               acquired_at, equipped_at, user_id)
            VALUES (?, ?, ?, 100.0, 0.1, 0.2, 0.0, ?, ?)
            """, arguments: [itemID, slot, workoutID, equipped ? 1.0 : nil, user])
    }

    private func insertBest(
        _ db: Database, user: String, exerciseID: String, peak: Double
    ) throws {
        try db.execute(sql: """
            INSERT INTO rolling_best
              (exercise_id, peak, reference_value, last_observation, user_id)
            VALUES (?, ?, ?, ?, ?)
            """, arguments: [exerciseID, peak, peak, peak, user])
    }

    // MARK: - Shape

    @Test("Every user-scoped table carries a user_id after v9")
    func scopedTablesGainTheColumn() throws {
        let db = try queue()
        try db.read { db in
            for table in Self.scopedTables {
                let columns = try db.columns(in: table).map(\.name)
                #expect(columns.contains("user_id"), "\(table) is missing user_id")
            }
        }
    }

    @Test("The shared exercise template cache is deliberately not scoped")
    func templateCacheStaysShared() throws {
        let db = try queue()
        try db.read { db in
            let columns = try db.columns(in: "exercise_template").map(\.name)
            #expect(!columns.contains("user_id"))
        }
    }

    @Test("user_id is never nullable, so a row can never be unowned")
    func userIDIsNotNull() throws {
        let db = try queue()
        try db.read { db in
            for table in Self.scopedTables {
                let column = try db.columns(in: table).first { $0.name == "user_id" }
                #expect(column?.isNotNull == true, "\(table).user_id is nullable")
            }
        }
    }

    // MARK: - Migrating a populated v8 database

    @Test("Existing rows are backfilled to the owner rather than left blank")
    func existingRowsBackfillToOwner() throws {
        let db = try queue(upTo: "v8-equipment-drops")
        try db.write { db in
            try seedWorkout(db, id: "w1")
            try db.execute(sql: """
                INSERT INTO rolling_best
                  (exercise_id, peak, reference_value, last_observation)
                VALUES ('bench', 100.0, 100.0, 100.0)
                """)
        }
        try IronroadDatabase.migrator.migrate(db)

        try db.read { db in
            for table in ["workout_log", "rolling_best"] {
                let unowned = try Int.fetchOne(
                    db,
                    sql: "SELECT COUNT(*) FROM \(table) WHERE user_id <> ?",
                    arguments: [UserID.owner.rawValue]
                ) ?? -1
                #expect(unowned == 0, "\(table) has rows not owned by the owner")
            }
        }
    }

    @Test("The migration alters no existing value")
    func migrationPreservesData() throws {
        let db = try queue(upTo: "v8-equipment-drops")
        try db.write { db in
            try db.execute(sql: """
                INSERT INTO rolling_best
                  (exercise_id, peak, reference_value, last_observation)
                VALUES ('bench', 137.5, 130.25, 128.0)
                """)
        }
        try IronroadDatabase.migrator.migrate(db)

        let row = try db.read { db in
            try Row.fetchOne(db, sql: "SELECT * FROM rolling_best WHERE exercise_id = 'bench'")
        }
        #expect(row?["peak"] == 137.5)
        #expect(row?["reference_value"] == 130.25)
        #expect(row?["last_observation"] == 128.0)
    }

    @Test("A rebuilt table keeps every row it had")
    func rebuildLosesNoRows() throws {
        let db = try queue(upTo: "v8-equipment-drops")
        try db.write { db in
            for i in 0..<25 {
                try db.execute(sql: """
                    INSERT INTO rolling_best
                      (exercise_id, peak, reference_value, last_observation)
                    VALUES (?, ?, ?, ?)
                    """, arguments: ["ex\(i)", Double(i), Double(i), Double(i)])
            }
        }
        try IronroadDatabase.migrator.migrate(db)
        let count = try db.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM rolling_best") ?? -1
        }
        #expect(count == 25)
    }

    @Test("The equipment rebuild preserves every row and every column value")
    func equipmentRebuildPreservesData() throws {
        let db = try queue(upTo: "v8-equipment-drops")
        try db.write { db in
            for i in 0..<12 {
                try seedWorkout(db, id: "w\(i)")
                try db.execute(sql: """
                    INSERT INTO equipment_drop
                      (item_id, slot, source_workout_id, base_workout_xp, roll,
                       chance, acquired_at, equipped_at)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                    """, arguments: [
                        "item\(i)", "slot\(i)", "w\(i)",
                        Double(i + 1), 0.25, 0.5, Double(i), i == 3 ? 99.0 : nil
                    ])
            }
        }
        try IronroadDatabase.migrator.migrate(db)

        try db.read { db in
            let count = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM equipment_drop") ?? -1
            #expect(count == 12, "the rebuild lost rows")

            let row = try Row.fetchOne(
                db, sql: "SELECT * FROM equipment_drop WHERE item_id = 'item3'"
            )
            #expect(row?["base_workout_xp"] == 4.0)
            #expect(row?["roll"] == 0.25)
            #expect(row?["chance"] == 0.5)
            #expect(row?["acquired_at"] == 3.0)
            #expect(row?["equipped_at"] == 99.0, "the equipped item was not preserved")
            #expect(row?["source_workout_id"] == "w3")
            #expect(row?["user_id"] == UserID.owner.rawValue)

            // The foreign key onto workout_log must survive the rebuild.
            let violations = try Int.fetchOne(db, sql: """
                SELECT COUNT(*) FROM equipment_drop d
                LEFT JOIN workout_log w ON w.workout_id = d.source_workout_id
                WHERE w.workout_id IS NULL
                """) ?? -1
            #expect(violations == 0)
        }
    }

    // MARK: - The two tables that genuinely break with a second user

    @Test("Two users can each hold the same catalogue item")
    func equipmentIsNoLongerGloballyUnique() throws {
        let db = try queue()
        try db.write { db in
            try seedWorkout(db, id: "w1", user: "owner")
            try seedWorkout(db, id: "w2", user: "second")
            try insertDrop(db, user: "owner", itemID: "ironbound_barbell", workoutID: "w1")
            try insertDrop(db, user: "second", itemID: "ironbound_barbell", workoutID: "w2")
        }
        let count = try db.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM equipment_drop") ?? -1
        }
        #expect(count == 2)
    }

    @Test("One user still cannot hold the same catalogue item twice")
    func equipmentStaysUniquePerUser() throws {
        let db = try queue()
        try db.write { db in
            try seedWorkout(db, id: "w1", user: "owner")
            try seedWorkout(db, id: "w2", user: "owner")
            try insertDrop(db, user: "owner", itemID: "ironbound_barbell", workoutID: "w1")
        }
        #expect(throws: (any Error).self) {
            try db.write { db in
                try insertDrop(db, user: "owner", itemID: "ironbound_barbell", workoutID: "w2")
            }
        }
    }

    @Test("Two users can each be equipped in the same slot")
    func equippedSlotUniquenessIsPerUser() throws {
        let db = try queue()
        try db.write { db in
            try seedWorkout(db, id: "w1", user: "owner")
            try seedWorkout(db, id: "w2", user: "second")
            try insertDrop(db, user: "owner", itemID: "a", workoutID: "w1", equipped: true)
            try insertDrop(db, user: "second", itemID: "b", workoutID: "w2", equipped: true)
        }
        let equipped = try db.read { db in
            try Int.fetchOne(
                db, sql: "SELECT COUNT(*) FROM equipment_drop WHERE equipped_at IS NOT NULL"
            ) ?? -1
        }
        #expect(equipped == 2)
    }

    @Test("One user still cannot equip two items in the same slot")
    func equippedSlotStaysUniqueWithinAUser() throws {
        let db = try queue()
        try db.write { db in
            try seedWorkout(db, id: "w1", user: "owner")
            try seedWorkout(db, id: "w2", user: "owner")
            try insertDrop(db, user: "owner", itemID: "a", workoutID: "w1", equipped: true)
        }
        #expect(throws: (any Error).self) {
            try db.write { db in
                try insertDrop(db, user: "owner", itemID: "b", workoutID: "w2", equipped: true)
            }
        }
    }

    @Test("Two users can each hold a rolling best for the same exercise")
    func rollingBestIsNoLongerGloballyUnique() throws {
        let db = try queue()
        try db.write { db in
            try insertBest(db, user: "owner", exerciseID: "bench", peak: 100)
            try insertBest(db, user: "second", exerciseID: "bench", peak: 60)
        }
        let peaks = try db.read { db in
            try Double.fetchAll(db, sql: "SELECT peak FROM rolling_best ORDER BY user_id")
        }
        #expect(peaks == [100, 60])
    }

    @Test("One user still cannot hold two bests for the same exercise")
    func rollingBestStaysUniqueWithinAUser() throws {
        let db = try queue()
        try db.write { db in
            try insertBest(db, user: "owner", exerciseID: "bench", peak: 100)
        }
        #expect(throws: (any Error).self) {
            try db.write { db in
                try insertBest(db, user: "owner", exerciseID: "bench", peak: 110)
            }
        }
    }

    // MARK: - Awards

    @Test("Two users can each hold an award for the same skill")
    func xpEventUniquenessIsPerUser() throws {
        let db = try queue()
        try db.read { db in
            let sql = try String.fetchOne(
                db,
                sql: "SELECT sql FROM sqlite_master WHERE name = 'idx_xp_event_unique'"
            ) ?? ""
            #expect(sql.contains("user_id"), "the award uniqueness index is not user-scoped")
        }
    }
}
