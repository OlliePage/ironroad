import Foundation
import GRDB
import IronroadCore
import IronroadServer

/// A server-side race decision only. None of these values conveys ownership of an item.
enum RowRivalOutcome: String, Sendable {
    case won, notWon, uncertain
}

/// One immutable selection per recorder UUID, one decision per canonical activity.
/// Only the authenticated meeting transaction can enrol a row. An upload can
/// complete a meeting but cannot supply the ghost, pace, winner or an item.
enum SQLiteRowRivalLedger {
    static func migrate(in db: Database) throws {
        try db.execute(sql: """
            CREATE TABLE row_rival_outcome (
                user_id TEXT NOT NULL,
                run_id TEXT NOT NULL,
                ghost_id TEXT NOT NULL,
                ghost_run_id TEXT NOT NULL,
                line DOUBLE NOT NULL,
                factor DOUBLE NOT NULL,
                met_at DOUBLE NOT NULL,
                activity_id TEXT,
                outcome TEXT CHECK (outcome IN ('won', 'notWon', 'uncertain')),
                PRIMARY KEY (user_id, run_id),
                UNIQUE (user_id, activity_id),
                CHECK ((activity_id IS NULL) = (outcome IS NULL))
            )
            """)
    }

    /// Call only in the transaction that accepted the server's rival visit.
    /// The factor is the server's frozen difficulty draw, never a request field.
    static func bind(in db: Database, for user: UserID, runID: UUID, ghostID: String,
                     line: Double, factor: Double, at now: Date) throws -> Bool {
        let run = runID.uuidString.lowercased()
        guard (500...LoggedWorkoutLimits.metres).contains(line), (0.89...1.18).contains(factor),
              now.timeIntervalSince1970.isFinite else { return false }
        if let existing = try Row.fetchOne(db, sql: """
            SELECT ghost_id, line, factor FROM row_rival_outcome WHERE user_id = ? AND run_id = ?
            """, arguments: [user.rawValue, run]) {
            return existing["ghost_id"] == ghostID && existing["line"] == line && existing["factor"] == factor
        }
        let candidates = try SQLiteActivityTrackStore.recordings(in: db, runID: nil, ghostID: ghostID, for: user)
        guard candidates.count == 1, let prior = candidates.first,
              let ghost = SQLiteActivityTrackStore.measuredRow(prior)?.track,
              UUID(uuidString: ghost.runID) != runID, ghost.endedAt <= now,
              (prior["received_at"] as Double) <= now.timeIntervalSince1970,
              (0.9...1.1).contains(ghost.distanceMetres / line),
              PaceUnit.per500Metres.range.contains(ghost.raceSeconds / ghost.distanceMetres * 1_000),
              try Bool.fetchOne(db, sql: """
                  SELECT EXISTS (SELECT 1 FROM activity_track WHERE user_id = ? AND run_id = ? COLLATE NOCASE)
                  """, arguments: [user.rawValue, run]) == false else { return false }
        try db.execute(sql: """
            INSERT INTO row_rival_outcome (user_id, run_id, ghost_id, ghost_run_id, line, factor, met_at)
            VALUES (?, ?, ?, ?, ?, ?, ?)
            """, arguments: [user.rawValue, run, ghostID, ghost.runID, line, factor, now.timeIntervalSince1970])
        return true
    }

    /// A retry can only recover the original selection, never upgrade an ordinary visit.
    static func retry(in db: Database, for user: UserID, request: RivalMeetingRequest) throws -> RivalRowMeeting? {
        guard let row = try Row.fetchOne(db, sql: """
            SELECT * FROM row_rival_outcome WHERE user_id = ? AND run_id = ? AND meeting_id IS NOT NULL
            """, arguments: [user.rawValue, request.workoutID.uuidString.lowercased()]) else {
            guard request.rowGhostID == nil else { throw RivalError.stale }
            return nil
        }
        guard let id = UUID(uuidString: row["meeting_id"]), let speed: Double = row["ghost_speed"],
              request.rowGhostID == (row["ghost_id"] as String), request.rowMetres == (row["line"] as Double)
        else { throw RivalError.stale }
        return RivalRowMeeting(runID: request.workoutID, ghostID: row["ghost_id"], line: row["line"],
                               factor: row["factor"], ghostSpeed: speed, meetingID: id)
    }

    /// Called after the quota check, inside the same write as the player's visit.
    static func enrol(in db: Database, for user: UserID, runID: UUID, ghostID: String,
                      line: Double, difficulty: RivalDifficulty, at now: Date) throws -> RivalRowMeeting {
        let run = runID.uuidString.lowercased()
        let centre = difficulty == .easy ? 0.97 : difficulty == .normal ? 1.03 : 1.09
        let factor = centre + Double.random(in: -0.08...0.08)
        guard try Bool.fetchOne(db, sql: """
                SELECT EXISTS (SELECT 1 FROM row_rival_outcome WHERE user_id = ? AND run_id = ?)
                """, arguments: [user.rawValue, run]) == false,
              try bind(in: db, for: user, runID: runID, ghostID: ghostID, line: line, factor: factor, at: now),
              let prior = try SQLiteActivityTrackStore.recordings(in: db, runID: nil, ghostID: ghostID, for: user).first,
              let ghost = SQLiteActivityTrackStore.measuredRow(prior)?.track else { throw RivalError.unavailable }
        let speed = ghost.distanceMetres / ghost.raceSeconds
        let id = UUID()
        let candidate = try SQLiteRowRivalDrop.candidate(in: db, for: user)
        try db.execute(sql: """
            UPDATE row_rival_outcome SET meeting_id = ?, ghost_speed = ?, drop_candidate = ?
            WHERE user_id = ? AND run_id = ? AND meeting_id IS NULL AND outcome IS NULL
            """, arguments: [id.uuidString, speed, candidate, user.rawValue, run])
        guard db.changesCount == 1 else { throw RivalError.stale }
        return RivalRowMeeting(runID: runID, ghostID: ghostID, line: line, factor: factor, ghostSpeed: speed, meetingID: id)
    }

    /// In the track write transaction. Duplicate track uploads never call this.
    static func settle(in db: Database, for user: UserID, runID: UUID, at now: Date, meetingID: UUID? = nil) throws {
        let run = runID.uuidString.lowercased()
        guard let meeting = try Row.fetchOne(db, sql: """
            SELECT * FROM row_rival_outcome WHERE user_id = ? AND run_id = ? AND outcome IS NULL
            """, arguments: [user.rawValue, run]),
              let pair = try SQLiteActivityTrackStore.pair(in: db, runID: runID, ghostID: meeting["ghost_id"], for: user),
              pair.ghost.track.runID == (meeting["ghost_run_id"] as String),
              (meeting["ghost_speed"] as Double?).map({ $0 == pair.ghost.track.distanceMetres / pair.ghost.track.raceSeconds }) ?? true,
              let line = pair.row.track.target.metres, line == (meeting["line"] as Double),
              pair.row.track.endedAt <= now.addingTimeInterval(sameOutingSeconds),
              let result = pair.outcome(line: line, factor: meeting["factor"], metAt: meeting["met_at"])
        else { return }
        try db.execute(sql: """
            UPDATE row_rival_outcome SET activity_id = ?, outcome = ?
            WHERE user_id = ? AND run_id = ? AND outcome IS NULL
              AND NOT EXISTS (SELECT 1 FROM row_rival_outcome WHERE user_id = ? AND activity_id = ?)
            """, arguments: [pair.row.activityID, result.rawValue, user.rawValue, run, user.rawValue, pair.row.activityID])
        guard db.changesCount == 1, result != .uncertain, let meetingID,
              meetingID.uuidString == (meeting["meeting_id"] as String?) else { return }
        // The crossing test establishes the result, not an exact finish time.
        try saveRookResult(workoutID: pair.row.activityID, mode: "row", player: 0, rival: 0, won: result == .won,
                           at: now, in: db, for: user)
        guard result == .won else { return }
        try grantPlumKnot(workoutID: pair.row.activityID, at: now, in: db, for: user)
        guard let token: String = meeting["drop_candidate"],
              let item = try SQLiteRowRivalDrop.transfer(in: db, for: user, candidate: token, at: now) else { return }
        try db.execute(sql: """
            UPDATE row_rival_outcome SET drop_item = ?
            WHERE user_id = ? AND run_id = ? AND activity_id = ? AND outcome = 'won' AND drop_item IS NULL
            """, arguments: [item, user.rawValue, run, pair.row.activityID])
        guard db.changesCount == 1 else { throw RivalError.stale }
    }
}

extension SQLiteActivityTrackStore {
    /// Recheck ownership and deletion before using any previous decision.
    func rowRivalOutcome(runID: UUID, for user: UserID) async throws -> RowRivalOutcome? {
        try await database.writer.read { db in
            guard let entry = try Row.fetchOne(db, sql: """
                SELECT * FROM row_rival_outcome WHERE user_id = ? AND run_id = ? AND outcome IS NOT NULL
                """, arguments: [user.rawValue, runID.uuidString.lowercased()]),
                  let pair = try Self.pair(in: db, runID: runID, ghostID: entry["ghost_id"], for: user),
                  pair.row.activityID == (entry["activity_id"] as String),
                  pair.ghost.track.runID == (entry["ghost_run_id"] as String) else { return nil }
            return RowRivalOutcome(rawValue: entry["outcome"])
        }
    }
}

extension SQLiteRowRivalEvidence {
    /// Use the first sample at or beyond each mark, including the last partial
    /// interval. The machine can cross anywhere between consecutive readings.
    /// An early pause can only reduce the active time at halfway. A late one
    /// still counts against the player. Work out both extremes before deciding.
    func outcome(line: Double, factor: Double, metAt: Double) -> RowRivalOutcome? {
        let track = row.track
        guard line.isFinite, line >= 500, factor > 0, factor.isFinite,
              track.distanceMetres >= line, track.raceSeconds.isFinite,
              Double(track.metres.count * track.stepSeconds) <= track.raceSeconds else { return nil }
        func crossing(_ mark: Double) -> ClosedRange<Double> {
            // Track points are rounded to a tenth. A string of samples sitting
            // exactly on the line can mean a pause just short of the mark.
            let before = track.metres.prefix { $0 < mark - 0.05 }.count
            let after = track.metres.firstIndex { $0 > mark + 0.05 }
            let lower = Double(before * track.stepSeconds)
            let upper = after.map { Double(($0 + 1) * track.stepSeconds) } ?? track.raceSeconds
            return lower...upper
        }
        let half = crossing(line / 2), finish = crossing(line)
        let visit = metAt - track.startedAt.timeIntervalSince1970
        guard visit >= -sameOutingSeconds, visit < half.lowerBound, half.upperBound < finish.lowerBound,
              track.activeSeconds <= track.raceSeconds else { return nil }
        let pauses = track.raceSeconds - track.activeSeconds
        let fastestActive = max(0, half.lowerBound - pauses)
        let slowestActive = min(half.upperBound, track.activeSeconds)
        let ghostHalf = (line / 2) * ghost.track.raceSeconds / ghost.track.distanceMetres
        // RowRival caps its speed by both the ghost and the active first half.
        let earliest = half.lowerBound + max(ghostHalf, fastestActive) / factor
        let latest = half.upperBound + max(ghostHalf, slowestActive) / factor
        if RowRivalResult(yourSeconds: finish.upperBound, rivalSeconds: earliest).youWon { return .won }
        // Moving the Knot requires the same clear margin for either side.
        if RowRivalResult(yourSeconds: latest, rivalSeconds: finish.lowerBound).youWon { return .notWon }
        return .uncertain
    }
}
