import Foundation
import GRDB
import Testing

@testable import IronroadPersistence

@Suite("Workout import migration")
struct WorkoutImportMigrationTests {
    @Test("v35 retains existing awards and claims without inventing a connection date", arguments: [
        "v22-journey-gather", "v33-workout-xp-policy"
    ])
    func legacyUpgradeRetainsRows(previousMigration: String) throws {
        let queue = try DatabaseQueue()
        try IronroadDatabase.migrator.migrate(queue, upTo: previousMigration)
        try queue.write { db in
            try db.execute(sql: """
                INSERT INTO ingest (workout_id, user_id, state, since, error)
                VALUES ('legacy', 'owner', 'failed', 100, 'retry after upgrade')
                """)
            try db.execute(sql: """
                INSERT INTO xp_award (workout_id, user_id, kind, occurred_at)
                VALUES ('legacy', 'owner', 'earned', 50)
                """)
            try db.execute(sql: """
                INSERT INTO xp_event (workout_id, user_id, skill, xp, kind, occurred_at)
                VALUES ('legacy', 'owner', 'chest', 123, 'earned', 50)
                """)
        }
        let before = try queue.read { db in
            try ["ingest", "xp_award", "xp_event"].map { try Row.fetchAll(db, sql: "SELECT * FROM \($0) ORDER BY rowid") }
        }
        try IronroadDatabase.migrator.migrate(queue)
        try queue.read { db in
            let after = try ["ingest", "xp_award", "xp_event"].map { try Row.fetchAll(db, sql: "SELECT * FROM \($0) ORDER BY rowid") }
            #expect(after == before)
            #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM workout_import_state") == 0)
            #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM workout_import_queue") == 0)
            #expect(try String.fetchOne(db, sql: "PRAGMA integrity_check") == "ok")
            #expect(try Row.fetchAll(db, sql: "PRAGMA foreign_key_check").isEmpty)
            #expect(try String.fetchAll(db, sql: "SELECT identifier FROM grdb_migrations ORDER BY rowid") == MigrationLedgerTests.expectedIdentifiers)
        }
    }

    @Test("Import schema enforces scoped queue uniqueness and its connection parent")
    func scopedQueueConstraints() throws {
        let database = try IronroadDatabase.inMemory()
        try database.writer.write { db in
            try db.execute(sql: "INSERT INTO workout_import_state (user_id, connected_at) VALUES ('one', 0), ('two', 0)")
            try db.execute(sql: """
                INSERT INTO workout_import_queue (user_id, workout_id, ended_at, discovered_at)
                VALUES ('one', 'same-id', 1, 2), ('two', 'same-id', 1, 2)
                """)
            #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM workout_import_queue") == 2)
            #expect(throws: DatabaseError.self) {
                try db.execute(sql: "INSERT INTO workout_import_queue (user_id, workout_id, ended_at, discovered_at) VALUES ('one', 'same-id', 1, 2)")
            }
            #expect(throws: DatabaseError.self) {
                try db.execute(sql: "INSERT INTO workout_import_queue (user_id, workout_id, ended_at, discovered_at) VALUES ('missing', 'other-id', 1, 2)")
            }
        }
    }
}
