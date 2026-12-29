import Foundation
import GRDB
import IronroadCore

/// `pl-data-deletion`: what a player deleted that their phone still holds. Apple
/// Health keeps its own copy and a phone can send it again, so what stays is its
/// id number, whether it was a run or a ride, and when it ended.
///
/// Hevy's are in `hevy_workout_left_out`, beside those that finished while Hevy
/// was off. A workout the player deleted by itself is here under
/// `leftOutByItself`, whoever recorded it.
///
/// `recorded_here` is what the app said when it sent an outing: 1 for one it
/// recorded itself, 0 for one it read in Apple Health. Null is from an app that
/// did not say, and `recordedHereSQL` then goes by the track.
func migrateDataLeftOut(in db: Database) throws {
    try db.execute(sql: """
        CREATE TABLE data_left_out (
            user_id TEXT NOT NULL,
            kind TEXT NOT NULL,
            sample_id TEXT NOT NULL,
            session TEXT,
            ended_at DOUBLE NOT NULL,
            left_out_at DOUBLE NOT NULL,
            PRIMARY KEY (user_id, kind, sample_id)
        );
        CREATE INDEX idx_data_left_out_ended ON data_left_out (user_id, kind, ended_at);
        ALTER TABLE activity_record ADD COLUMN recorded_here INTEGER;
        """)
}

/// The row that says a player deleted every weigh-in, so that the workouts they
/// keep are priced at a stand-in and not at nothing.
private let everyWeighIn = ""

/// The kind of a workout deleted by itself (`SQLiteWorkoutDeletion`). The kinds of
/// `PlayerDataKind` say which app's data went, and Ironroad's own is none of them.
let leftOutByItself = "workout"
/// What a lift logged in Ironroad is called there. No `ActivityType` has the name.
let liftSession = "lift"

/// What was done and when it ended. Another device's copy has an id of its own,
/// and is known by the two together. Neither alone will do: a ride and a row can
/// end in the same two seconds.
struct EndedSession {
    /// `ActivityType`'s name for it. Nil where that was never kept.
    var kind: String?
    var endedAt: Double
}

extension DiaryOutingKind {
    /// `ActivityType`'s name for it, where it has one. A ride indoors is a ride.
    var session: String { self == .indoorCycling ? ActivityType.cycling.rawValue : rawValue }
}

func leaveOut(_ samples: [String: EndedSession], kind: PlayerDataKind, at now: Date, in db: Database, for user: UserID) throws {
    try leaveOut(samples, as: kind.rawValue, at: now, in: db, for: user)
}

func leaveOut(_ samples: [String: EndedSession], as kind: String, at now: Date, in db: Database, for user: UserID) throws {
    for (id, session) in samples {
        try db.execute(sql: """
            INSERT INTO data_left_out (user_id, kind, sample_id, session, ended_at, left_out_at) VALUES (?, ?, ?, ?, ?, ?)
            ON CONFLICT(user_id, kind, sample_id) DO NOTHING
            """, arguments: [user.rawValue, kind, id.lowercased(), session.kind, session.endedAt, now.timeIntervalSince1970])
    }
}

/// Keeps one of Hevy's workouts from being fetched, scored or copied again.
func leaveOutHevys(_ workoutID: String, endedAt: Double, at now: Date, in db: Database, for user: UserID) throws {
    try db.execute(sql: """
        INSERT INTO hevy_workout_left_out (user_id, workout_id, ended_at, left_out_at) VALUES (?, ?, ?, ?)
        ON CONFLICT(user_id, workout_id) DO NOTHING
        """, arguments: [user.rawValue, workoutID, endedAt, now.timeIntervalSince1970])
}

/// Whether this player deleted this. `session` also finds another device's copy
/// of it, as `sameOuting` does for one that is still here.
func isLeftOut(_ id: String, session: EndedSession? = nil, kind: PlayerDataKind, in db: Database, for user: UserID) throws -> Bool {
    let kinds = switch kind {
    case .healthWorkouts, .mindfulness: [kind.rawValue, leftOutByItself]
    case .weight, .energy, .hevy: [kind.rawValue]
    }
    return try kinds.contains { try isLeftOut(id, session: session, as: $0, in: db, for: user) }
}

/// Whether this player deleted this one workout. Unlike Apple Health's data as a
/// whole, that may be one Ironroad recorded, and a phone that sends it once more
/// must not have it paid again.
func isDeletedByItself(_ id: String, session: EndedSession? = nil, in db: Database, for user: UserID) throws -> Bool {
    try isLeftOut(id, session: session, as: leftOutByItself, in: db, for: user)
}

private func isLeftOut(_ id: String, session: EndedSession?, as kind: String, in db: Database, for user: UserID) throws -> Bool {
    guard try db.tableExists("data_left_out") else { return false }
    return try Bool.fetchOne(db, sql: """
        SELECT EXISTS (SELECT 1 FROM data_left_out WHERE user_id = ? AND kind = ?
            AND (sample_id = ? OR (session = ? AND ended_at BETWEEN ? AND ?)))
        """, arguments: [user.rawValue, kind, id.lowercased(), session?.kind,
                         session.map { $0.endedAt - sameOutingSeconds }, session.map { $0.endedAt + sameOutingSeconds }]) ?? false
}

// MARK: What Ironroad recorded itself

/// 1 for a recording of Ironroad's own, 0 for one that Apple Health brought and
/// null while neither is known. A track says it as surely as the app does, and
/// is all there is to say it for a run from an app that did not.
let recordedHereSQL = """
    CASE WHEN EXISTS (SELECT 1 FROM activity_track track WHERE track.user_id = record.user_id AND track.record_id = record.record_id)
         THEN 1 ELSE record.recorded_here END
    """

/// What the app said of the copy that was just written.
func noteRecordedHere(_ isRecordedHere: Bool?, recordID: String, in db: Database, for user: UserID) throws {
    guard let isRecordedHere else { return }
    try db.execute(sql: "UPDATE activity_record SET recorded_here = ? WHERE user_id = ? AND record_id = ?",
                   arguments: [isRecordedHere, user.rawValue, recordID])
}

/// The recording that an outing sent for the diaries is a copy of, by its id or
/// by its kind, times and distance.
func recordingOfOuting(_ id: String, kind: DiaryOutingKind, start: Date, end: Date, distanceMetres: Double?,
                       in db: Database, for user: UserID) throws -> String? {
    let own = ActivityAwards.healthRecordID(workoutUUID: id)
    if try Bool.fetchOne(db, sql: "SELECT EXISTS (SELECT 1 FROM activity_record WHERE user_id = ? AND record_id = ?)",
                         arguments: [user.rawValue, own]) == true { return own }
    guard let activity = ActivityType(rawValue: kind.session) else { return nil }
    return try sameOuting(activity: activity, start: start, end: end, distanceMetres: distanceMetres, for: user, in: db)
}

/// Whether an outing sent for the diaries is of a run, ride or row that Ironroad
/// recorded and this server has.
func isRecordedHere(_ outing: DiaryOutingPayload, in db: Database, for user: UserID) throws -> Bool {
    guard let recordID = try recordingOfOuting(outing.id, kind: outing.kind, start: outing.startedAt, end: outing.endedAt,
                                               distanceMetres: outing.distanceMetres, in: db, for: user) else { return false }
    return try Bool.fetchOne(db, sql: "SELECT \(recordedHereSQL) FROM activity_record record WHERE user_id = ? AND record_id = ?",
                             arguments: [user.rawValue, recordID]) ?? false
}

/// Whether anybody else deleted this Apple Health sample. It was theirs, and
/// deleting it does not make it the next player's on the same phone.
func anotherPlayerDeleted(healthSample id: String, than user: UserID, in db: Database) throws -> Bool {
    guard try db.tableExists("data_left_out") else { return false }
    return try Bool.fetchOne(db, sql: "SELECT EXISTS (SELECT 1 FROM data_left_out WHERE sample_id = ? AND user_id <> ? AND kind <> ?)",
                             arguments: [id.lowercased(), user.rawValue, PlayerDataKind.weight.rawValue]) ?? false
}

func markWeightDeleted(at now: Date, in db: Database, for user: UserID) throws {
    try leaveOut([everyWeighIn: EndedSession(endedAt: now.timeIntervalSince1970)], kind: .weight, at: now, in: db, for: user)
}

func weightWasDeleted(in db: Database, for user: UserID) throws -> Bool {
    try isLeftOut(everyWeighIn, kind: .weight, in: db, for: user)
}
