import Foundation
import GRDB
import HevyKit
import IronroadCore
import IronroadServer

/// The XP Forecast's storage: saved plans and the routine library cache,
/// both keyed by user, plus one consistent read of the inputs a forecast
/// folds. It reads the projection stream, Atrophy pauses, the Kinetics
/// wallet, body mass and equipment through the same helpers the scorer and
/// replay use, and it writes only `xp_forecast_plan` and
/// `xp_forecast_library`. Past sessions are a plain read of workout history
/// and recorded activities.
public struct SQLiteXPForecastStore: XPForecastStore {
    private let database: IronroadDatabase
    private let bodyMassResolver: ProjectionBodyMassResolver
    private let mixingEnabled: Bool

    /// `bodyMassResolver` is the projection's own dated resolver, so a
    /// replayed workout reads the same body mass it was scored with.
    /// `mixingEnabled` is the scorer's own switch: without it no workout
    /// spends a waiting drink, so no plan may count one.
    public init(database: IronroadDatabase, bodyMassResolver: @escaping ProjectionBodyMassResolver, mixingEnabled: Bool = false) {
        self.database = database
        self.bodyMassResolver = bodyMassResolver
        self.mixingEnabled = mixingEnabled
    }

    public func inputs(at date: Date, for user: UserID) async throws -> XPForecastInputs {
        let resolver = bodyMassResolver, mixing = mixingEnabled
        return try await database.writer.read { db in
            let (stream, _) = try readProjectionStream(from: db, for: user, bodyMassResolver: resolver)
            var titles: [String: String] = [:]
            for row in try Row.fetchAll(db, sql: "SELECT workout_id, title FROM workout_log WHERE user_id = ?",
                                        arguments: [user.rawValue]) {
                titles[row["workout_id"]] = row["title"]
            }
            var forged: [String: Int64] = [:]
            for row in try Row.fetchAll(db, sql: "SELECT workout_id, forged FROM kinetics_forge WHERE user_id = ?",
                                        arguments: [user.rawValue]) {
                forged[row["workout_id"]] = row["forged"]
            }
            let comebackGap = try readOpenComebackGap(in: db, for: user)
            let worn = try bagReadWorn(db, for: user)
            return XPForecastInputs(
                stream: stream,
                rawDecayPauses: try skillPauseIntervals(in: db, for: user),
                decaySpeeds: try decaySpeeds(in: db, for: user),
                kineticsWallet: try kineticsWallet(in: db, for: user),
                bodyMassKilograms: try resolver(db, date, user),
                equippedItemIDs: Array(try readEquipmentState(from: db, includePending: true, for: user).equippedItemIDs),
                wornItems: worn, smithGear: try smithPiece(worn[.body], in: db, for: user),
                titlesByEntryID: titles,
                kineticsForgedByEntryID: forged,
                comebackGapStartedAt: comebackGap?.startedAt,
                paidComebackGaps: comebackGap?.paidGaps ?? [],
                waitingDrink: mixing ? try readWaitingDrink(in: db, for: user) : nil,
                whetstonesLeft: try readWhetstonesLeft(in: db, for: user),
                flexibilityMinutesEarlierToday: try flexibilityMinutesEarlier(
                    than: date, excludingActivityID: nil, in: db, for: user))
        }
    }

    /// In the player's order (`XPForecastPlanRecord.inOrder`).
    public func plans(for user: UserID) async throws -> [XPForecastPlanRecord] {
        try await database.writer.read { db in
            try Row.fetchAll(db, sql: """
                SELECT body_json FROM xp_forecast_plan WHERE user_id = ?
                """, arguments: [user.rawValue]).map { row in
                try APIJSONCoding.decode(XPForecastPlanRecord.self, from: Data((row["body_json"] as String).utf8))
            }.sorted(by: XPForecastPlanRecord.inOrder)
        }
    }

    public func insertPlan(_ plan: XPForecastPlanRecord, for user: UserID) async throws {
        let body = String(decoding: try APIJSONCoding.encode(plan), as: UTF8.self)
        try await database.writer.write { db in
            try db.execute(sql: """
                INSERT INTO xp_forecast_plan (user_id, plan_id, routine_id, planned_at, body_json)
                VALUES (?, ?, ?, ?, ?)
                """, arguments: [user.rawValue, plan.id, plan.routineID, plan.plannedAt.timeIntervalSince1970, body])
        }
    }

    public func replacePlan(_ plan: XPForecastPlanRecord, for user: UserID) async throws -> Bool {
        let body = String(decoding: try APIJSONCoding.encode(plan), as: UTF8.self)
        return try await database.writer.write { db in
            try db.execute(sql: """
                UPDATE xp_forecast_plan SET routine_id = ?, planned_at = ?, body_json = ?
                WHERE user_id = ? AND plan_id = ?
                """, arguments: [plan.routineID, plan.plannedAt.timeIntervalSince1970, body, user.rawValue, plan.id])
            return db.changesCount > 0
        }
    }

    public func deletePlan(id: String, for user: UserID) async throws -> Bool {
        try await database.writer.write { db in
            try db.execute(sql: "DELETE FROM xp_forecast_plan WHERE user_id = ? AND plan_id = ?",
                           arguments: [user.rawValue, id])
            return db.changesCount > 0
        }
    }

    public func cachedLibrary(for user: UserID) async throws -> XPForecastCachedLibrary? {
        try await database.writer.read { db in
            guard let body = try String.fetchOne(db, sql: "SELECT body_json FROM xp_forecast_library WHERE user_id = ?",
                                                 arguments: [user.rawValue]) else { return nil }
            return try APIJSONCoding.decode(XPForecastCachedLibrary.self, from: Data(body.utf8))
        }
    }

    public func storeLibrary(_ library: XPForecastCachedLibrary, for user: UserID) async throws {
        let body = String(decoding: try APIJSONCoding.encode(library), as: UTF8.self)
        try await database.writer.write { db in
            try db.execute(sql: """
                INSERT INTO xp_forecast_library (user_id, connection, fetched_at, body_json) VALUES (?, ?, ?, ?)
                ON CONFLICT (user_id) DO UPDATE SET connection = excluded.connection,
                    fetched_at = excluded.fetched_at, body_json = excluded.body_json
                """, arguments: [user.rawValue, library.connection, library.fetchedAt.timeIntervalSince1970, body])
        }
    }

    public func usualSpeed(of kind: WorkoutRecordingKind, for user: UserID) async throws -> Double? {
        try await database.writer.read { try readUsualSpeed(of: kind, in: $0, for: user) }
    }

    static let recordedWorkout = """
        w.deleted_at IS NULL
        AND w.workout_id NOT LIKE 'activity-%' AND w.workout_id NOT LIKE 'derived-%'
        AND EXISTS (SELECT 1 FROM workout_exercise e WHERE e.user_id = w.user_id AND e.workout_id = w.workout_id)
        """

    static let separateHealthActivity = """
        r.source = 'health' AND r.link_state <> 'pending'
        AND NOT EXISTS (SELECT 1 FROM activity_record hevy
            JOIN workout_log parent ON parent.user_id = hevy.user_id AND parent.workout_id = hevy.source_workout_id
            WHERE hevy.user_id = a.user_id AND hevy.activity_id = a.activity_id AND hevy.source = 'hevy'
              AND parent.deleted_at IS NULL)
        AND NOT EXISTS (SELECT 1 FROM workout_log removed
            WHERE removed.user_id = a.user_id AND removed.workout_id = a.activity_id AND removed.deleted_at IS NOT NULL)
        """

    public func pastSessions(from: Date, to: Date, for user: UserID) async throws -> [XPForecastPastSession] {
        try await database.writer.read { db in
            var sessions: [XPForecastPastSession] = []
            // Workouts, not activities' or legacy Health awards' own rows,
            // which keep no exercises.
            let workouts = try Row.fetchAll(db, sql: """
                SELECT w.workout_id, w.title, w.ended_at, l.routine_id, json_extract(CAST(l.body AS TEXT), '$.planID') AS plan_id
                FROM workout_log w
                LEFT JOIN logged_workout l ON l.workout_id = w.workout_id AND l.user_id = w.user_id
                WHERE w.user_id = ? AND w.ended_at >= ? AND w.ended_at <= ?
                  AND \(Self.recordedWorkout)
                ORDER BY w.ended_at DESC, w.workout_id
                """, arguments: [user.rawValue, from.timeIntervalSince1970, to.timeIntervalSince1970])
            for row in workouts {
                let workoutID: String = row["workout_id"]
                let title: String = row["title"]
                let exerciseRows = try Row.fetchAll(db, sql: """
                    SELECT exercise_index, title, template_id FROM workout_exercise
                    WHERE user_id = ? AND workout_id = ? ORDER BY exercise_index
                    """, arguments: [user.rawValue, workoutID])
                let setRows = try Row.fetchAll(db, sql: """
                    SELECT exercise_index, set_index, set_type, weight_kg, repetitions, distance_metres, duration_seconds, rpe
                    FROM workout_set WHERE user_id = ? AND workout_id = ? ORDER BY exercise_index, set_index
                    """, arguments: [user.rawValue, workoutID])
                let setsByExercise = Dictionary(grouping: setRows, by: { $0["exercise_index"] as Int })
                let exercises = exerciseRows.map { exercise in
                    let index: Int = exercise["exercise_index"]
                    return (title: exercise["title"] as String, templateID: exercise["template_id"] as String?,
                            sets: (setsByExercise[index] ?? []).map { set in
                        HevyRoutineSet(index: Double(set["set_index"] as Int),
                                       type: XPForecastPastSession.setType(stored: set["set_type"]),
                                       weightKg: set["weight_kg"], reps: set["repetitions"],
                                       distanceMeters: set["distance_metres"], durationSeconds: set["duration_seconds"],
                                       rpe: set["rpe"])
                    })
                }
                sessions.append(XPForecastPastSession(
                    id: XPForecastPastSession.workoutID(workoutID), title: title,
                    occurredAt: Date(timeIntervalSince1970: row["ended_at"]),
                    content: .workout(XPForecastPastSession.routine(workoutID: workoutID, title: title, exercises: exercises)),
                    planID: row["plan_id"], routineID: row["routine_id"]))
            }
            // Activities only Health recorded, priced by the record that pays
            // them. One touched by a workout-app record is that workout's
            // (the same rule the Adventure Log follows); a pending record
            // pays nothing and is not a session of its own.
            let activities = try Row.fetchAll(db, sql: """
                SELECT a.activity_id, a.activity_type, a.occurred_at, a.method,
                       r.active_seconds, r.elapsed_seconds, r.distance_metres, r.average_watts, r.heart_rate_base_xp, r.planned_seconds,
                       (SELECT p.plan_id FROM activity_record p
                        WHERE p.user_id = a.user_id AND p.activity_id = a.activity_id AND p.link_state <> 'pending'
                          AND p.plan_id IS NOT NULL ORDER BY p.recorded_at, p.record_id LIMIT 1) AS plan_id
                FROM activity a
                JOIN activity_record r ON r.user_id = a.user_id AND r.record_id = a.scored_record_id
                WHERE a.user_id = ? AND a.occurred_at >= ? AND a.occurred_at <= ?
                  AND \(Self.separateHealthActivity)
                ORDER BY a.occurred_at DESC, a.activity_id
                """, arguments: [user.rawValue, from.timeIntervalSince1970, to.timeIntervalSince1970])
            for row in activities {
                guard let type = ActivityType(rawValue: row["activity_type"] as String),
                      let method = ActivityScoreMethod(rawValue: row["method"] as String) else { continue }
                let activity = XPForecastPastActivity(
                    activity: type, activeSeconds: row["active_seconds"], elapsedSeconds: row["elapsed_seconds"],
                    distanceMetres: row["distance_metres"], averageWatts: row["average_watts"],
                    heartRateBaseXP: row["heart_rate_base_xp"], method: method, plannedSeconds: row["planned_seconds"])
                sessions.append(XPForecastPastSession(
                    id: XPForecastPastSession.activityID(row["activity_id"]), title: activity.title,
                    occurredAt: Date(timeIntervalSince1970: row["occurred_at"]), content: .activity(activity), planID: row["plan_id"]))
            }
            return sessions
        }
    }
}
