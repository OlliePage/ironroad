import Foundation
import GRDB
import HevyKit
import IronroadCore

/// One outing, or one set of a workout, that can be raced or hold a medal. It
/// may come from three places: the activities the server pays, the running,
/// rowing and riding sets of a workout, and Apple Health's older outings.
struct PastEffort {
    let id: String
    /// Its own entry in the Log, or the workout it is a set of. An older outing is in no Log.
    let workoutID: String
    /// Where the Log shows it: an outing Hevy has as well is inside Hevy's
    /// workout, also while "Same activity?" waits.
    let entryID: String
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
    /// Who won its race, where an app has said.
    var wonBy: RaceWinner?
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

/// The speed a player usually keeps at one kind, in metres a second, and at no
/// other: a treadmill says nothing of the road. The last ten's whole distance over
/// their whole time, as the app has it (`GhostChoices.usual`), and one alone
/// will do, as on the exercise's own page. Nil before the first.
func readUsualSpeed(of kind: WorkoutRecordingKind, in db: Database, for user: UserID) throws -> Double? {
    let last = try readPastEfforts(kind.activity, in: db, for: user)
        .filter { !$0.isDeleted && $0.isIndoor == kind.isIndoor }.prefix(GhostChoices.usualRuns)
    let seconds = last.reduce(0) { $0 + $1.raceSeconds }
    return seconds > 0 ? last.reduce(0) { $0 + $1.metres } / seconds : nil
}

private func readActivityOutings(_ kind: ActivityType, in db: Database, for user: UserID) throws -> [(effort: PastEffort, isMadeOfSets: Bool)] {
    // Each device's and app's record of an activity, read once and not once
    // for each activity: the Log asks for all of them every time it is opened.
    let records = try Dictionary(grouping: Row.fetchAll(db, sql: """
        SELECT own.activity_id, own.record_id, own.source, own.window_end - own.window_start AS elapsed, own.link_state = 'pending' AS is_pending,
               parent.workout_id AS parent_id, track.metres_json <> '[]' AS has_points, exercise.template_id, own.distance_metres,
               track.is_indoor, track.won_by, track.received_at, track.distance_metres AS track_metres, outing.kind AS outing_kind, outing.distance_metres AS outing_metres,
               -- As it was logged. Several are not one ride.
               (SELECT CASE COUNT(*) WHEN 1 THEN MAX(logged.distance_metres) END FROM workout_set logged
                WHERE logged.user_id = exercise.user_id AND logged.workout_id = exercise.workout_id AND logged.exercise_index = exercise.exercise_index
                  AND LOWER(logged.set_type) IN ('normal', 'failure', 'dropset')) AS set_metres
        FROM activity_record own
        JOIN activity ON activity.user_id = own.user_id AND activity.activity_id = own.activity_id
        LEFT JOIN activity_track track ON track.user_id = own.user_id AND track.record_id = own.record_id
        LEFT JOIN workout_log parent ON own.source = 'hevy' AND parent.user_id = own.user_id AND parent.workout_id = own.source_workout_id
            AND parent.deleted_at IS NULL
        LEFT JOIN workout_exercise exercise ON own.source = 'hevy' AND exercise.user_id = own.user_id
            AND exercise.workout_id = own.source_workout_id AND own.record_id = 'hevy-' || exercise.workout_id || '-' || exercise.exercise_index
        LEFT JOIN diary_outing outing ON own.source = 'health' AND outing.user_id = own.user_id
            AND outing.outing_id IN (own.source_workout_id, UPPER(own.source_workout_id))
        WHERE own.user_id = ? AND activity.activity_type = ?
        """, arguments: [user.rawValue, kind.rawValue]), by: { $0["activity_id"] as String })
    // One row for each activity, by the record that pays it.
    return try Row.fetchAll(db, sql: """
        SELECT activity.activity_id, activity.scored_record_id, entry.title, entry.deleted_at, paying.source,
               paying.window_start, paying.window_end, paying.active_seconds, paying.distance_metres
        FROM activity
        JOIN activity_record paying ON paying.user_id = activity.user_id AND paying.record_id = activity.scored_record_id
        JOIN workout_log entry ON entry.user_id = activity.user_id AND entry.workout_id = activity.activity_id
        WHERE activity.user_id = ? AND activity.activity_type = ? AND paying.active_seconds > 0
        """, arguments: [user.rawValue, kind.rawValue]).compactMap { row -> (effort: PastEffort, isMadeOfSets: Bool)? in
        let id: String = row["activity_id"], scored: String = row["scored_record_id"], active: Double = row["active_seconds"]
        let start: Double = row["window_start"], end: Double = row["window_end"]
        let all = records[id] ?? [], own = all.filter { !($0["is_pending"] as Bool) }
        // The track may be another's: Ironroad's own run, answered "Same" to a
        // copy that came first and still pays.
        let points = own.filter { ($0["has_points"] as Bool?) == true }.map { $0["record_id"] as String }
        let tracked = points.contains(scored) ? scored : points.min()
        // One run is one race. Where two devices recorded it, whoever told of it first is believed.
        func told(_ record: Row) -> (Double, String) { (record["received_at"], record["record_id"]) }
        let winner = own.filter { ($0["won_by"] as String?) != nil }.min { told($0) < told($1) }
        let paid: Double = row["distance_metres"] ?? 0
        guard let metres = paid > 0 ? paid : unpaidMetres(own, kind) else { return nil }
        // Start to end, pauses and all. Hevy says only how long an exercise
        // took, so Health's copy of it is asked first.
        let health = own.filter { $0["source"] == "health" }.map { $0["elapsed"] as Double }
        let elapsed = row["source"] == "health" ? end - start : health.min() ?? 0
        return (PastEffort(id: id, workoutID: id, entryID: all.compactMap { $0["parent_id"] as String? }.min() ?? id, recordID: tracked ?? scored,
                           title: row["title"] ?? ActivityDisplayCopy.title(for: kind), startedAt: start,
                           endedAt: end, activeSeconds: active, raceSeconds: max(active, elapsed),
                           metres: metres, hasTrack: tracked != nil, isIndoor: wasIndoors(own, kind), isDeleted: row["deleted_at"] != nil,
                           wonBy: winner.flatMap { RaceWinner(rawValue: $0["won_by"] as String) }),
                health.isEmpty)
    }
}

/// How far it went, where it was not paid by that. An indoor ride is paid by its
/// watts, so its distance is dropped before it is sent to be paid and is only
/// with its track, its outing or Hevy's own set.
private func unpaidMetres(_ records: [Row], _ kind: ActivityType) -> Double? {
    func metres(_ column: String) -> Double? { records.compactMap { $0[column] as Double? }.first { $0 > 0 } }
    return metres("track_metres") ?? (kind == .cycling ? metres("outing_metres") ?? metres("set_metres") : nil)
}

/// Its track says where it was. Without one, only Health's word for a ride and
/// Hevy's own exercises do.
private func wasIndoors(_ records: [Row], _ kind: ActivityType) -> Bool {
    records.compactMap { $0["is_indoor"] as Bool? }.first ?? records.contains { record in
        if (record["outing_kind"] as String?) == DiaryOutingKind.indoorCycling.rawValue { return true }
        if let template = record["template_id"] as String?, WorkoutRecordingKind(templateID: template)?.isIndoor == true { return true }
        // Until 22 December 2026 the app called every ride "cycling", and an
        // outdoor one that has a distance was always sent with it.
        let sent: Double = record["outing_metres"] ?? 0, paid: Double = record["distance_metres"] ?? 0
        return kind == .cycling && sent > 0 && paid == 0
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
        let isIndoor = WorkoutRecordingKind(templateID: row["template_id"])?.isIndoor == true
        // A sprint of 400 m is part of a workout, and nobody's last run.
        if let medals = MedalKind(kind, isIndoor: isIndoor), medals.distance(of: metres) == nil { return nil }
        return PastEffort(id: "set-\(workoutID)-\(exercise)-\(set)", workoutID: workoutID, entryID: workoutID, recordID: nil, title: row["title"],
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
        SELECT window_start, window_end FROM activity_record WHERE user_id = ? AND activity_type = ? AND source = 'health'
        """, arguments: [user.rawValue, kind.rawValue]).map { (start: $0["window_start"] as Double, end: $0["window_end"] as Double) }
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
    var kept: [PastEffort] = []
    for row in rows {
        let start: Double = row["started_at"], end: Double = row["ended_at"], metres: Double = row["distance_metres"]
        /// Nobody runs twice at once, however far each device says it was.
        func isSame(_ other: (start: Double, end: Double)) -> Bool {
            abs(other.start - start) <= sameOutingSeconds && abs(other.end - end) <= sameOutingSeconds
        }
        // A workout app's own times are never the watch's, so a set is the same
        // run when it is as long and falls in the same hour or so.
        let isSet = known.contains { $0.startedAt < end && $0.endedAt > start && distancesAgree($0.metres, metres) }
        guard !isSet, !recorded.contains(where: isSame) else { continue }
        // Two devices may both have sent it, and the first stands. One with another
        // distance is a correction, typed into Health again.
        if let copy = kept.firstIndex(where: { isSame(($0.startedAt, $0.endedAt)) }) {
            guard !distancesAgree(kept[copy].metres, metres) else { continue }
            kept.remove(at: copy)
        }
        let id = "outing-\(row["outing_id"] as String)", active: Double = row["duration_seconds"]
        kept.append(PastEffort(id: id, workoutID: id, entryID: id, recordID: nil, title: ActivityDisplayCopy.title(for: kind), startedAt: start,
                               endedAt: end, activeSeconds: active, raceSeconds: max(active, end - start), metres: metres, hasTrack: false,
                               isIndoor: (row["kind"] as String) == DiaryOutingKind.indoorCycling.rawValue,
                               isDeleted: false))
    }
    return kept
}
