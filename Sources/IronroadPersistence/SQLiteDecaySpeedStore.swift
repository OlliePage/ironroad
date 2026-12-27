import Foundation
import GRDB
import IronroadCore
import IronroadServer

public enum SQLiteDecaySpeedError: Error, Equatable {
    case invalidStoredSpeed
}

/// How fast each player has chosen for skills to fade: one row for each change
/// (`docs/superpowers/specs/2026-12-27-fading-redesign-design.md`).
public struct SQLiteDecaySpeedStore: DecaySpeedStore {
    private let database: IronroadDatabase

    public init(database: IronroadDatabase) { self.database = database }

    public func current(at now: Date, for user: UserID) async throws -> DecaySpeedPayload {
        try validate(occurredAt: now)
        return try await database.writer.read { db in try Self.read(at: now, in: db, for: user) }
    }

    public func choose(_ speed: SkillDecay.Speed, at now: Date, for user: UserID) async throws -> DecaySpeedPayload {
        try validate(occurredAt: now)
        return try await database.writer.write { db in
            let last = try decaySpeeds(in: db, for: user).last
            if last?.speed != speed {
                // Never before the last change, so a clock put back cannot
                // change fading that has already been decided.
                try insertDecaySpeed(speed, startingAt: max(now, last?.startsAt ?? now), in: db, for: user)
            }
            return try Self.read(at: now, in: db, for: user)
        }
    }

    private static func read(at now: Date, in db: Database, for user: UserID) throws -> DecaySpeedPayload {
        let last = try decaySpeeds(in: db, for: user).last
        return DecaySpeedPayload(speed: last?.speed ?? .initial, startsAt: last?.startsAt ?? now)
    }
}

/// This user's fading speeds, in date order. Empty for a history from before
/// speeds, which keeps the rules its workouts were stamped with.
func decaySpeeds(in db: Database, for user: UserID) throws -> [SkillDecay.SpeedChange] {
    try Row.fetchAll(db, sql: "SELECT starts_at, speed FROM decay_speed WHERE user_id = ? ORDER BY starts_at",
                     arguments: [user.rawValue]).map { row in
        let name: String = row["speed"], startsAt: Double = row["starts_at"]
        guard let speed = SkillDecay.Speed(rawValue: name), startsAt.isFinite else {
            throw SQLiteDecaySpeedError.invalidStoredSpeed
        }
        return SkillDecay.SpeedChange(startsAt: Date(timeIntervalSince1970: startsAt), speed: speed)
    }
}

func insertDecaySpeed(_ speed: SkillDecay.Speed, startingAt date: Date, in db: Database, for user: UserID) throws {
    try db.execute(sql: """
        INSERT INTO decay_speed (user_id, starts_at, speed) VALUES (?, ?, ?)
        ON CONFLICT(user_id, starts_at) DO UPDATE SET speed = excluded.speed
        """, arguments: [user.rawValue, date.timeIntervalSince1970, speed.rawValue])
}

/// Everybody already playing starts on Normal the moment this runs, so nothing
/// that faded, or did not, under the older rules is worked out again.
func migrateDecaySpeeds(in db: Database, at date: Date = Date()) throws {
    try db.execute(sql: """
        CREATE TABLE decay_speed (
            user_id   TEXT NOT NULL,
            starts_at DOUBLE NOT NULL,
            speed     TEXT NOT NULL CHECK (speed IN ('easy', 'normal', 'hard')),
            PRIMARY KEY (user_id, starts_at)
        )
        """)
    try db.execute(sql: "INSERT INTO decay_speed (user_id, starts_at, speed) SELECT user_id, ?, 'normal' FROM account",
                   arguments: [date.timeIntervalSince1970])
}
