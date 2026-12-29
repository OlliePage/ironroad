import GRDB
import IronroadCore

/// The exercise whose picture stands for an entry in a list: the first one of a
/// workout, or for a run or a swim the exercise that is the same activity.
func pictureTemplateID(ofEntry entryID: String, exercises: [WorkoutExercisePayload] = [], in db: Database,
                       for user: UserID) throws -> String? {
    if let kept = exercises.lazy.compactMap(\.templateID).first { return kept }
    if let first = try String.fetchOne(db, sql: """
        SELECT template_id FROM workout_exercise
        WHERE user_id = ? AND workout_id = ? AND template_id IS NOT NULL
        ORDER BY exercise_index LIMIT 1
        """, arguments: [user.rawValue, entryID]) { return first }
    guard ActivityAwards.isActivityAwardID(entryID) else { return nil }
    if let kind = try recordedKind(ofEntry: entryID, in: db, for: user) { return kind.pictureTemplateID }
    return try String.fetchOne(db, sql: """
        SELECT activity_type FROM activity_record WHERE user_id = ? AND activity_id = ?
        ORDER BY recorded_at, record_id LIMIT 1
        """, arguments: [user.rawValue, entryID]).flatMap(ActivityType.init(rawValue:))?.pictureTemplateID
}
