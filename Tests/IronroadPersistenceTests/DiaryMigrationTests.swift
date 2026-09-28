import Foundation
import GRDB
import Testing
@testable import IronroadPersistence

/// Review of PR #125, finding 14: `MigrationLedgerTests` only checks the
/// ledger's names and order, never that `v62-diaries` (renumbered from
/// v59-diaries when PR #187 landed `v59-activity-awards` through
/// `v61-activity-energy` first) runs cleanly against a database a
/// production deploy has already been writing to. This migrates a queue
/// that already holds unrelated data up to the migration immediately
/// before the diaries one, then runs every migration through to the head
/// (`v62-diaries` included), and checks both that the five new tables
/// exist and that the pre-existing row was never touched —
/// `migrateDiaries(in:)` is pure `CREATE TABLE`, with no rebuild, rename or
/// foreign key, so this is the direct evidence of that.
@Suite("Diary migration")
struct DiaryMigrationTests {
    @Test("v62-diaries runs cleanly on a database already holding data, creating five new tables and touching nothing else")
    func migratesAPopulatedDatabase() throws {
        let queue = try DatabaseQueue()
        let migrator = IronroadDatabase.migrator
        try migrator.migrate(queue, upTo: "v61-activity-energy")
        try queue.write { db in
            try db.execute(sql: """
                INSERT INTO lift_history_workout (user_id, workout_id, ended_at, imported_at)
                VALUES ('owner', 'pre-existing-workout', 1, 2)
                """)
        }

        // No `upTo:` here: this runs every migration still unapplied,
        // through the current head — `v62-diaries` included.
        try migrator.migrate(queue)
        #expect(try queue.read { try Set(String.fetchAll($0, sql: "SELECT identifier FROM grdb_migrations")) }
            .contains("v62-diaries"))

        try queue.read { db in
            for table in ["diary_outing", "diary_reward_claim", "diary_strike", "diary_notice", "content_version"] {
                #expect(try db.tableExists(table), "\(table)")
                #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM \(table)") == 0, "\(table) should start empty")
            }
            // The row inserted before this migration ran is exactly as it was.
            let row = try #require(try Row.fetchOne(
                db, sql: "SELECT ended_at, imported_at FROM lift_history_workout WHERE workout_id = 'pre-existing-workout'"
            ))
            #expect(row["ended_at"] as Double? == 1)
            #expect(row["imported_at"] as Double? == 2)
        }

        try queue.write { db in
            try db.execute(sql: """
                INSERT INTO diary_strike (user_id, task_id, evidence_ref, evidence_summary, struck_at)
                VALUES ('owner', 'barbell.easy.bench-x5', 'workout-1', 'Bench Press (Barbell), 80 kg × 5', 100)
                """)
            try db.execute(sql: """
                INSERT INTO diary_reward_claim (user_id, diary_id, tier, claimed_at, items_json)
                VALUES ('owner', 'barbell', 'easy', 200, '[]')
                """)
        }
        try queue.read { db in
            let strikeCount = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM diary_strike")
            let claimCount = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM diary_reward_claim")
            #expect(strikeCount == 1)
            #expect(claimCount == 1)
        }
    }
}
