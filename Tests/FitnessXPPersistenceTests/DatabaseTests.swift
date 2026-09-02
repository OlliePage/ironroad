import Foundation
import GRDB
import Testing

@testable import FitnessXPPersistence

@Suite("Database schema")
struct DatabaseTests {

    @Test("Migrations create every table")
    func migrationsRun() throws {
        let database = try FitnessXPDatabase.inMemory()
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
    }

    @Test("Migrating twice is safe")
    func migrationsAreIdempotent() throws {
        let path = NSTemporaryDirectory() + "fitnessxp-\(UUID().uuidString).sqlite"
        defer { removeDatabaseFiles(at: path) }

        _ = try FitnessXPDatabase(path: path)
        _ = try FitnessXPDatabase(path: path)
    }

    @Test("The workout-history migration is additive over a v1 award")
    func workoutHistoryMigrationPreservesLegacyAward() async throws {
        let path = NSTemporaryDirectory() + "fitnessxp-v1-\(UUID().uuidString).sqlite"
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

        let database = try FitnessXPDatabase(path: path)
        let detail = try #require(
            try await SQLiteWorkoutHistoryStore(database: database)
                .workout(id: "legacy")
        )
        #expect(detail.totalXP == 100)
        #expect(detail.detailsAvailable == false)
        #expect(detail.exercises.isEmpty)
    }

    @Test("A workout and kind can only have one award sentinel")
    func workoutKindAwardUniqueness() throws {
        let database = try FitnessXPDatabase.inMemory()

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
        let database = try FitnessXPDatabase.inMemory()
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
        let database = try FitnessXPDatabase.inMemory()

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
        let database = try FitnessXPDatabase.inMemory()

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
        let database = try FitnessXPDatabase.inMemory()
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
        let database = try FitnessXPDatabase.inMemory()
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
}

private func removeDatabaseFiles(at path: String) {
    let fileManager = FileManager.default
    for suffix in ["", "-shm", "-wal"] {
        try? fileManager.removeItem(atPath: path + suffix)
    }
}
