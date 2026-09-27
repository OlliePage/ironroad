import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing
@testable import IronroadPersistence

@Suite("SQLite activity awards")
struct SQLiteActivityAwardTests {

    @Test func activityTablesExistWithTheirKeys() throws {
        let database = try IronroadDatabase.inMemory()
        try database.writer.read { db in
            for table in ["activity", "activity_award_skill", "activity_record", "activity_revision"] {
                #expect(try db.tableExists(table), "\(table) missing")
            }
            let recordColumns = Set(try db.columns(in: "activity_record").map(\.name))
            #expect(recordColumns.isSuperset(of: [
                "user_id", "record_id", "activity_id", "source", "source_workout_id", "activity_type",
                "window_start", "window_end", "window_is_exact", "occurred_at", "active_seconds",
                "elapsed_seconds", "distance_metres", "average_watts", "heart_rate_base_xp",
                "rules_version", "link_state", "recorded_at",
            ]))
            let activityColumns = Set(try db.columns(in: "activity").map(\.name))
            #expect(activityColumns.isSuperset(of: [
                "user_id", "activity_id", "activity_type", "occurred_at", "scoring_version", "rules_version",
                "revision", "scored_record_id", "method", "explanation", "speed_factor", "founding_base_xp",
            ]))
        }
    }
}
