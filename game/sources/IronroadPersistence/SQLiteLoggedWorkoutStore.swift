import Foundation
import GRDB
import IronroadCore
import IronroadServer

/// `in-train-log`: the lifting workouts made in Ironroad, as sent, and Hevy's
/// own copies of them. What they are worth is in the ordinary scoring tables.
public struct SQLiteLoggedWorkoutStore: LoggedWorkoutStore {
    private let database: IronroadDatabase

    public init(database: IronroadDatabase) {
        self.database = database
    }

    public func record(_ submission: LoggedWorkoutSubmission, body: Data, receivedAt: Date, for user: UserID) async throws
        -> LoggedWorkoutRecording {
        try await database.writer.write { db in
            if let known = try Self.recording(of: submission.id, body: body, in: db, for: user) { return known }
            if !submission.keepBoth, let there = try Self.liftInLog(
                sharing: DateInterval(start: submission.startedAt, end: submission.endedAt),
                except: LoggedWorkouts.workoutID(for: submission.id), in: db, for: user) { return .alreadyInLog(there) }
            try bindRookWager(submission, receivedAt: receivedAt, in: db, for: user)
            if submission.rookPlanReceipt != nil {
                try bindPlannedPractice(submission, receivedAt: receivedAt, in: db, for: user)
            }
            try db.execute(sql: """
                INSERT INTO logged_workout (workout_id, user_id, routine_id, body, started_at, ended_at, received_at)
                VALUES (?, ?, ?, ?, ?, ?, ?)
                """, arguments: [
                    LoggedWorkouts.workoutID(for: submission.id), user.rawValue, submission.routineID, body,
                    submission.startedAt.timeIntervalSince1970, submission.endedAt.timeIntervalSince1970,
                    receivedAt.timeIntervalSince1970,
                ])
            return .recorded
        }
    }

    public func recording(of id: String, body: Data, for user: UserID) async throws -> LoggedWorkoutRecording? {
        try await database.writer.read { db in try Self.recording(of: id, body: body, in: db, for: user) }
    }

    private static func recording(of id: String, body: Data, in db: Database, for user: UserID) throws -> LoggedWorkoutRecording? {
        let workoutID = LoggedWorkouts.workoutID(for: id)
        guard let row = try Row.fetchOne(db, sql: "SELECT user_id, body FROM logged_workout WHERE workout_id = ?",
                                         arguments: [workoutID]) else {
            // Deleted by its player, who left only its id. A phone that sends it
            // once more is done with it.
            return try String.fetchOne(db, sql: "SELECT user_id FROM workout_log WHERE workout_id = ? AND deleted_at IS NOT NULL",
                                       arguments: [workoutID]).map { $0 == user.rawValue ? .duplicate : .conflict }
        }
        return row["user_id"] == user.rawValue && row["body"] == body ? .duplicate : .conflict
    }

    /// How far apart the ends of one lift may be in two apps, where the end is all
    /// that is left of one.
    private static let sameEndSeconds: Double = 600

    /// Whether this is Hevy's copy of a lift logged here that the player has since
    /// deleted. Nothing is left to compare the sets of.
    private static func isOfADeletedLift(_ interval: DateInterval, in db: Database, for user: UserID) throws -> Bool {
        let end = interval.end.timeIntervalSince1970
        return try Bool.fetchOne(db, sql: """
            SELECT EXISTS (SELECT 1 FROM data_left_out WHERE user_id = ? AND kind = ? AND session = ? AND ended_at BETWEEN ? AND ?)
            """, arguments: [user.rawValue, leftOutByItself, liftSession, end - sameEndSeconds, end + sameEndSeconds]) ?? false
    }

    public func stored(workoutID: String, for user: UserID) async throws -> StoredLoggedWorkout? {
        try await database.writer.read { db in
            try Row.fetchOne(db, sql: "SELECT body, started_at, ended_at FROM logged_workout WHERE workout_id = ? AND user_id = ?",
                             arguments: [workoutID, user.rawValue]).map { row in
                StoredLoggedWorkout(
                    submission: try APIJSONCoding.decode(LoggedWorkoutSubmission.self, from: row["body"]),
                    startedAt: Date(timeIntervalSince1970: row["started_at"]), endedAt: Date(timeIntervalSince1970: row["ended_at"]))
            }
        }
    }

    public func liftInLog(sharing interval: DateInterval, except workoutID: String, for user: UserID) async throws -> LiftInLog? {
        try await database.writer.read { db in try Self.liftInLog(sharing: interval, except: workoutID, in: db, for: user) }
    }

    private static func liftInLog(sharing interval: DateInterval, except workoutID: String, in db: Database, for user: UserID) throws
        -> LiftInLog? {
        // Scored lifts, which are those `SQLiteXPForecastStore.pastSessions`
        // calls workouts, then those still to be scored, which no player can
        // have deleted yet.
        let rows = try Row.fetchAll(db, sql: """
            SELECT workout_id, title, NULL AS body, COALESCE(started_at, ended_at - \(LoggedWorkouts.assumedLength)) AS began_at, ended_at
            FROM workout_log w
            WHERE w.user_id = :user AND w.workout_id <> :except AND w.deleted_at IS NULL
              AND w.workout_id NOT LIKE 'activity-%' AND w.workout_id NOT LIKE 'derived-%'
              AND EXISTS (SELECT 1 FROM workout_exercise e WHERE e.user_id = w.user_id AND e.workout_id = w.workout_id)
              AND began_at <= :end AND ended_at >= :start
            UNION ALL
            SELECT workout_id, NULL, body, started_at, ended_at FROM logged_workout l
            WHERE l.user_id = :user AND l.workout_id <> :except AND started_at <= :end AND ended_at >= :start
              AND NOT EXISTS (SELECT 1 FROM workout_log w WHERE w.workout_id = l.workout_id)
            ORDER BY began_at, workout_id
            """, arguments: ["user": user.rawValue, "except": workoutID, "start": interval.start.timeIntervalSince1970,
                             "end": interval.end.timeIntervalSince1970])
        guard let row = rows.first(where: { LoggedWorkouts.sameWorkout(interval, Self.interval(of: $0)) }) else { return nil }
        let title = try (row["body"] as Data?).map { try APIJSONCoding.decode(LoggedWorkoutSubmission.self, from: $0).title }
        return LiftInLog(workoutID: row["workout_id"], title: title ?? row["title"] ?? "", startedAt: Self.interval(of: row).start,
                         endedAt: Date(timeIntervalSince1970: row["ended_at"]))
    }

    public func markRepeat(workoutID: String, sharing interval: DateInterval, sets: Int, at date: Date, for user: UserID) async throws -> Bool {
        try await database.writer.write { db in
            let rows = try Row.fetchAll(db, sql: """
                SELECT workout_id, body, started_at AS began_at, ended_at FROM logged_workout
                WHERE user_id = ? AND started_at <= ? AND ended_at >= ? ORDER BY started_at, workout_id
                """, arguments: [user.rawValue, interval.end.timeIntervalSince1970, interval.start.timeIntervalSince1970])
                .filter { LoggedWorkouts.sameWorkout(interval, Self.interval(of: $0)) }
            // Together, for one workout in Hevy may have been logged here as two.
            let setsLoggedHere = try rows.reduce(0) { sum, row in
                try sum + APIJSONCoding.decode(LoggedWorkoutSubmission.self, from: row["body"]).exercises.reduce(0) { $0 + $1.sets.count }
            }
            guard let ours = rows.first, LoggedWorkouts.isCopy(sets: sets, ofSetsLoggedHere: setsLoggedHere) else {
                guard rows.isEmpty, try Self.isOfADeletedLift(interval, in: db, for: user) else { return false }
                try leaveOutHevys(workoutID, endedAt: interval.end.timeIntervalSince1970, at: date, in: db, for: user)
                return true
            }
            try db.execute(sql: """
                INSERT INTO logged_workout_repeat (workout_id, user_id, logged_workout_id, seen_at) VALUES (?, ?, ?, ?)
                ON CONFLICT (workout_id) DO NOTHING
                """, arguments: [workoutID, user.rawValue, ours["workout_id"] as String, date.timeIntervalSince1970])
            return true
        }
    }

    /// Hevy has been known to give an end before the start, which a
    /// `DateInterval` will not take.
    private static func interval(of row: Row) -> DateInterval {
        let start: Double = row["began_at"], end: Double = row["ended_at"]
        return DateInterval(start: Date(timeIntervalSince1970: min(start, end)), end: Date(timeIntervalSince1970: end))
    }

    public func unclaimed(for user: UserID, limit: Int?) async throws -> [String] {
        if let limit, limit <= 0 { return [] }
        return try await database.writer.read { db in
            try String.fetchAll(db, sql: """
                SELECT workout_id FROM logged_workout l
                WHERE user_id = ? AND NOT EXISTS (SELECT 1 FROM ingest i WHERE i.workout_id = l.workout_id)
                ORDER BY ended_at, workout_id LIMIT ?
                """, arguments: [user.rawValue, limit ?? -1])
        }
    }

    public func waitingForWeight(for user: UserID) async throws -> [WaitingWorkoutPayload] {
        try await database.writer.read { db in
            try Row.fetchAll(db, sql: """
                SELECT l.workout_id, l.body, l.started_at, l.ended_at
                FROM logged_workout l JOIN ingest i ON i.workout_id = l.workout_id AND i.user_id = l.user_id
                WHERE l.user_id = ? AND i.state = 'failed' AND i.error = ?
                ORDER BY l.ended_at DESC, l.workout_id
                """, arguments: [user.rawValue, IngestStatus.needsWeight]).map { row in
                let sent = try APIJSONCoding.decode(LoggedWorkoutSubmission.self, from: row["body"])
                return WaitingWorkoutPayload(
                    id: row["workout_id"], title: sent.title, startedAt: Date(timeIntervalSince1970: row["started_at"]),
                    endedAt: Date(timeIntervalSince1970: row["ended_at"]), setCount: sent.exercises.reduce(0) { $0 + $1.sets.count })
            }
        }
    }

    public func lastSets(templateIDs: [String], for user: UserID) async throws -> [String: TrainLastSets] {
        guard !templateIDs.isEmpty else { return [:] }
        return try await database.writer.read { db in
            let rows = try Row.fetchAll(db, sql: """
                WITH done AS (
                    SELECT e.template_id, w.workout_id, w.ended_at,
                        ROW_NUMBER() OVER (PARTITION BY e.template_id ORDER BY w.ended_at DESC, w.workout_id) AS place
                    FROM workout_exercise e JOIN workout_log w ON w.user_id = e.user_id AND w.workout_id = e.workout_id
                    WHERE e.user_id = ? AND w.deleted_at IS NULL
                      AND e.template_id IN (\(templateIDs.map { _ in "?" }.joined(separator: ", ")))
                      AND EXISTS (SELECT 1 FROM workout_set s
                                  WHERE s.workout_id = e.workout_id AND s.exercise_index = e.exercise_index)
                )
                SELECT done.template_id, done.ended_at, s.set_type, s.weight_kg, s.repetitions, s.distance_metres, s.duration_seconds
                FROM done
                JOIN workout_exercise e ON e.workout_id = done.workout_id AND e.template_id = done.template_id
                JOIN workout_set s ON s.workout_id = e.workout_id AND s.exercise_index = e.exercise_index
                WHERE done.place = 1
                ORDER BY done.template_id, s.exercise_index, s.set_index
                """, arguments: StatementArguments([user.rawValue] + templateIDs))
            return Dictionary(grouping: rows) { $0["template_id"] as String }.mapValues { rows in
                TrainLastSets(doneAt: Date(timeIntervalSince1970: rows[0]["ended_at"]), sets: rows.map(Self.loggedSet))
            }
        }
    }

    private static func loggedSet(_ row: Row) -> LoggedSet {
        let kind: String = row["set_type"], repetitions: Double? = row["repetitions"]
        return LoggedSet(
            kind: LoggedWorkouts.kinds.contains(kind) ? kind : "normal", weightKilograms: row["weight_kg"],
            repetitions: repetitions.flatMap { Int(exactly: $0.rounded()) },
            durationSeconds: row["duration_seconds"], distanceMetres: row["distance_metres"])
    }

    public func againstLastTime(workoutIDs: [String], for user: UserID) async throws -> [String: [LiftAgainstLast]] {
        guard !workoutIDs.isEmpty else { return [:] }
        return try await database.writer.read { db in
            let asked = workoutIDs.map { _ in "?" }.joined(separator: ", ")
            // The same order as `lastSets`, the other way round, so that the one before is the one it named.
            let before = try Row.fetchAll(db, sql: """
                WITH done AS (
                    SELECT DISTINCT e.template_id, w.workout_id, w.ended_at
                    FROM workout_exercise e JOIN workout_log w ON w.user_id = e.user_id AND w.workout_id = e.workout_id
                    WHERE e.user_id = ? AND w.deleted_at IS NULL
                      AND e.template_id IN (SELECT template_id FROM workout_exercise WHERE user_id = ? AND workout_id IN (\(asked)))
                      AND EXISTS (SELECT 1 FROM workout_set s WHERE s.workout_id = e.workout_id AND s.exercise_index = e.exercise_index)
                ), placed AS (
                    SELECT template_id, workout_id,
                        LAG(workout_id) OVER (PARTITION BY template_id ORDER BY ended_at, workout_id DESC) AS before_id
                    FROM done
                )
                SELECT template_id, workout_id, before_id FROM placed WHERE before_id IS NOT NULL AND workout_id IN (\(asked))
                """, arguments: StatementArguments([user.rawValue, user.rawValue] + workoutIDs + workoutIDs))
            struct Lift: Hashable { let workoutID: String, templateID: String }
            var earlier: [Lift: String] = [:]
            for row in before { earlier[Lift(workoutID: row["workout_id"], templateID: row["template_id"])] = row["before_id"] }
            let read = Set(workoutIDs).union(earlier.values).sorted()
            let rows = try Row.fetchAll(db, sql: """
                SELECT e.workout_id, e.exercise_index, e.template_id, e.title,
                    s.set_type, s.weight_kg, s.repetitions, s.distance_metres, s.duration_seconds
                FROM workout_exercise e JOIN workout_set s ON s.workout_id = e.workout_id AND s.exercise_index = e.exercise_index
                WHERE e.user_id = ? AND e.workout_id IN (\(read.map { _ in "?" }.joined(separator: ", ")))
                ORDER BY e.workout_id, e.exercise_index, s.set_index
                """, arguments: StatementArguments([user.rawValue] + read))
            var sets: [Lift: [LoggedSet]] = [:]
            for row in rows {
                guard let templateID = row["template_id"] as String? else { continue }
                sets[Lift(workoutID: row["workout_id"], templateID: templateID), default: []].append(Self.loggedSet(row))
            }
            return Dictionary(grouping: rows) { $0["workout_id"] as String }.filter { workoutIDs.contains($0.key) }.mapValues { rows in
                Dictionary(grouping: rows) { $0["exercise_index"] as Int }.sorted { $0.key < $1.key }.map { index, rows in
                    let templateID: String? = rows[0]["template_id"], workoutID: String = rows[0]["workout_id"]
                    let last = templateID.flatMap { id in
                        earlier[Lift(workoutID: workoutID, templateID: id)].flatMap { sets[Lift(workoutID: $0, templateID: id)] }
                    }
                    return LiftAgainstLast(exerciseIndex: index, templateID: templateID, title: rows[0]["title"],
                                           sets: rows.map(Self.loggedSet), last: last ?? [])
                }
            }
        }
    }

    public func liftsDone(for user: UserID) async throws -> [LiftDone] {
        try await database.writer.read { db in
            try Row.fetchAll(db, sql: """
                SELECT w.workout_id, w.title, w.ended_at, l.routine_id, l.workout_id IS NOT NULL AS is_logged_here
                FROM workout_log w LEFT JOIN logged_workout l ON l.workout_id = w.workout_id
                WHERE w.user_id = ? AND w.deleted_at IS NULL
                  AND w.workout_id NOT LIKE 'activity-%' AND w.workout_id NOT LIKE 'derived-%'
                ORDER BY w.ended_at DESC, w.workout_id
                """, arguments: [user.rawValue]).map { row in
                LiftDone(workoutID: row["workout_id"], title: row["title"], routineID: row["routine_id"], isLoggedHere: row["is_logged_here"],
                         endedAt: Date(timeIntervalSince1970: row["ended_at"]))
            }
        }
    }

    public func runs(routineID: String, title: String, limit: Int, for user: UserID) async throws -> [RoutineRun] {
        try await database.writer.read { db in
            try Row.fetchAll(db, sql: """
                SELECT w.workout_id, w.started_at, w.ended_at
                FROM workout_log w LEFT JOIN logged_workout l ON l.workout_id = w.workout_id
                WHERE w.user_id = ? AND w.deleted_at IS NULL
                  AND w.workout_id NOT LIKE 'activity-%' AND w.workout_id NOT LIKE 'derived-%'
                  AND CASE WHEN l.workout_id IS NULL THEN w.title = ? ELSE l.routine_id = ? END
                ORDER BY w.ended_at DESC, w.workout_id LIMIT ?
                """, arguments: [user.rawValue, title, routineID, limit]).map { row in
                RoutineRun(workoutID: row["workout_id"],
                           startedAt: (row["started_at"] as Double?).map(Date.init(timeIntervalSince1970:)),
                           endedAt: Date(timeIntervalSince1970: row["ended_at"]))
            }
        }
    }
}

/// `workout_id` is `ironroad-` and the ID the app gave the workout. A copy Hevy
/// sends of one is kept in the second table and never scored.
func migrateLoggedWorkouts(in db: Database) throws {
    try db.execute(sql: """
        CREATE TABLE logged_workout (
            workout_id TEXT PRIMARY KEY NOT NULL,
            user_id TEXT NOT NULL REFERENCES account(user_id),
            routine_id TEXT,
            body BLOB NOT NULL,
            started_at DOUBLE NOT NULL,
            ended_at DOUBLE NOT NULL,
            received_at DOUBLE NOT NULL
        );
        CREATE TABLE logged_workout_repeat (
            workout_id TEXT PRIMARY KEY NOT NULL,
            user_id TEXT NOT NULL REFERENCES account(user_id),
            logged_workout_id TEXT NOT NULL REFERENCES logged_workout(workout_id),
            seen_at DOUBLE NOT NULL
        );
        """)
}
