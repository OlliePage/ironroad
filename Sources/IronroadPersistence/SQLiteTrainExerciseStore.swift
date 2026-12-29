import Foundation
import GRDB
import HevyKit
import IronroadCore
import IronroadServer

/// The exercise library as one player may see it, with what they did last.
/// Three queries, however long the library is.
public struct SQLiteTrainExerciseStore: TrainExerciseStore {
    private let database: IronroadDatabase

    public init(database: IronroadDatabase) { self.database = database }

    public func exercises(historyEnabled: Bool, for user: UserID) async throws -> [TrainKnownExercise] {
        try await database.writer.read { db in
            let last = try Self.last(historyEnabled: historyEnabled, in: db, for: user)
            let own = try SQLiteOwnExerciseStore.kept(in: db, for: user).map { TrainKnownExercise(own: $0, last: last[$0.exercise.id]) }
            let shared: [TrainKnownExercise] = try Row.fetchAll(db, sql: """
                SELECT id, title, type, primary_muscle_group, secondary_muscle_groups, is_custom FROM exercise_template
                WHERE \(SQLiteLiftRecordsStore.isVisibleTemplate) ORDER BY id
                """, arguments: SQLiteLiftRecordsStore.visibleTemplateArguments(for: user)).map { row in
                let template = try decodeCachedExerciseTemplate(row)
                return TrainKnownExercise(template: template, last: template.id.flatMap { last[$0] })
            }
            return own + shared.filter { $0.last != nil || !ExerciseLibrary.replacedIDs.contains($0.template.id ?? "") }
        }
    }

    public func mayShow(_ templateID: String, to user: UserID) async throws -> Bool {
        try await database.writer.read { db in
            try Bool.fetchOne(db, sql: """
                SELECT EXISTS (SELECT 1 FROM exercise_template WHERE id = ? AND \(SQLiteLiftRecordsStore.isVisibleTemplate))
                """, arguments: StatementArguments([templateID]) + SQLiteLiftRecordsStore.visibleTemplateArguments(for: user)) ?? false
        }
    }

    private static func last(historyEnabled: Bool, in db: Database, for user: UserID) throws -> [String: TrainLastSets] {
        // A workout in both is the Log's, a deleted one too: deleted means deleted.
        let counted = """
            UNION ALL
            SELECT e.template_id, w.workout_id, w.ended_at, 1
            FROM lift_history_workout w JOIN lift_history_exercise e ON e.user_id = w.user_id AND e.workout_id = w.workout_id
            WHERE w.user_id = ? AND e.template_id IS NOT NULL
              AND NOT EXISTS (SELECT 1 FROM workout_log l WHERE l.user_id = w.user_id AND l.workout_id = w.workout_id)
            """
        let rows = try Row.fetchAll(db, sql: """
            WITH done (template_id, workout_id, ended_at, is_counted) AS (
                SELECT e.template_id, w.workout_id, w.ended_at, 0
                FROM workout_exercise e JOIN workout_log w ON w.user_id = e.user_id AND w.workout_id = e.workout_id
                WHERE e.user_id = ? AND w.deleted_at IS NULL AND e.template_id IS NOT NULL
                \(historyEnabled ? counted : "")
            ), newest AS (
                SELECT *, ROW_NUMBER() OVER (PARTITION BY template_id ORDER BY ended_at DESC, is_counted, workout_id) AS place FROM done
            )
            SELECT n.template_id, n.ended_at, s.set_type, s.weight_kg, s.repetitions, s.distance_metres, s.duration_seconds,
                e.exercise_index AS exercise_place, s.set_index AS set_place
            FROM newest n JOIN workout_exercise e ON e.workout_id = n.workout_id AND e.template_id = n.template_id
            LEFT JOIN workout_set s ON s.workout_id = e.workout_id AND s.exercise_index = e.exercise_index
            WHERE n.place = 1 AND n.is_counted = 0
            UNION ALL
            SELECT n.template_id, n.ended_at, s.set_type, s.weight_kg, s.repetitions, NULL, NULL, e.exercise_index, s.set_index
            FROM newest n JOIN lift_history_exercise e ON e.user_id = ? AND e.workout_id = n.workout_id AND e.template_id = n.template_id
            LEFT JOIN lift_history_set s ON s.user_id = e.user_id AND s.workout_id = e.workout_id AND s.exercise_index = e.exercise_index
            WHERE n.place = 1 AND n.is_counted = 1
            ORDER BY exercise_place, set_place
            """, arguments: StatementArguments(Array(repeating: user.rawValue, count: historyEnabled ? 3 : 2)))
        return Dictionary(grouping: rows) { $0["template_id"] as String }.mapValues { rows in
            TrainLastSets(doneAt: Date(timeIntervalSince1970: rows[0]["ended_at"]), sets: rows.compactMap { row in
                guard let kind = row["set_type"] as String? else { return nil }
                return LoggedSet(kind: kind, weightKilograms: row["weight_kg"],
                                 repetitions: (row["repetitions"] as Double?).flatMap { Int(exactly: $0.rounded()) },
                                 durationSeconds: row["duration_seconds"], distanceMetres: row["distance_metres"])
            })
        }
    }
}
