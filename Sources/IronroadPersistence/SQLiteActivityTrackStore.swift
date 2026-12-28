import Foundation
import GRDB
import IronroadCore
import IronroadServer

/// `in-train-track`: how far a run had gone at every ten seconds. What the run
/// is worth is in `activity`, and nothing here touches it.
public struct SQLiteActivityTrackStore: ActivityTrackStore {
    private let database: IronroadDatabase

    public init(database: IronroadDatabase) {
        self.database = database
    }

    public func save(_ submission: ActivityTrackSubmission, body: Data, receivedAt: Date, for user: UserID) async throws
        -> ActivityTrackSaving {
        let digest = SHA256.hexDigest(Array(body))
        let metres = String(decoding: try JSONEncoder().encode(submission.metres), as: UTF8.self)
        return try await database.writer.write { db in
            // Apple Health's own copy may have come first. The run was then
            // answered as a repeat and its ID was never stored.
            func isStored(_ id: String) throws -> Bool {
                try Bool.fetchOne(db, sql: "SELECT EXISTS (SELECT 1 FROM activity_record WHERE user_id = ? AND record_id = ?)",
                                  arguments: [user.rawValue, id]) ?? false
            }
            let found = try isStored(submission.recordID) ? submission.recordID : sameOuting(
                activity: submission.activity, start: submission.startedAt, end: submission.endedAt,
                distanceMetres: submission.distanceMetres, for: user, in: db)
            guard let recordID = found else { return .noSuchRun }
            let record = try readActivityRecord(recordID: recordID, in: db, for: user)
            guard record.activity == submission.activity else { return .noSuchRun }
            if let kept = try String.fetchOne(db, sql: "SELECT body_sha256 FROM activity_track WHERE user_id = ? AND record_id = ?",
                                              arguments: [user.rawValue, recordID]) {
                return kept == digest ? .duplicate : .conflict
            }
            guard distancesAgree(record.distanceMetres, submission.distanceMetres) else { return .distanceDisagrees }
            try db.execute(sql: """
                INSERT INTO activity_track (user_id, record_id, run_id, activity_type, started_at, active_seconds, race_seconds,
                    distance_metres, is_indoor, distance_source, step_seconds, metres_json, body_sha256, received_at)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """, arguments: [user.rawValue, recordID, submission.runID, submission.activity.rawValue,
                                 submission.startedAt.timeIntervalSince1970, submission.activeSeconds, submission.raceSeconds,
                                 submission.distanceMetres,
                                 submission.isIndoor, submission.distanceSource.rawValue, submission.stepSeconds, metres, digest,
                                 receivedAt.timeIntervalSince1970])
            return .recorded
        }
    }

    public func track(recordID: String, for user: UserID) async throws -> ActivityTrackPayload? {
        try await database.writer.read { db in
            try Row.fetchOne(db, sql: """
                SELECT track.active_seconds, track.race_seconds, track.distance_metres, track.step_seconds, track.metres_json
                FROM activity_track track
                JOIN activity_record record ON record.user_id = track.user_id AND record.record_id = track.record_id
                WHERE track.user_id = ? AND track.record_id = ? AND NOT \(activityIsDeletedSQL("record"))
                """, arguments: [user.rawValue, recordID]).map { row in
                ActivityTrackPayload(
                    activeSeconds: row["active_seconds"], raceSeconds: row["race_seconds"],
                    distanceMetres: row["distance_metres"], stepSeconds: row["step_seconds"],
                    metres: try JSONDecoder().decode([Double].self, from: Data((row["metres_json"] as String).utf8)))
            }
        }
    }

    public func history(kind: ActivityType, limit: Int, before: String?, for user: UserID) async throws -> RunHistoryPayload? {
        try await database.writer.read { db in
            var arguments: StatementArguments = [user.rawValue, kind.rawValue]
            if let before {
                // One deleted since the last page still marks the place.
                guard let start = try Double.fetchOne(db, sql: """
                    SELECT paying.window_start FROM activity
                    JOIN activity_record paying ON paying.user_id = activity.user_id AND paying.record_id = activity.scored_record_id
                    WHERE activity.user_id = ? AND activity.activity_id = ?
                    """, arguments: [user.rawValue, before]) else { return nil }
                arguments += [start, before]
            }
            arguments += [limit + 1]
            // One row for each activity, by the record that pays it. The track may
            // be another's: Ironroad's own run, answered "Same" to a copy that
            // came first and still pays.
            let rows = try Row.fetchAll(db, sql: """
                SELECT activity.activity_id, activity.scored_record_id, entry.title,
                       paying.window_start, paying.active_seconds, paying.distance_metres,
                       -- Start to end, pauses and all. Hevy says only how long an
                       -- exercise took, so Health's copy of it is asked first.
                       MAX(paying.active_seconds, COALESCE(
                           CASE WHEN paying.source = 'health' THEN paying.window_end - paying.window_start END,
                           (SELECT MIN(health.window_end - health.window_start) FROM activity_record health
                            WHERE health.user_id = activity.user_id AND health.activity_id = activity.activity_id
                              AND health.source = 'health' AND health.link_state <> 'pending'), 0)) AS race_seconds,
                       COALESCE(
                           (SELECT record_id FROM activity_track track
                            WHERE track.user_id = activity.user_id AND track.record_id = activity.scored_record_id
                              AND track.metres_json <> '[]'),
                           (SELECT MIN(track.record_id) FROM activity_track track
                            JOIN activity_record own ON own.user_id = track.user_id AND own.record_id = track.record_id
                            WHERE track.user_id = activity.user_id AND own.activity_id = activity.activity_id
                              AND own.link_state <> 'pending' AND track.metres_json <> '[]')) AS tracked_record_id
                FROM activity
                JOIN activity_record paying ON paying.user_id = activity.user_id AND paying.record_id = activity.scored_record_id
                JOIN workout_log entry ON entry.user_id = activity.user_id AND entry.workout_id = activity.activity_id
                WHERE activity.user_id = ? AND activity.activity_type = ? AND entry.deleted_at IS NULL
                  AND paying.active_seconds > 0 AND paying.distance_metres > 0
                  \(before == nil ? "" : "AND (paying.window_start, activity.activity_id) < (?, ?)")
                ORDER BY paying.window_start DESC, activity.activity_id DESC LIMIT ?
                """, arguments: arguments)
            let items = try rows.prefix(limit).map { row in
                let id: String = row["activity_id"], tracked: String? = row["tracked_record_id"]
                return RunHistoryItem(
                    id: id, recordID: tracked ?? row["scored_record_id"], title: row["title"] ?? ActivityDisplayCopy.title(for: kind),
                    startedAt: Date(timeIntervalSince1970: row["window_start"]), activeSeconds: row["active_seconds"],
                    raceSeconds: row["race_seconds"], distanceMetres: row["distance_metres"], hasTrack: tracked != nil,
                    source: try logBadge(ofEntry: id, in: db, for: user).rawValue)
            }
            return RunHistoryPayload(items: items, next: rows.count > limit ? items.last?.id : nil)
        }
    }
}

/// The app an entry in the Log was made in. A run Ironroad recorded reaches the
/// server through Apple Health, so its ID says Health, and only its track says
/// it was made here.
func logBadge(ofEntry entryID: String, in db: Database, for user: UserID) throws -> LogBadge {
    guard ActivityAwards.isActivityAwardID(entryID), try Bool.fetchOne(db, sql: """
        SELECT EXISTS (
            SELECT 1 FROM activity_track track
            JOIN activity_record record ON record.user_id = track.user_id AND record.record_id = track.record_id
            WHERE track.user_id = ? AND record.activity_id = ? AND record.link_state <> 'pending')
        """, arguments: [user.rawValue, entryID]) == true else { return LogBadge(entryID: entryID) }
    return .ironroad
}

/// How far and when, never where, and no heart rate.
func migrateActivityTracks(in db: Database) throws {
    try db.execute(sql: """
        CREATE TABLE activity_track (
            user_id TEXT NOT NULL REFERENCES account(user_id),
            record_id TEXT NOT NULL,
            run_id TEXT NOT NULL,
            activity_type TEXT NOT NULL,
            started_at DOUBLE NOT NULL,
            active_seconds DOUBLE NOT NULL,
            race_seconds DOUBLE NOT NULL,
            distance_metres DOUBLE NOT NULL,
            is_indoor INTEGER NOT NULL,
            distance_source TEXT NOT NULL,
            step_seconds INTEGER NOT NULL,
            metres_json TEXT NOT NULL,
            body_sha256 TEXT NOT NULL,
            received_at DOUBLE NOT NULL,
            PRIMARY KEY (user_id, record_id)
        )
        """)
}
