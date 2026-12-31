import Foundation
import GRDB
import IronroadCore
import IronroadServer

/// `in-train-track`: how far a run had gone at every ten seconds. What the run
/// is worth is in `activity`, and nothing here touches it.
public struct SQLiteActivityTrackStore: ActivityTrackStore {
    let database: IronroadDatabase

    private let rowReturnsEnabled: Bool

    public init(database: IronroadDatabase, rowReturnsEnabled: Bool = false) {
        self.rowReturnsEnabled = rowReturnsEnabled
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
            guard distancesAgree(record.distanceMetres, submission.distanceMetres) else {
                // The app gives this track up, and it still says whose run it was.
                try noteRecordedHere(true, recordID: recordID, in: db, for: user)
                return .distanceDisagrees
            }
            try db.execute(sql: """
                INSERT INTO activity_track (user_id, record_id, run_id, activity_type, started_at, active_seconds, race_seconds,
                    distance_metres, is_indoor, distance_source, step_seconds, metres_json, body_sha256, received_at,
                    planned_metres, planned_seconds, won_by)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """, arguments: [user.rawValue, recordID, submission.runID, submission.activity.rawValue,
                                 submission.startedAt.timeIntervalSince1970, submission.activeSeconds, submission.raceSeconds,
                                 submission.distanceMetres,
                                 submission.isIndoor, submission.distanceSource.rawValue, submission.stepSeconds, metres, digest,
                                 receivedAt.timeIntervalSince1970, submission.target.metres, submission.target.seconds,
                                 submission.wonBy?.rawValue])
            if submission.activity == .rowing, submission.distanceSource == .machine,
               let id = UUID(uuidString: submission.runID) {
                try SQLiteRowRivalLedger.settle(in: db, for: user, runID: id, at: receivedAt,
                                               meetingID: rowReturnsEnabled ? submission.rowMeetingID : nil)
            }
            return .recorded
        }
    }

    public func keep(_ races: [RaceWinnersSubmission.Race], for user: UserID) async throws {
        try await database.writer.write { db in
            for race in races {
                // The list names a run by the record that pays it, which may be Health's own copy and not the one with the track.
                let tracks = try Row.fetchAll(db, sql: """
                    SELECT track.record_id, track.won_by FROM activity_record named
                    JOIN activity_record record ON record.user_id = named.user_id AND record.activity_id = named.activity_id
                    JOIN activity_track track ON track.user_id = record.user_id AND track.record_id = record.record_id
                    WHERE named.user_id = ? AND named.record_id = ? AND named.link_state <> 'pending' AND record.link_state <> 'pending'
                    ORDER BY track.received_at, track.record_id
                    """, arguments: [user.rawValue, race.recordID])
                // One run is one race, however many devices recorded it.
                guard let first = tracks.first, tracks.allSatisfy({ ($0["won_by"] as String?) == nil }) else { continue }
                try db.execute(sql: "UPDATE activity_track SET won_by = ? WHERE user_id = ? AND record_id = ?",
                               arguments: [race.wonBy.rawValue, user.rawValue, first["record_id"] as String])
            }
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

    public func stoppedShort(among entryIDs: [String], for user: UserID) async throws -> [String: StoppedShort] {
        let ids = entryIDs.filter(ActivityAwards.isActivityAwardID)
        guard !ids.isEmpty else { return [:] }
        return try await database.writer.read { db in
            // The first track of an entry says what it was, as in `recordedKind`.
            try Row.fetchAll(db, sql: """
                SELECT record.activity_id, track.activity_type, track.distance_metres, track.active_seconds, track.planned_metres, track.planned_seconds
                FROM activity_track track
                JOIN activity_record record ON record.user_id = track.user_id AND record.record_id = track.record_id
                WHERE track.user_id = ? AND record.link_state <> 'pending'
                  AND record.activity_id IN (\(ids.map { _ in "?" }.joined(separator: ", ")))
                ORDER BY track.received_at DESC, track.record_id DESC
                """, arguments: StatementArguments([user.rawValue] + ids)).reduce(into: [String: StoppedShort]()) { found, row in
                let metres: Double? = row["planned_metres"], seconds: Double? = row["planned_seconds"]
                found[row["activity_id"] as String] = ActivityType(rawValue: row["activity_type"]).flatMap { activity in
                    StoppedShort(activity, target: metres.map(WorkoutTarget.metres) ?? seconds.map(WorkoutTarget.seconds) ?? .none,
                                 metres: row["distance_metres"], activeSeconds: row["active_seconds"])
                }
            }
        }
    }

    public func history(kind: ActivityType, limit: Int, before: String?, for user: UserID) async throws -> RunHistoryPayload? {
        try await database.writer.read { db in
            let all = try readPastEfforts(kind, in: db, for: user)
            var efforts = all[...]
            if let before {
                // One deleted since the last page still marks the place.
                guard let place = efforts.firstIndex(where: { $0.id == before }) else { return nil }
                efforts = efforts[(place + 1)...]
            }
            let runs = efforts.lazy.filter { !$0.isDeleted }.prefix(limit + 1)
            let medals: [String: Medal] = medalHolders(kind, all).reduce(into: [:]) { $0[$1.effort.id] = $1.medal }
            let items = try runs.prefix(limit).map { run in
                RunHistoryItem(id: run.id, recordID: run.recordID,
                               title: try shownTitle(run.title, ofEntry: run.workoutID, in: db, for: user), startedAt: Date(timeIntervalSince1970: run.startedAt),
                               activeSeconds: run.activeSeconds, raceSeconds: run.raceSeconds, distanceMetres: run.metres, hasTrack: run.hasTrack,
                               // An older outing is Health's own, and in no Log to ask.
                               source: run.id.hasPrefix("outing-") ? LogBadge.health.rawValue
                                   : try logBadge(ofEntry: run.workoutID, in: db, for: user).rawValue,
                               workoutID: run.entryID, medal: medals[run.id],
                               distance: MedalKind(kind, isIndoor: run.isIndoor)?.distance(of: run.metres), isIndoor: run.isIndoor,
                               wonBy: run.wonBy)
            }
            return RunHistoryPayload(items: items, next: runs.count > limit ? items.last?.id : nil)
        }
    }
}

/// Ironroad sends outings through the Health route. Use the recording flag
/// even before the track arrives, and the track for older recordings.
func logBadge(ofEntry entryID: String, in db: Database, for user: UserID) throws -> LogBadge {
    guard ActivityAwards.isActivityAwardID(entryID), try Bool.fetchOne(db, sql: """
        SELECT EXISTS (
            SELECT 1 FROM activity_record record
            WHERE record.user_id = ? AND record.activity_id = ? AND record.link_state <> 'pending'
              AND (\(recordedHereSQL)) = 1)
        """, arguments: [user.rawValue, entryID]) == true else { return LogBadge(entryID: entryID) }
    return .ironroad
}

/// Which exercise an entry is, for one recorded here: only its track says where it was.
func recordedKind(ofEntry entryID: String, in db: Database, for user: UserID) throws -> WorkoutRecordingKind? {
    guard ActivityAwards.isActivityAwardID(entryID), let row = try Row.fetchOne(db, sql: """
        SELECT track.activity_type, track.is_indoor FROM activity_track track
        JOIN activity_record record ON record.user_id = track.user_id AND record.record_id = track.record_id
        WHERE track.user_id = ? AND record.activity_id = ? AND record.link_state <> 'pending'
        ORDER BY track.received_at, track.record_id LIMIT 1
        """, arguments: [user.rawValue, entryID]),
          let activity = ActivityType(rawValue: row["activity_type"]) else { return nil }
    return WorkoutRecordingKind(activity: activity, isIndoor: row["is_indoor"])
}

/// "Treadmill run", for a workout recorded here. Any other entry keeps `title`.
/// It is worked out when it is read, and what was saved stands.
func shownTitle(_ title: String, ofEntry entryID: String, in db: Database, for user: UserID) throws -> String {
    guard let kind = try recordedKind(ofEntry: entryID, in: db, for: user), title == ActivityDisplayCopy.title(for: kind.activity) else { return title }
    return kind.name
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
