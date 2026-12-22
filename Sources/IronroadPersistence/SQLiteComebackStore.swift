import Foundation
import GRDB
import IronroadCore
import IronroadServer

/// The comeback bonus's switch. What each session earned is stamped once,
/// when it is first scored, so changing the switch never reprices history.
public struct SQLiteComebackStore: Sendable {
    let database: IronroadDatabase
    public init(database: IronroadDatabase) { self.database = database }

    public func configure(enabled: Bool, at date: Date) async throws {
        try await database.writer.write { db in
            try db.execute(sql: """
                INSERT INTO comeback_state (id, enabled, activated_at) VALUES (1, ?, ?)
                ON CONFLICT(id) DO UPDATE SET enabled = excluded.enabled,
                activated_at = COALESCE(comeback_state.activated_at, excluded.activated_at)
                """, arguments: [enabled, enabled ? date.timeIntervalSince1970 : nil])
        }
    }
}

func migrateComebackSource(in db: Database) throws {
    try db.execute(sql: """
        CREATE TABLE comeback_state (id INTEGER PRIMARY KEY CHECK(id = 1), enabled INTEGER NOT NULL,
            activated_at DOUBLE);
        CREATE TABLE comeback_source (user_id TEXT NOT NULL, source_id TEXT NOT NULL, previous_ended_at DOUBLE,
            started_at DOUBLE, factor DOUBLE NOT NULL DEFAULT 1 CHECK(factor IN (1, 2)), PRIMARY KEY(user_id, source_id),
            CHECK(factor = 1 OR (previous_ended_at IS NOT NULL AND started_at IS NOT NULL)));
        INSERT INTO comeback_source(user_id, source_id) SELECT user_id, workout_id FROM workout_log;
        INSERT INTO comeback_source(user_id, source_id)
            SELECT user_id, 'activity-record:' || record_id FROM activity_record;
        CREATE TRIGGER comeback_source_no_update BEFORE UPDATE ON comeback_source
            BEGIN SELECT RAISE(ABORT, 'Comeback source stamp is immutable'); END;
        """)
}

// MARK: Stamping

/// Stamps a gym workout and everything that is the same session as it, in the
/// transaction that first scores it. Called once its cardio rows have found
/// their activities, because a row that joined a Watch recording scored
/// earlier shares that recording's stamp: the gap was judged, and perhaps
/// paid, there. Every other row takes the workout's.
func stampComebackWorkout(workoutID: String, startedAt: Date?, occurredAt: Date, in db: Database, for user: UserID) throws {
    guard try db.tableExists("comeback_source") else { return }
    let rows = try Row.fetchAll(db, sql: """
        SELECT record_id, activity_id, link_state FROM activity_record
        WHERE user_id = ? AND source = 'hevy' AND source_workout_id = ?
        """, arguments: [user.rawValue, workoutID])
    func activities(_ state: ActivityLinkState) -> [String] {
        rows.filter { $0["link_state"] == state.rawValue }.map { $0["activity_id"] }
    }
    let founded = activities(.founding)
    let shared = try activities(.linked).compactMap { try readComebackStamp(sourceID: $0, in: db, for: user) }
    let stamp = try shared.max { $0.factor < $1.factor }
        ?? decideComeback(start: startedAt, occurredAt: occurredAt, ownIDs: Set(founded + [workoutID]), in: db, for: user)
    try insertComebackStamp(stamp, sourceID: workoutID, in: db, for: user)
    for id in founded + rows.map({ comebackRecordID($0["record_id"]) }) {
        try copyComebackStamp(from: workoutID, to: id, in: db, for: user)
    }
}

/// Stamps an activity as its first record founds it. A gym workout's row is
/// not a session of its own, so it takes its workout's stamp: from here when
/// the workout is long since scored, and from `stampComebackWorkout` when
/// this is that first scoring.
func stampComebackActivity(_ activityID: String, foundedBy record: ActivityRecord, in db: Database, for user: UserID) throws {
    guard try db.tableExists("comeback_source") else { return }
    if record.source == .hevy {
        return try copyComebackStamp(from: record.sourceWorkoutID, to: activityID, in: db, for: user)
    }
    let stamp = try decideComeback(start: record.windowStart, occurredAt: record.occurredAt, in: db, for: user)
    try insertComebackStamp(stamp, sourceID: activityID, in: db, for: user)
}

/// Stamps one source's record, for the activity it may later found alone. A
/// Watch recording still waiting for an answer sits inside a gym workout
/// that is already scored, so it has no gap of its own.
func stampComebackRecord(_ record: ActivityRecord, activityID: String, linkState: ActivityLinkState,
                         in db: Database, for user: UserID) throws {
    guard try db.tableExists("comeback_source") else { return }
    let recordID = comebackRecordID(record.recordID)
    if record.source == .hevy {
        try copyComebackStamp(from: record.sourceWorkoutID, to: recordID, in: db, for: user)
    } else if linkState == .pending {
        try insertComebackStamp(.neutral, sourceID: recordID, in: db, for: user)
    } else {
        try copyComebackStamp(from: activityID, to: recordID, in: db, for: user)
    }
}

/// Gives `destination` the stamp `source` has. A source with none is left
/// for whoever stamps it; today's switch is never consulted.
func copyComebackStamp(from source: String, to destination: String, in db: Database, for user: UserID) throws {
    guard let stamp = try readComebackStamp(sourceID: source, in: db, for: user) else { return }
    try insertComebackStamp(stamp, sourceID: destination, in: db, for: user)
}

func comebackRecordID(_ recordID: String) -> String { "activity-record:" + recordID }

// MARK: Reading

/// The comeback a session was stamped with, or nil when it had none.
func readComeback(sourceID: String, in db: Database, for user: UserID) throws -> Comeback? {
    guard let stamp = try readComebackStamp(sourceID: sourceID, in: db, for: user), stamp.factor > 1,
          let previousEnd = stamp.previousEnd else { return nil }
    return Comeback(gapStartedAt: previousEnd, multiplier: stamp.factor)
}

/// The gap now running, for a forecast: when the last session ended, and the
/// gaps that have already paid. Nil while the bonus is off, or before any
/// session.
func readOpenComebackGap(in db: Database, for user: UserID) throws -> (startedAt: Date, paidGaps: [Comeback.PaidGap])? {
    guard try comebackActivatedAt(in: db) != nil,
          let startedAt = try previousSessionEnd(startedBy: .distantFuture, in: db, for: user) else { return nil }
    return (startedAt, try paidComebackGaps(in: db, for: user))
}

// MARK: Private

/// Neutral decisions are stamped too, with the gap they were judged on when
/// there was one to judge. Both its ends stay as they were then, because an
/// edit can move either session and must not move what has been paid for.
private struct ComebackStamp {
    let previousEnd: Date?
    let start: Date?
    let factor: Double
    static let neutral = ComebackStamp(previousEnd: nil, start: nil, factor: 1)
}

private func readComebackStamp(sourceID: String, in db: Database, for user: UserID) throws -> ComebackStamp? {
    guard try db.tableExists("comeback_source") else { return nil }
    return try Row.fetchOne(db, sql: "SELECT previous_ended_at, started_at, factor FROM comeback_source WHERE user_id = ? AND source_id = ?",
                            arguments: [user.rawValue, sourceID]).map {
        ComebackStamp(previousEnd: ($0["previous_ended_at"] as Double?).map(Date.init(timeIntervalSince1970:)),
                      start: ($0["started_at"] as Double?).map(Date.init(timeIntervalSince1970:)), factor: $0["factor"])
    }
}

private func insertComebackStamp(_ stamp: ComebackStamp, sourceID: String, in db: Database, for user: UserID) throws {
    try db.execute(sql: """
        INSERT INTO comeback_source(user_id, source_id, previous_ended_at, started_at, factor) VALUES (?, ?, ?, ?, ?)
        ON CONFLICT(user_id, source_id) DO NOTHING
        """, arguments: [user.rawValue, sourceID, stamp.previousEnd?.timeIntervalSince1970, stamp.start?.timeIntervalSince1970, stamp.factor])
}

private func comebackActivatedAt(in db: Database) throws -> Date? {
    guard try db.tableExists("comeback_state") else { return nil }
    return try Double.fetchOne(db, sql: "SELECT activated_at FROM comeback_state WHERE id = 1 AND enabled = 1")
        .map(Date.init(timeIntervalSince1970:))
}

/// A session with no recorded start has no gap to measure, and one that
/// finished before the bonus was switched on earns nothing.
private func decideComeback(start: Date?, occurredAt: Date, ownIDs: Set<String> = [],
                            in db: Database, for user: UserID) throws -> ComebackStamp {
    guard let start, let activatedAt = try comebackActivatedAt(in: db), occurredAt >= activatedAt else { return .neutral }
    let previousEnd = try previousSessionEnd(startedBy: start, ownIDs: ownIDs, in: db, for: user)
    let comeback = Comeback.earned(start: start, previousEnd: previousEnd, paidGaps: try paidComebackGaps(in: db, for: user))
    return ComebackStamp(previousEnd: comeback?.gapStartedAt ?? previousEnd, start: start, factor: comeback?.multiplier ?? 1)
}

/// A recording counts for as long as its XP stands. Deleting a gym workout,
/// or an award the phone scored itself, takes its XP back, so it no longer
/// ends a gap or holds one as paid. Deleting a recorded activity only hides
/// it: its XP stays, so it still does both.
///
/// Both queries below call `workout_log` `log` and leave deletion to this. If
/// deleting an activity comes to take its XP back as well, this is the one
/// place to change, to `log.deleted_at IS NULL`.
private let xpStandsSQL = """
    (log.deleted_at IS NULL OR EXISTS
        (SELECT 1 FROM activity WHERE activity.user_id = log.user_id AND activity.activity_id = log.workout_id))
    """

/// The gaps that have already paid.
private func paidComebackGaps(in db: Database, for user: UserID) throws -> [Comeback.PaidGap] {
    try Row.fetchAll(db, sql: """
        SELECT source.previous_ended_at, source.started_at FROM comeback_source source
        JOIN workout_log log ON log.user_id = source.user_id AND log.workout_id = source.source_id
        WHERE source.user_id = ? AND source.factor > 1 AND \(xpStandsSQL)
        """, arguments: [user.rawValue]).map {
        Comeback.PaidGap(startedAt: Date(timeIntervalSince1970: $0["previous_ended_at"]), endedAt: Date(timeIntervalSince1970: $0["started_at"]))
    }
}

/// The end of the latest session that had begun by `start`, leaving out the
/// one being judged. A session with no recorded start stands at its end.
private func previousSessionEnd(startedBy start: Date, ownIDs: Set<String> = [], in db: Database, for user: UserID) throws -> Date? {
    let sessions = try Row.fetchCursor(db, sql: """
        SELECT log.workout_id, log.ended_at, award.source FROM workout_log log
        LEFT JOIN derived_award award ON award.user_id = log.user_id AND award.award_id = log.workout_id
        WHERE log.user_id = ? AND \(xpStandsSQL) AND COALESCE(log.started_at, log.ended_at) <= ? ORDER BY log.ended_at DESC
        """, arguments: [user.rawValue, start.timeIntervalSince1970])
    while let row = try sessions.next() {
        let id: String = row["workout_id"]
        if !ownIDs.contains(id), Comeback.countsAsSession(derivedAwardSource: row["source"]) { return Date(timeIntervalSince1970: row["ended_at"]) }
    }
    return nil
}
