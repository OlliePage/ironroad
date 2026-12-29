import IronroadCore
import IronroadServer
import Foundation
import GRDB
import HevyKit

/// The collection log as a projection over two tables ingest already keeps:
/// the wholesale-refreshed exercise template cache is the item table, and the
/// immutable workout trace says which slots are filled and how well. Nothing
/// here is written, so deleting nothing changes nothing — the log is exactly
/// as true as the trace.
///
/// The muscle-group-to-skill mapping is `MuscleGroupAttribution.skill(for:)`,
/// the same one scoring uses, so a template files under the skill its sets
/// paid XP to. Templates whose group maps to no skill (cardio, neck, the
/// adductors and abductors, full body, other) fall into the "other" group;
/// custom templates are excluded from the slots and counted, because the
/// spec's item table is Hevy's library.
public struct SQLiteCollectionLogStore: CollectionLogStore {
    private let database: IronroadDatabase
    private let constants: CollectionLogConstants
    /// The Epley divisor scoring uses, so the log's best e1RM and the rolling
    /// best it feeds are the same estimate of the same set.
    private let epleyRepetitionDivisor: Double

    public init(
        database: IronroadDatabase,
        constants: CollectionLogConstants = .default,
        liftingConstants: LiftingXP.Constants = .default
    ) {
        self.database = database
        self.constants = constants
        self.epleyRepetitionDivisor = liftingConstants.epleyRepetitionDivisor
    }

    public func collectionLog(for user: UserID) async throws -> CollectionLogPayload {
        let (templates, statistics) = try await database.writer.read { db in
            (
                try readLibrary(from: db, for: user),
                try readStatistics(
                    epleyRepetitionDivisor: epleyRepetitionDivisor, from: db, for: user
                )
            )
        }
        return CollectionLog.build(
            templates: templates.filter { statistics[$0.id] != nil || !ExerciseLibrary.replacedIDs.contains($0.id) },
            statistics: statistics,
            constants: constants
        )
    }
}

/// Somebody else's custom exercises are left out, and out of the count of those
/// that do not count (`SQLiteLiftRecordsStore.isVisibleTemplate`).
private func readLibrary(from db: Database, for user: UserID) throws -> [CollectionLogTemplate] {
    let rows = try Row.fetchAll(
        db,
        sql: """
            SELECT id, title, primary_muscle_group, is_custom
            FROM exercise_template
            WHERE \(SQLiteLiftRecordsStore.isVisibleTemplate)
            ORDER BY id
            """,
        arguments: SQLiteLiftRecordsStore.visibleTemplateArguments(for: user)
    )
    return rows.map { row in
        let id: String = row["id"]
        let title: String? = row["title"]
        let groupRaw: String? = row["primary_muscle_group"]
        let isCustom: Bool? = row["is_custom"]
        let skill = groupRaw
            .map(HevyMuscleGroup.init(rawValue:))
            .flatMap(MuscleGroupAttribution.skill(for:))
        return CollectionLogTemplate(
            id: id,
            title: (title?.isEmpty == false ? title : nil) ?? id,
            muscleGroup: groupRaw ?? "",
            skill: skill,
            isCustom: isCustom ?? false
        )
    }
}

private func readStatistics(
    epleyRepetitionDivisor: Double,
    from db: Database,
    for user: UserID
) throws -> [String: CollectionLogTemplateStatistics] {
    // A template counts as logged once per workout however many times the
    // workout used it, hence the DISTINCT. Every set with both a weight and
    // repetitions feeds the volume and the e1RM, warm-ups included: the log
    // is a record of what was done, not a scoring pass, and `is_scored` is
    // the scorer's verdict about XP rather than about whether the lift
    // happened.
    let rows = try Row.fetchAll(
        db,
        sql: """
            SELECT exercise.template_id AS template_id,
                   COUNT(DISTINCT exercise.workout_id) AS sessions,
                   MIN(history.ended_at) AS first_logged_at,
                   COALESCE(SUM(
                       CASE WHEN set_row.weight_kg > 0 AND set_row.repetitions > 0
                            THEN set_row.weight_kg * set_row.repetitions END
                   ), 0) AS volume,
                   MAX(
                       CASE WHEN set_row.weight_kg > 0 AND set_row.repetitions > 0
                            THEN set_row.weight_kg * (1 + set_row.repetitions / ?) END
                   ) AS best_e1rm
            FROM workout_exercise exercise
            JOIN workout_log history
              ON history.workout_id = exercise.workout_id
             AND history.user_id = exercise.user_id
            LEFT JOIN workout_set set_row
              ON set_row.workout_id = exercise.workout_id
             AND set_row.exercise_index = exercise.exercise_index
             AND set_row.user_id = exercise.user_id
            WHERE exercise.user_id = ? AND exercise.template_id IS NOT NULL
            GROUP BY exercise.template_id
            """,
        arguments: [epleyRepetitionDivisor, user.rawValue]
    )
    return rows.reduce(into: [:]) { result, row in
        let templateID: String = row["template_id"]
        let firstLogged: Double? = row["first_logged_at"]
        result[templateID] = CollectionLogTemplateStatistics(
            sessions: row["sessions"],
            bestEstimatedOneRepMaxKilograms: row["best_e1rm"],
            lifetimeVolumeKilograms: row["volume"],
            firstLoggedAt: firstLogged.map { Date(timeIntervalSince1970: $0) }
        )
    }
}
