import Foundation
import GRDB
import IronroadCore

/// Two recorded rows, not a race result. The ten-second samples don't tell us
/// which ghost was selected, when Rook joined or the exact finish crossing.
struct SQLiteRowRivalEvidence: Equatable, Sendable {
    struct Effort: Equatable, Sendable {
        let activityID: String
        let track: ActivityTrackSubmission
    }

    let row: Effort
    let ghost: Effort
}

extension SQLiteActivityTrackStore {
    /// The recorder knows its own UUID. The ghost picker knows a history item's
    /// ID. Health can have supplied a third ID for either row before the track arrived.
    func rowRivalEvidence(runID: UUID, ghostID: String, for user: UserID) async throws -> SQLiteRowRivalEvidence? {
        try await database.writer.read { db in
            try Self.pair(in: db, runID: runID, ghostID: ghostID, for: user)
        }
    }

    static func recordings(in db: Database, runID: UUID?, ghostID: String, for user: UserID) throws -> [Row] {
        // Count all tracks before filtering. Two copies of an activity or
        // one UUID used twice must not let the caller choose the better one.
        try Row.fetchAll(db, sql: """
            WITH owned AS (
                SELECT t.record_id, t.run_id COLLATE NOCASE AS run_id, r.activity_id
                FROM activity_track t JOIN activity_record r ON r.user_id = t.user_id AND r.record_id = t.record_id
                WHERE t.user_id = ?
            )
            SELECT t.*, own.activity_id, r.window_start, r.window_end,
                   r.active_seconds AS recorded_seconds, r.distance_metres AS recorded_metres,
                   r.planned_seconds AS recorded_target
            FROM owned own
            JOIN activity_track t ON t.user_id = ? AND t.record_id = own.record_id
            JOIN activity_record r ON r.user_id = t.user_id AND r.record_id = t.record_id
            JOIN activity a ON a.user_id = r.user_id AND a.activity_id = r.activity_id
            JOIN workout_log log ON log.user_id = a.user_id AND log.workout_id = a.activity_id
            WHERE (own.run_id = ? OR own.activity_id = ?)
              AND (SELECT COUNT(*) FROM owned WHERE run_id = own.run_id) = 1
              AND (SELECT COUNT(*) FROM owned WHERE activity_id = own.activity_id) = 1
              AND log.deleted_at IS NULL AND r.link_state <> 'pending' AND r.window_is_exact = 1
              AND r.source = 'health' AND r.recorded_here = 1
              AND t.activity_type = ? AND a.activity_type = t.activity_type AND r.activity_type = t.activity_type
              AND t.is_indoor = 1 AND t.distance_source = 'machine'
            """, arguments: [user.rawValue, user.rawValue, runID?.uuidString.lowercased(), ghostID, ActivityType.rowing.rawValue])
    }

    static func pair(in db: Database, runID: UUID, ghostID: String, for user: UserID) throws -> SQLiteRowRivalEvidence? {
        let rows = try recordings(in: db, runID: runID, ghostID: ghostID, for: user)
        guard rows.count == 2,
              let current = rows.first(where: { ($0["activity_id"] as String) != ghostID }),
              let previous = rows.first(where: { ($0["activity_id"] as String) == ghostID }),
              let row = Self.measuredRow(current), let ghost = Self.measuredRow(previous),
              let line = row.track.target.metres, (500...LoggedWorkoutLimits.metres).contains(line),
              (current["recorded_target"] as Double?) == nil, row.track.distanceMetres >= line,
              ghost.track.endedAt <= row.track.startedAt,
              (previous["window_end"] as Double) <= (current["window_start"] as Double),
              (0.9...1.1).contains(ghost.track.distanceMetres / line),
              PaceUnit.per500Metres.range.contains(ghost.track.raceSeconds / ghost.track.distanceMetres * 1_000)
        else { return nil }
        return SQLiteRowRivalEvidence(row: row, ghost: ghost)
    }

    /// Track upload tolerates approximate distances and even empty tracks.
    /// For this lookup require the same recording and every full ten-second interval.
    static func measuredRow(_ row: Row) -> SQLiteRowRivalEvidence.Effort? {
        let id: String = row["run_id"], distance: Double = row["distance_metres"], active: Double = row["active_seconds"]
        let start = Date(timeIntervalSince1970: row["started_at"]), seconds: Double = row["race_seconds"]
        let end = start.addingTimeInterval(seconds), step: Int = row["step_seconds"]
        guard UUID(uuidString: id) != nil, distance.isFinite, distance > 0,
              let recorded: Double = row["recorded_metres"], abs(recorded - distance) <= 0.1,
              let paid: Double = row["recorded_seconds"], abs(paid - active) <= sameOutingSeconds,
              withinSameOutingSeconds(start, Date(timeIntervalSince1970: row["window_start"])),
              withinSameOutingSeconds(end, Date(timeIntervalSince1970: row["window_end"])),
              step == ActivityTrackSubmission.stepSeconds,
              let points = try? JSONDecoder().decode([Double].self, from: Data((row["metres_json"] as String).utf8)),
              Double(points.count) == (seconds / Double(step)).rounded(.down),
              let last = points.last, last > 0, last <= distance + 0.05,
              seconds != Double(points.count * step) || abs(last - distance) <= 0.05 else { return nil }
        var track = ActivityTrackSubmission(recordID: row["record_id"], runID: id, activity: .rowing, startedAt: start, endedAt: end,
                                            activeSeconds: active, distanceMetres: distance, isIndoor: true, distanceSource: .machine, metres: points)
        guard track.metres == points, track.validate() == nil else { return nil }
        let metres: Double? = row["planned_metres"], time: Double? = row["planned_seconds"]
        guard metres == nil || time == nil else { return nil }
        track.target = metres.map(WorkoutTarget.metres) ?? time.map(WorkoutTarget.seconds) ?? .none
        return .init(activityID: row["activity_id"], track: track)
    }
}
