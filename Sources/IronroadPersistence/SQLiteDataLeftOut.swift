import Foundation
import GRDB
import IronroadCore

/// `pl-data-deletion`: what a player deleted that their phone still holds. Apple
/// Health keeps its own copy and a phone can send it again, so what stays is its
/// id number and when it ended, and nothing of what it was.
///
/// Hevy's are in `hevy_workout_left_out`, beside those that finished while Hevy
/// was off.
func migrateDataLeftOut(in db: Database) throws {
    try db.execute(sql: """
        CREATE TABLE data_left_out (
            user_id TEXT NOT NULL,
            kind TEXT NOT NULL,
            sample_id TEXT NOT NULL,
            ended_at DOUBLE NOT NULL,
            left_out_at DOUBLE NOT NULL,
            PRIMARY KEY (user_id, kind, sample_id)
        );
        CREATE INDEX idx_data_left_out_ended ON data_left_out (user_id, kind, ended_at);
        """)
}

/// The row that says a player deleted every weigh-in, so that the workouts they
/// keep are priced at a stand-in and not at nothing.
private let everyWeighIn = ""

func leaveOut(_ samples: [String: Double], kind: PlayerDataKind, at now: Date, in db: Database, for user: UserID) throws {
    for (id, endedAt) in samples {
        try db.execute(sql: """
            INSERT INTO data_left_out (user_id, kind, sample_id, ended_at, left_out_at) VALUES (?, ?, ?, ?, ?)
            ON CONFLICT(user_id, kind, sample_id) DO NOTHING
            """, arguments: [user.rawValue, kind.rawValue, id.lowercased(), endedAt, now.timeIntervalSince1970])
    }
}

/// Whether this player deleted this. `endedAt` also finds another device's copy
/// under an id of its own, as `sameOuting` does for one that is still here.
func isLeftOut(_ id: String, endedAt: Date? = nil, kind: PlayerDataKind, in db: Database, for user: UserID) throws -> Bool {
    guard try db.tableExists("data_left_out") else { return false }
    let end = endedAt?.timeIntervalSince1970
    return try Bool.fetchOne(db, sql: """
        SELECT EXISTS (SELECT 1 FROM data_left_out WHERE user_id = ? AND kind = ?
            AND (sample_id = ? OR ended_at BETWEEN ? AND ?))
        """, arguments: [user.rawValue, kind.rawValue, id.lowercased(),
                         end.map { $0 - sameOutingSeconds }, end.map { $0 + sameOutingSeconds }]) ?? false
}

/// Whether anybody else deleted this Apple Health sample. It was theirs, and
/// deleting it does not make it the next player's on the same phone.
func anotherPlayerDeleted(healthSample id: String, than user: UserID, in db: Database) throws -> Bool {
    guard try db.tableExists("data_left_out") else { return false }
    return try Bool.fetchOne(db, sql: "SELECT EXISTS (SELECT 1 FROM data_left_out WHERE sample_id = ? AND user_id <> ? AND kind <> ?)",
                             arguments: [id.lowercased(), user.rawValue, PlayerDataKind.weight.rawValue]) ?? false
}

func markWeightDeleted(at now: Date, in db: Database, for user: UserID) throws {
    try leaveOut([everyWeighIn: now.timeIntervalSince1970], kind: .weight, at: now, in: db, for: user)
}

func weightWasDeleted(in db: Database, for user: UserID) throws -> Bool {
    try isLeftOut(everyWeighIn, kind: .weight, in: db, for: user)
}
