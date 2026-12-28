import Foundation
import GRDB
import HevyKit
import IronroadCore

/// One outing, or one set of a workout, that can be raced or hold a medal. It
/// may come from three places: the activities the server pays, the running,
/// rowing and riding sets of a workout, and Apple Health's older outings.
struct PastEffort {
    let id: String
    /// The entry in the Log it belongs to. An older outing is in no Log.
    let workoutID: String
    /// What its track is asked for. Nil for a set and for an older outing.
    let recordID: String?
    let title: String
    let startedAt: Double
    let endedAt: Double
    let activeSeconds: Double
    let raceSeconds: Double
    let metres: Double
    let hasTrack: Bool
    let isIndoor: Bool
    /// It only marks its place, so that a page asked for after it still follows on.
    let isDeleted: Bool
}

/// Every effort of one kind, newest first, each run once. An activity the
/// server pays comes before a set of the same run, and a set before Health's.
///
/// A workout of several sets gives one for each, never their sum: five
/// kilometres with rests between them are not a 5 km run.
func readPastEfforts(_ kind: ActivityType, in db: Database, for user: UserID) throws -> [PastEffort] {
    let activities = try readActivityOutings(kind, in: db, for: user)
    let sets = try readSetEfforts(kind, in: db, for: user)
    let older = try readOlderOutings(kind, besides: activities.map(\.effort) + sets, in: db, for: user)
    return (activities.filter { !$0.isMadeOfSets }.map(\.effort) + sets + older).sorted { ($0.startedAt, $0.id) > ($1.startedAt, $1.id) }
}

/// Every effort of one kind, for medals (plan of 28 December 2026).
func readActivityEfforts(kind: MedalKind, in db: Database, for user: UserID) throws -> [MedalEffort] {
    let activity: ActivityType = switch kind {
    case .running: .running
    case .walking: .walking
    case .rowing: .rowing
    case .swimming: .swimming
    case .outdoorCycling, .indoorCycling: .cycling
    }
    return try readPastEfforts(activity, in: db, for: user)
        .filter { !$0.isDeleted && MedalKind(activity, isIndoor: $0.isIndoor) == kind }
        .map { MedalEffort(id: $0.id, workoutID: $0.workoutID, startedAt: Date(timeIntervalSince1970: $0.startedAt),
                           raceSeconds: $0.raceSeconds, metres: $0.metres) }
}

private func readActivityOutings(_ kind: ActivityType, in db: Database, for user: UserID) throws -> [(effort: PastEffort, isMadeOfSets: Bool)] {
    // One row for each activity, by the record that pays it. The track may be
    // another's: Ironroad's own run, answered "Same" to a copy that came first
    // and still pays.
    try Row.fetchAll(db, sql: """
        SELECT activity.activity_id, activity.scored_record_id, entry.title, entry.deleted_at,
               paying.window_start, paying.window_end, paying.active_seconds, paying.distance_metres,
               -- Start to end, pauses and all. Hevy says only how long an
               -- exercise took, so Health's copy of it is asked first.
               MAX(paying.active_seconds, COALESCE(
                   CASE WHEN paying.source = 'health' THEN paying.window_end - paying.window_start END,
                   (SELECT MIN(health.window_end - health.window_start) FROM activity_record health
                    WHERE health.user_id = activity.user_id AND health.activity_id = activity.activity_id
                      AND health.source = 'health' AND health.link_state <> 'pending'), 0)) AS race_seconds,
               NOT EXISTS (SELECT 1 FROM activity_record health
                           WHERE health.user_id = activity.user_id AND health.activity_id = activity.activity_id
                             AND health.source = 'health' AND health.link_state <> 'pending') AS is_made_of_sets,
               COALESCE(
                   (SELECT record_id FROM activity_track track
                    WHERE track.user_id = activity.user_id AND track.record_id = activity.scored_record_id
                      AND track.metres_json <> '[]'),
                   (SELECT MIN(track.record_id) FROM activity_track track
                    JOIN activity_record own ON own.user_id = track.user_id AND own.record_id = track.record_id
                    WHERE track.user_id = activity.user_id AND own.activity_id = activity.activity_id
                      AND own.link_state <> 'pending' AND track.metres_json <> '[]')) AS tracked_record_id,
               EXISTS (SELECT 1 FROM activity_track track
                       JOIN activity_record own ON own.user_id = track.user_id AND own.record_id = track.record_id
                       WHERE track.user_id = activity.user_id AND own.activity_id = activity.activity_id
                         AND own.link_state <> 'pending' AND track.is_indoor) AS is_indoor
        FROM activity
        JOIN activity_record paying ON paying.user_id = activity.user_id AND paying.record_id = activity.scored_record_id
        JOIN workout_log entry ON entry.user_id = activity.user_id AND entry.workout_id = activity.activity_id
        WHERE activity.user_id = ? AND activity.activity_type = ? AND paying.active_seconds > 0 AND paying.distance_metres > 0
        """, arguments: [user.rawValue, kind.rawValue]).map { row in
        let id: String = row["activity_id"], tracked: String? = row["tracked_record_id"]
        return (PastEffort(id: id, workoutID: id, recordID: tracked ?? row["scored_record_id"],
                           title: row["title"] ?? ActivityDisplayCopy.title(for: kind), startedAt: row["window_start"],
                           endedAt: row["window_end"], activeSeconds: row["active_seconds"], raceSeconds: row["race_seconds"],
                           metres: row["distance_metres"], hasTrack: tracked != nil, isIndoor: row["is_indoor"],
                           isDeleted: row["deleted_at"] != nil),
                row["is_made_of_sets"])
    }
}

/// Known by the exercise's template and never by its name.
private func readSetEfforts(_ kind: ActivityType, in db: Database, for user: UserID) throws -> [PastEffort] {
    let templates = HevyActivityAdapter.activityByTemplateID.filter { $0.value == kind }.map(\.key)
    guard !templates.isEmpty else { return [] }
    let marks = templates.map { _ in "?" }.joined(separator: ", ")
    return try Row.fetchAll(db, sql: """
        SELECT entry.workout_id, entry.started_at, entry.ended_at, entry.deleted_at, exercise.title, exercise.template_id,
               own.exercise_index, own.set_index, own.distance_metres, own.duration_seconds
        FROM workout_exercise exercise
        JOIN workout_log entry ON entry.user_id = exercise.user_id AND entry.workout_id = exercise.workout_id
        JOIN workout_set own ON own.user_id = exercise.user_id AND own.workout_id = exercise.workout_id
             AND own.exercise_index = exercise.exercise_index
        WHERE exercise.user_id = ? AND exercise.template_id IN (\(marks))
          AND LOWER(own.set_type) IN ('normal', 'failure', 'dropset')
          AND own.distance_metres > 0 AND own.duration_seconds > 0
          -- Health recorded it as well, or it was deleted from the Log by itself.
          AND NOT EXISTS (
              SELECT 1 FROM activity_record record
              WHERE record.user_id = exercise.user_id
                AND record.record_id = 'hevy-' || exercise.workout_id || '-' || exercise.exercise_index
                AND (\(activityIsDeletedSQL("record"))
                     OR record.link_state <> 'pending' AND EXISTS (
                         SELECT 1 FROM activity_record health
                         WHERE health.user_id = record.user_id AND health.activity_id = record.activity_id
                           AND health.source = 'health' AND health.link_state <> 'pending')))
        """, arguments: StatementArguments([user.rawValue] + templates)).compactMap { row in
        let workoutID: String = row["workout_id"], exercise: Int = row["exercise_index"], set: Int = row["set_index"]
        let metres: Double = row["distance_metres"], seconds: Double = row["duration_seconds"], endedAt: Double = row["ended_at"]
        let isIndoor = HevyActivityAdapter.isIndoorBike(row["template_id"])
        // A sprint of 400 m is part of a workout, and nobody's last run.
        if let medals = MedalKind(kind, isIndoor: isIndoor), medals.distance(of: metres) == nil { return nil }
        return PastEffort(id: "set-\(workoutID)-\(exercise)-\(set)", workoutID: workoutID, recordID: nil, title: row["title"],
                          startedAt: row["started_at"] ?? endedAt - seconds, endedAt: endedAt, activeSeconds: seconds, raceSeconds: seconds,
                          metres: metres, hasTrack: false, isIndoor: isIndoor, isDeleted: row["deleted_at"] != nil)
    }
}

/// Outings the phone sent for the diaries, many from before Ironroad. They pay
/// nothing and are in no Log.
private func readOlderOutings(_ kind: ActivityType, besides known: [PastEffort], in db: Database, for user: UserID) throws -> [PastEffort] {
    let kinds = kind == .cycling ? [DiaryOutingKind.cycling, .indoorCycling] : DiaryOutingKind(rawValue: kind.rawValue).map { [$0] } ?? []
    guard !kinds.isEmpty else { return [] }
    // An outing the server has under its own ID, or as an award, is that one's
    // to show or, once deleted, to leave out. So is a copy under another ID.
    let recorded = try Row.fetchAll(db, sql: """
        SELECT window_start, window_end, distance_metres FROM activity_record
        WHERE user_id = ? AND activity_type = ? AND source = 'health'
        """, arguments: [user.rawValue, kind.rawValue]).map { (start: $0["window_start"] as Double, end: $0["window_end"] as Double,
                                                               metres: $0["distance_metres"] as Double?) }
    let rows = try Row.fetchAll(db, sql: """
        SELECT outing_id, kind, started_at, ended_at, duration_seconds, distance_metres FROM diary_outing outing
        WHERE user_id = ? AND kind IN (\(kinds.map { _ in "?" }.joined(separator: ", "))) AND distance_metres > 0 AND duration_seconds > 0
          AND NOT EXISTS (SELECT 1 FROM activity_record record
                          WHERE record.user_id = outing.user_id
                            AND record.record_id = '\(ActivityAwards.healthRecordID(workoutUUID: ""))' || LOWER(outing.outing_id))
          AND NOT EXISTS (SELECT 1 FROM workout_log award
                          WHERE award.user_id = outing.user_id AND award.deleted_at IS NOT NULL
                            AND award.workout_id = '\(DerivedAwardConstants.awardIDPrefix)' || outing.outing_id)
        ORDER BY recorded_at, outing_id
        """, arguments: StatementArguments([user.rawValue] + kinds.map(\.rawValue)))
    var kept: [(start: Double, end: Double, metres: Double?)] = recorded
    return rows.compactMap { row in
        let start: Double = row["started_at"], end: Double = row["ended_at"], metres: Double = row["distance_metres"]
        func isSame(_ other: (start: Double, end: Double, metres: Double?)) -> Bool {
            abs(other.start - start) <= sameOutingSeconds && abs(other.end - end) <= sameOutingSeconds && distancesAgree(other.metres, metres)
        }
        // A workout app's own times are never the watch's, so a set is the same
        // run when it is as long and falls in the same hour or so.
        let isSet = known.contains { $0.startedAt < end && $0.endedAt > start && distancesAgree($0.metres, metres) }
        guard !isSet, !kept.contains(where: isSame) else { return nil }
        // Two devices may both have sent it.
        kept.append((start, end, metres))
        let id = "outing-\(row["outing_id"] as String)", active: Double = row["duration_seconds"]
        return PastEffort(id: id, workoutID: id, recordID: nil, title: ActivityDisplayCopy.title(for: kind), startedAt: start, endedAt: end,
                          activeSeconds: active, raceSeconds: max(active, end - start), metres: metres, hasTrack: false,
                          isIndoor: (row["kind"] as String) == DiaryOutingKind.indoorCycling.rawValue, isDeleted: false)
    }
}
