import Foundation
import GRDB
import IronroadCore
import IronroadServer

/// Schedule entropy and future windows stay exclusively in the server database.
public struct SQLiteBonusWeekendStore: BonusWeekendStore, Sendable {
    let database: IronroadDatabase
    let pushEnabled: Bool
    public init(database: IronroadDatabase, pushEnabled: Bool = false) {
        self.database = database
        self.pushEnabled = pushEnabled
    }

    public func configure(enabled: Bool, at date: Date, seed: UInt64? = nil) async throws {
        try await database.writer.write { db in
            let entropy = seed ?? UInt64.random(in: UInt64.min...UInt64.max)
            try db.execute(sql: """
                INSERT INTO bonus_weekend_state (id, enabled, activated_at, seed)
                VALUES (1, ?, ?, ?) ON CONFLICT(id) DO UPDATE SET enabled = excluded.enabled,
                activated_at = COALESCE(bonus_weekend_state.activated_at, excluded.activated_at)
                """, arguments: [enabled, enabled ? date.timeIntervalSince1970 : nil, String(entropy)])
            if enabled { try ensureBonusWeekendSchedule(at: date, in: db) }
        }
    }

    public func live(at date: Date) async throws -> BonusWeekend? {
        try await database.writer.write { db in
            guard try Bool.fetchOne(db, sql: "SELECT enabled FROM bonus_weekend_state WHERE id = 1") == true else { return nil }
            try ensureBonusWeekendSchedule(at: date, in: db)
            return try scheduledBonusWeekend(at: date, in: db)
        }
    }
}

func migrateBonusWeekends(in db: Database) throws {
    try migrateBonusWeekendNotices(in: db)
    try db.execute(sql: """
        CREATE TABLE bonus_weekend_state (id INTEGER PRIMARY KEY CHECK(id = 1), enabled INTEGER NOT NULL,
            activated_at DOUBLE, seed TEXT NOT NULL);
        CREATE TABLE bonus_weekend_schedule (starts_at DOUBLE PRIMARY KEY, year INTEGER NOT NULL);
        CREATE TABLE bonus_weekend_source (user_id TEXT NOT NULL, workout_id TEXT NOT NULL,
            starts_at DOUBLE REFERENCES bonus_weekend_schedule(starts_at),
            factor DOUBLE NOT NULL DEFAULT 1 CHECK(factor IN (1, 1.5)), PRIMARY KEY(user_id, workout_id));
        INSERT INTO bonus_weekend_source(user_id, workout_id, starts_at)
            SELECT user_id, workout_id, NULL FROM workout_log;
        INSERT INTO bonus_weekend_source(user_id, workout_id, starts_at)
            SELECT user_id, 'activity-record:' || record_id, NULL FROM activity_record;
        CREATE TRIGGER bonus_weekend_source_no_update BEFORE UPDATE ON bonus_weekend_source
            BEGIN SELECT RAISE(ABORT, 'Bonus weekend source stamp is immutable'); END;
        """)
}

private func ensureBonusWeekendSchedule(at date: Date, in db: Database) throws {
    guard let row = try Row.fetchOne(db, sql: "SELECT seed, activated_at FROM bonus_weekend_state WHERE id = 1"),
          let activated: Double = row["activated_at"], let seed = UInt64(row["seed"] as String) else { return }
    let calendar = BonusWeekendSchedule.calendar
    let firstYear = calendar.component(.year, from: Date(timeIntervalSince1970: activated)) - 1
    let lastYear = calendar.component(.year, from: date) + 1
    guard lastYear >= firstYear else { return }
    for year in firstYear...lastYear {
        if try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM bonus_weekend_schedule WHERE year = ?", arguments: [year]) == BonusWeekendSchedule.annualCount { continue }
        let previous = try Double.fetchOne(db, sql: "SELECT MAX(starts_at) FROM bonus_weekend_schedule WHERE year < ?", arguments: [year]).map(Date.init(timeIntervalSince1970:))
        let starts = BonusWeekendSchedule.starts(year: year, seed: seed, previousLastStart: previous)
        for start in starts {
            try db.execute(sql: "INSERT INTO bonus_weekend_schedule(starts_at, year) VALUES (?, ?)", arguments: [start.timeIntervalSince1970, year])
        }
    }
}

/// Use the same schedule without issuing a human workout stamp.
func rivalBonusWeekend(at date: Date, in db: Database) throws -> Bool {
    guard try Bool.fetchOne(db, sql: """
        SELECT enabled AND activated_at <= ? FROM bonus_weekend_state WHERE id = 1
        """, arguments: [date.timeIntervalSince1970]) == true else { return false }
    try ensureBonusWeekendSchedule(at: date, in: db)
    return try scheduledBonusWeekend(at: date, in: db) != nil
}

private func scheduledBonusWeekend(at date: Date, in db: Database) throws -> BonusWeekend? {
    try Double.fetchOne(db, sql: "SELECT starts_at FROM bonus_weekend_schedule WHERE starts_at <= ? AND starts_at > ? ORDER BY starts_at DESC LIMIT 1",
        arguments: [date.timeIntervalSince1970, date.timeIntervalSince1970 - 2 * 86400]).map { BonusWeekend(startsAt: Date(timeIntervalSince1970: $0)) }
}

/// An insert-once source stamp includes neutral decisions. Flag changes and replay
/// can never reprice a previously accepted source. Backfill before activation stays neutral.
/// A session counts if it starts or ends inside the weekend: the forecast shows the
/// bonus for one begun before the end, so finishing after it must not lose it.
@discardableResult
func stampBonusWeekend(workoutID: String, startedAt: Date?, occurredAt: Date, receivedAt: Date, in db: Database, for user: UserID) throws -> BonusWeekend? {
    guard try db.tableExists("bonus_weekend_source") else { return nil }
    if try Bool.fetchOne(db, sql: "SELECT EXISTS(SELECT 1 FROM bonus_weekend_source WHERE user_id = ? AND workout_id = ?)", arguments: [user.rawValue, workoutID]) == true {
        return try readBonusWeekend(workoutID: workoutID, in: db, for: user)
    }
    var weekend: BonusWeekend?
    if let state = try Row.fetchOne(db, sql: "SELECT enabled, activated_at FROM bonus_weekend_state WHERE id = 1"),
       state["enabled"] as Bool, let activated: Double = state["activated_at"], occurredAt.timeIntervalSince1970 >= activated,
       occurredAt <= receivedAt, try !endedBeforeJoining(occurredAt, in: db, for: user) {
        try ensureBonusWeekendSchedule(at: occurredAt, in: db)
        weekend = try scheduledBonusWeekend(at: occurredAt, in: db) ?? startedAt.flatMap { try scheduledBonusWeekend(at: $0, in: db) }
    }
    try db.execute(sql: "INSERT INTO bonus_weekend_source(user_id, workout_id, starts_at, factor) VALUES (?, ?, ?, ?)", arguments: [user.rawValue, workoutID, weekend?.startsAt.timeIntervalSince1970, weekend == nil ? 1 : BonusWeekend.multiplier])
    return weekend
}

func readBonusWeekend(workoutID: String, in db: Database, for user: UserID) throws -> BonusWeekend? {
    guard try db.tableExists("bonus_weekend_source") else { return nil }
    return try Double.fetchOne(db, sql: "SELECT starts_at FROM bonus_weekend_source WHERE user_id = ? AND workout_id = ?", arguments: [user.rawValue, workoutID]).map { BonusWeekend(startsAt: Date(timeIntervalSince1970: $0)) }
}

func copyBonusWeekendStamp(from source: String, to destination: String, in db: Database, for user: UserID) throws {
    guard try db.tableExists("bonus_weekend_source") else { return }
    // A missing old record is legacy and neutral. Never draw from today's flag.
    try db.execute(sql: "INSERT INTO bonus_weekend_source(user_id, workout_id, starts_at, factor) VALUES (?, ?, ?, ?) ON CONFLICT(user_id, workout_id) DO NOTHING",
        arguments: [user.rawValue, destination, try readBonusWeekend(workoutID: source, in: db, for: user)?.startsAt.timeIntervalSince1970, try readBonusWeekendFactor(workoutID: source, in: db, for: user)])
}

func readBonusWeekendFactor(workoutID: String, in db: Database, for user: UserID) throws -> Double {
    guard try db.tableExists("bonus_weekend_source") else { return 1 }
    return try Double.fetchOne(db, sql: "SELECT factor FROM bonus_weekend_source WHERE user_id = ? AND workout_id = ?", arguments: [user.rawValue, workoutID]) ?? 1
}
