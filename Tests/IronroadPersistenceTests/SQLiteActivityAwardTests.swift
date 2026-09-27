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

    private static let end = Date(timeIntervalSince1970: 86_400 * 20_350 + 11 * 3600)

    private static func row(_ id: String = "hevy-w-4", metres: Double? = 1000, seconds: Double? = 300,
                            activity: ActivityType = .rowing, at: Date = end) -> ActivityAwardRequest {
        ActivityAwardRequest(record: ActivityRecord(
            recordID: id, source: .hevy, sourceWorkoutID: "w", activity: activity,
            windowStart: at.addingTimeInterval(-5400), windowEnd: at, windowIsExact: false, occurredAt: at,
            activeSeconds: seconds, elapsedSeconds: nil, distanceMetres: metres, averageWatts: nil
        ), rulesVersion: 6)
    }

    private static func found(_ request: ActivityAwardRequest, in database: IronroadDatabase) throws -> ActivityScore? {
        try database.writer.write { db in
            let score = try writeFoundingActivity(request, causeKey: "test:\(request.record.recordID)",
                                                  recordedAt: request.record.occurredAt, in: db, for: .owner)
            try performReplay(anchor: request.record.occurredAt, reason: .hevyImport,
                              now: request.record.occurredAt, in: db, for: .owner)
            return score
        }
    }

    private static func earned(_ id: String, _ database: IronroadDatabase) throws -> [Skill: Double] {
        try database.writer.read { db in
            try Row.fetchAll(db, sql: "SELECT skill, xp FROM xp_event WHERE workout_id = ? AND kind = 'earned'",
                             arguments: [id]).reduce(into: [:]) { $0[Skill(rawValue: $1["skill"])!] = $1["xp"] }
        }
    }

    @Test func foundingActivityPaysTheSignedOffSplitGradedByP() throws {
        let database = try IronroadDatabase.inMemory()
        let score = try #require(try Self.found(Self.row(), in: database))
        #expect(abs(score.baseXP - 700) < 1e-9)
        let paid = try Self.earned("activity-hevy-w-4", database)
        let version = ScoringVersion.v6
        for (skill, base) in [(Skill.conditioning, 700.0), (.back, 231), (.hamstrings, 231), (.core, 231)] {
            let p = version.skillsTakingLevelMultiplier.contains(skill) ? version.levelMultiplier(forLevel: 1) : 1
            #expect(abs((paid[skill] ?? 0) - base * p) < 1e-6, "\(skill)")
        }
        let revisions = try database.writer.read { db in
            try Row.fetchAll(db, sql: "SELECT revision, cause FROM activity_revision WHERE activity_id = ?",
                             arguments: ["activity-hevy-w-4"])
        }
        #expect(revisions.count == 1 && (revisions[0]["cause"] as String) == "initial")
    }

    @Test func providerRetryIsIdempotent() throws {
        let database = try IronroadDatabase.inMemory()
        _ = try Self.found(Self.row(), in: database)
        #expect(try Self.found(Self.row(), in: database) == nil)
        let counts = try database.writer.read { db in
            (try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM activity")!,
             try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM activity_record")!,
             try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM xp_event WHERE workout_id = 'activity-hevy-w-4'")!)
        }
        #expect(counts == (1, 1, 4))
    }

    @Test func replayNeverRescoresActivityEvidence() throws {
        let database = try IronroadDatabase.inMemory()
        _ = try Self.found(Self.row(), in: database)
        let before = try Self.earned("activity-hevy-w-4", database)
        try database.writer.write { db in
            try db.execute(sql: "UPDATE activity_record SET distance_metres = 5000")
            try performReplay(anchor: nil, reason: .devReplay, now: Self.end, in: db, for: .owner)
        }
        #expect(try Self.earned("activity-hevy-w-4", database) == before)
    }

    @Test func activityWorkoutLogRowIsNotReplayedAsAHevyWorkout() throws {
        let database = try IronroadDatabase.inMemory()
        _ = try Self.found(Self.row(), in: database)
        // Would throw missingHistoricalAdaptation if the workout loop read it.
        try database.writer.write { db in
            try performReplay(anchor: nil, reason: .devReplay, now: Self.end, in: db, for: .owner)
        }
    }

    @Test func unscoreableRowIsRecordedWithItsReasonAndNoXP() throws {
        let database = try IronroadDatabase.inMemory()
        let score = try #require(try Self.found(Self.row(metres: 1000, seconds: nil), in: database))
        #expect(score.method == .invalid && score.explanation == .distanceWithoutActiveTime)
        #expect(try Self.earned("activity-hevy-w-4", database).isEmpty)
        let explanation = try database.writer.read { db in
            try String.fetchOne(db, sql: "SELECT explanation FROM activity")
        }
        #expect(explanation == ActivityScoreCopy.distanceWithoutActiveTime.rawValue)
    }

    @Test func flexibilityContinuesTheDailyCurve() throws {
        let database = try IronroadDatabase.inMemory()
        let morning = Self.end.addingTimeInterval(-4 * 3600)
        _ = try Self.found(Self.row("hevy-a-0", metres: nil, seconds: 45 * 60, activity: .yoga, at: morning), in: database)
        let second = try #require(try Self.found(
            Self.row("hevy-b-0", metres: nil, seconds: 30 * 60, activity: .yoga, at: Self.end), in: database))
        #expect(abs(second.baseXP - (15 + 7.5) * 68) < 1e-9)
    }

    @Test func aVersionWithoutActivityRulesIsRefused() throws {
        let database = try IronroadDatabase.inMemory()
        let request = ActivityAwardRequest(record: Self.row().record, rulesVersion: 5)
        #expect(throws: ActivityScoring.Error.versionHasNoActivityRules(versionID: 5)) {
            try database.writer.write { db in
                try writeFoundingActivity(request, causeKey: "k", recordedAt: Self.end, in: db, for: .owner)
            }
        }
    }

    @Test func workoutListShowsTheActivityWithItsTitleAndNoExercises() async throws {
        let database = try IronroadDatabase.inMemory()
        _ = try Self.found(Self.row(), in: database)
        let store = SQLiteWorkoutHistoryStore(database: database)
        let recent = try await store.recentWorkouts(limit: 10, for: .owner)
        let item = try #require(recent.first { $0.id == "activity-hevy-w-4" })
        #expect(item.title == "Rowing")
        let detail = try #require(try await store.workout(id: "activity-hevy-w-4", for: .owner))
        #expect(detail.exercises.isEmpty)
    }

    @Test func rescoreNeverBackpaysOrRepricesActivities() async throws {
        let database = try IronroadDatabase.inMemory()
        _ = try Self.found(Self.row(), in: database)
        let before = try await database.writer.read { db in
            try Row.fetchAll(db, sql: "SELECT skill, base_xp FROM activity_award_skill ORDER BY skill").map(\.description)
        }
        _ = try await SQLiteProjectionStore(database: database)
            .rescore(toScoringVersion: 5, operationID: "restamp-test", now: Self.end.addingTimeInterval(60), for: .owner)
        let after = try await database.writer.read { db in
            (try Row.fetchAll(db, sql: "SELECT skill, base_xp FROM activity_award_skill ORDER BY skill").map(\.description),
             try Row.fetchOne(db, sql: "SELECT scoring_version, rules_version FROM activity")!,
             try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM activity")!)
        }
        #expect(after.0 == before)
        #expect((after.1["scoring_version"] as Int) == 5 && (after.1["rules_version"] as Int) == 6)
        #expect(after.2 == 1)
    }
}
