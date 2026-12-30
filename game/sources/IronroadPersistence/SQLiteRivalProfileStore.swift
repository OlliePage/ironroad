import Foundation
import GRDB
import IronroadCore
import IronroadServer

func migrateRivalProfile(in db: Database) throws {
    try db.execute(sql: """
        CREATE TABLE rival_profile (
            user_id TEXT PRIMARY KEY NOT NULL,
            revision INTEGER NOT NULL CHECK (revision > 0),
            state TEXT NOT NULL CHECK (state IN ('deferred', 'active', 'paused')),
            name TEXT NOT NULL CHECK (length(name) BETWEEN 1 AND 20),
            difficulty TEXT NOT NULL CHECK (difficulty IN ('easy', 'normal', 'hardcore')),
            weekly_limit INTEGER NOT NULL CHECK (weekly_limit BETWEEN 0 AND 7)
        );
        CREATE TABLE rival_meeting (
            user_id TEXT NOT NULL,
            week_start DOUBLE NOT NULL,
            workout_id TEXT NOT NULL,
            PRIMARY KEY (user_id, week_start, workout_id)
        );
        """)
}

/// A private opponent has no user ID of its own and writes no training history.
/// Meeting receipts are retained for the current week only, until the next visit.
public struct SQLiteRivalProfileStore: RivalProfileStore {
    private let database: IronroadDatabase

    public init(database: IronroadDatabase) { self.database = database }

    public func profile(at now: Date, for user: UserID) async throws -> RivalProfile {
        try validate(occurredAt: now)
        return try await database.writer.read { db in try Self.read(db, now, user) }
    }

    public func save(_ settings: RivalSettings, at now: Date, for user: UserID) async throws -> RivalProfile {
        try validate(occurredAt: now)
        guard let name = RivalSettings.keptName(settings.name), (0...7).contains(settings.weeklyLimit),
              settings.state != .unintroduced, settings.revision >= 0 else { throw RivalError.invalid }
        return try await database.writer.write { db in
            let current = try Self.settings(db, user)
            guard settings.revision == current.revision else { throw RivalError.stale }
            let introduced = current.state == .active || current.state == .paused
            guard settings.state == .active || settings.state == (introduced ? .paused : .deferred) else {
                throw RivalError.invalid
            }
            try db.execute(sql: """
                INSERT INTO rival_profile (user_id, revision, state, name, difficulty, weekly_limit)
                VALUES (?, ?, ?, ?, ?, ?)
                ON CONFLICT(user_id) DO UPDATE SET revision = excluded.revision, state = excluded.state,
                    name = excluded.name, difficulty = excluded.difficulty, weekly_limit = excluded.weekly_limit
                """, arguments: [user.rawValue, current.revision + 1, settings.state.rawValue, name,
                                 settings.difficulty.rawValue, settings.weeklyLimit])
            return try Self.read(db, now, user)
        }
    }

    public func meet(_ request: RivalMeetingRequest, at now: Date, for user: UserID) async throws -> RivalProfile {
        try validate(occurredAt: now)
        return try await database.writer.write { db in
            let profile = try Self.read(db, now, user)
            guard request.revision == profile.settings.revision, request.weekStart == profile.weekStart else {
                throw RivalError.stale
            }
            guard profile.settings.state == .active else { throw RivalError.unavailable }
            let week = profile.weekStart.timeIntervalSince1970
            let key: StatementArguments = [user.rawValue, week, request.workoutID.uuidString]
            if try Bool.fetchOne(db, sql: """
                SELECT EXISTS(SELECT 1 FROM rival_meeting WHERE user_id = ? AND week_start = ? AND workout_id = ?)
                """, arguments: key) == true { return profile }
            guard profile.meetingsThisWeek < profile.effectiveLimit else { throw RivalError.unavailable }
            try db.execute(sql: "DELETE FROM rival_meeting WHERE user_id = ? AND week_start < ?", arguments: [user.rawValue, week])
            try db.execute(sql: "INSERT INTO rival_meeting (user_id, week_start, workout_id) VALUES (?, ?, ?)", arguments: key)
            return RivalProfile(settings: profile.settings, weekStart: profile.weekStart, trainingDays: profile.trainingDays,
                                meetingsThisWeek: profile.meetingsThisWeek + 1)
        }
    }

    private enum StoreError: Error { case invalidProfile, invalidWeek }

    private static func settings(_ db: Database, _ user: UserID) throws -> RivalSettings {
        guard let row = try Row.fetchOne(db, sql: "SELECT * FROM rival_profile WHERE user_id = ?", arguments: [user.rawValue])
        else { return RivalSettings() }
        guard let state = RivalSettings.State(rawValue: row["state"]),
              let difficulty = RivalDifficulty(rawValue: row["difficulty"]) else { throw StoreError.invalidProfile }
        return RivalSettings(revision: row["revision"], state: state, name: row["name"],
                             difficulty: difficulty, weeklyLimit: row["weekly_limit"])
    }

    private static func read(_ db: Database, _ now: Date, _ user: UserID) throws -> RivalProfile {
        let calendar = SkillWeeklyXP.calendar
        let weeks = SkillWeeklyXP.weekStarts(containing: now).suffix(5)
        guard weeks.count == 5, let first = weeks.first, let week = weeks.last else { throw StoreError.invalidWeek }
        // Match the session list's exclusions without fetching every set and exercise.
        let dates = try Double.fetchAll(db, sql: """
            SELECT w.ended_at FROM workout_log w
            WHERE w.user_id = :user AND w.ended_at >= :start AND w.ended_at < :end
              AND \(SQLiteXPForecastStore.recordedWorkout)
            UNION ALL
            SELECT a.occurred_at FROM activity a
            JOIN activity_record r ON r.user_id = a.user_id AND r.record_id = a.scored_record_id
            WHERE a.user_id = :user AND a.occurred_at >= :start AND a.occurred_at < :end
              AND \(SQLiteXPForecastStore.separateHealthActivity)
            """, arguments: ["user": user.rawValue, "start": first.timeIntervalSince1970, "end": week.timeIntervalSince1970])
        let days = Set(dates.map { calendar.startOfDay(for: Date(timeIntervalSince1970: $0)) })
        let trainingDays = zip(weeks, weeks.dropFirst()).map { from, to in
            days.filter { (from..<to).contains($0) }.count
        }
        let count = try Int.fetchOne(db, sql: "SELECT count(*) FROM rival_meeting WHERE user_id = ? AND week_start = ?",
                                     arguments: [user.rawValue, week.timeIntervalSince1970]) ?? 0
        return try RivalProfile(settings: settings(db, user), weekStart: week, trainingDays: trainingDays, meetingsThisWeek: count)
    }
}
