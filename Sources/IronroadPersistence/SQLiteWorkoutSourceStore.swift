import Foundation
import GRDB
import IronroadCore
import IronroadServer

/// `in-train-sources`: when a player switched Hevy on and off, and the workouts
/// that finished while it was off. What is already in the Log is not touched.
public struct SQLiteWorkoutSourceStore: WorkoutSourceStore {
    private let database: IronroadDatabase

    public init(database: IronroadDatabase) { self.database = database }

    public func hevy(for user: UserID) async throws -> HevySwitch {
        try await database.writer.read { db in try hevySwitch(in: db, for: user) }
    }

    public func setHevy(on: Bool, at date: Date, for user: UserID) async throws -> HevySwitch {
        try validate(occurredAt: date)
        return try await database.writer.write { db in
            let current = try hevySwitch(in: db, for: user)
            guard current.isOn != on else { return current }
            // Never before the last change, so a clock put back cannot change
            // which workouts have already been left out.
            let at = max(date, current.changedAt ?? date)
            try db.execute(sql: """
                INSERT INTO hevy_source_change (user_id, changed_at, is_on) VALUES (?, ?, ?)
                ON CONFLICT(user_id, changed_at) DO UPDATE SET is_on = excluded.is_on
                """, arguments: [user.rawValue, at.timeIntervalSince1970, on])
            return try hevySwitch(in: db, for: user)
        }
    }

    public func leaveOut(workoutID: String, endedAt: Date, at date: Date, for user: UserID) async throws {
        try validate(occurredAt: endedAt)
        try await database.writer.write { db in
            try db.execute(sql: """
                INSERT INTO hevy_workout_left_out (user_id, workout_id, ended_at, left_out_at) VALUES (?, ?, ?, ?)
                ON CONFLICT(user_id, workout_id) DO NOTHING
                """, arguments: [user.rawValue, workoutID, endedAt.timeIntervalSince1970, date.timeIntervalSince1970])
        }
    }

    public func keepsHevys(for user: UserID) async throws -> Bool {
        try await database.writer.read { db in
            try Bool.fetchOne(db, sql: """
                SELECT EXISTS (SELECT 1 FROM workout_exercise WHERE user_id = :user AND workout_id NOT LIKE '\(LoggedWorkouts.idPrefix)%')
                    OR EXISTS (SELECT 1 FROM lift_history_workout WHERE user_id = :user)
                    OR EXISTS (SELECT 1 FROM train_library_routine WHERE user_id = :user)
                """, arguments: ["user": user.rawValue]) ?? false
        }
    }
}

/// Whether this server can still read a player's Hevy, and so bring back what
/// they delete. A friend who took their key back has no switch to turn off.
func canReadHevy(in db: Database, for user: UserID) throws -> Bool {
    guard try hevySwitch(in: db, for: user).isOn else { return false }
    return try user == .owner || Bool.fetchOne(
        db, sql: "SELECT EXISTS (SELECT 1 FROM hevy_connection WHERE user_id = ?)", arguments: [user.rawValue]) == true
}

func hevySwitch(in db: Database, for user: UserID) throws -> HevySwitch {
    HevySwitch(try Row.fetchAll(db, sql: "SELECT changed_at, is_on FROM hevy_source_change WHERE user_id = ?",
                                arguments: [user.rawValue]).map {
        HevySwitch.Change(at: Date(timeIntervalSince1970: $0["changed_at"]), isOn: $0["is_on"])
    })
}

func migrateWorkoutSources(in db: Database) throws {
    try db.execute(sql: """
        CREATE TABLE hevy_source_change (
            user_id TEXT NOT NULL REFERENCES account(user_id),
            changed_at DOUBLE NOT NULL,
            is_on INTEGER NOT NULL,
            PRIMARY KEY (user_id, changed_at)
        );
        CREATE TABLE hevy_workout_left_out (
            user_id TEXT NOT NULL REFERENCES account(user_id),
            workout_id TEXT NOT NULL,
            ended_at DOUBLE NOT NULL,
            left_out_at DOUBLE NOT NULL,
            PRIMARY KEY (user_id, workout_id)
        );
        """)
}
