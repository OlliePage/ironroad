import Foundation
import GRDB
import IronroadCore
import IronroadServer

/// Keep the offer and its terms separate from random_event. Older phones
/// understand every visitor in that table and can ignore this new payload.
func migrateSmithWagers(in db: Database) throws {
    try db.execute(sql: """
        CREATE TABLE smith_wager_capability (
            user_id TEXT PRIMARY KEY NOT NULL REFERENCES account(user_id),
            enabled_at DOUBLE
        );
        CREATE TABLE smith_wager (
            id TEXT PRIMARY KEY NOT NULL,
            user_id TEXT NOT NULL REFERENCES account(user_id),
            source_workout_id TEXT NOT NULL,
            offered_at DOUBLE NOT NULL,
            payload_json TEXT NOT NULL,
            silver_granted TEXT,
            gold_granted TEXT,
            farewell_seen_at DOUBLE,
            UNIQUE(user_id, source_workout_id)
        );
        CREATE INDEX smith_wager_latest ON smith_wager(user_id, offered_at DESC);
        """)
}

func smithEnabledSince(in db: Database, for user: UserID) throws -> Date? {
    try Double.fetchOne(db, sql: "SELECT enabled_at FROM smith_wager_capability WHERE user_id = ?",
                        arguments: [user.rawValue]).map(Date.init(timeIntervalSince1970:))
}

private func lastOffer(in db: Database, for user: UserID) throws -> SmithWager? {
    guard let json = try String.fetchOne(db, sql: """
        SELECT payload_json FROM smith_wager WHERE user_id = ? ORDER BY offered_at DESC, rowid DESC LIMIT 1
        """, arguments: [user.rawValue]) else { return nil }
    return try APIJSONCoding.decode(SmithWager.self, from: Data(json.utf8))
}

/// Time alone ends the wager, even if the player never opens Challenges.
/// The stake was removed at acceptance. Reading the clock cannot debit it again.
func latestSmithWager(at date: Date, hidingSeen: Bool = false, in db: Database, for user: UserID) throws -> SmithWager? {
    guard let wager = try lastOffer(in: db, for: user), date >= wager.offeredAt else { return nil }
    if date >= wager.expiresAt, wager.state == .offered || wager.state == .accepted {
        if hidingSeen, wager.state == .accepted,
           try Double.fetchOne(db, sql: "SELECT farewell_seen_at FROM smith_wager WHERE user_id = ? AND id = ?",
                               arguments: [user.rawValue, wager.id]) != nil { return nil }
        return wager.resolved(state: .expired, at: wager.expiresAt)
    }
    return wager
}

/// Acknowledging the timeout is separate from the outcome. A late sync
/// can still settle a session finished in time and show that result.
func recordSmithFarewell(_ request: SmithFarewellRequest, at date: Date, in db: Database,
                         for user: UserID) throws -> SmithFarewellRequest {
    guard let row = try Row.fetchOne(db, sql: """
        SELECT payload_json, farewell_seen_at FROM smith_wager WHERE user_id = ? AND id = ?
        """, arguments: [user.rawValue, request.id]) else { throw RandomEventStoreError.notFound }
    if row["farewell_seen_at"] as Double? != nil { return request }
    let wager = try APIJSONCoding.decode(SmithWager.self, from: Data((row["payload_json"] as String).utf8))
    guard wager.state == .accepted, date >= wager.expiresAt else { throw RandomEventStoreError.conflict }
    try db.execute(sql: "UPDATE smith_wager SET farewell_seen_at = ? WHERE user_id = ? AND id = ?",
                   arguments: [date.timeIntervalSince1970, user.rawValue, request.id])
    return request
}

private func save(_ wager: SmithWager, grantedGold: String? = nil, in db: Database, for user: UserID) throws {
    try db.execute(sql: "UPDATE smith_wager SET payload_json = ?, gold_granted = ? WHERE user_id = ? AND id = ?",
                   arguments: [String(decoding: try APIJSONCoding.encode(wager), as: UTF8.self), grantedGold,
                               user.rawValue, wager.id])
    guard db.changesCount == 1 else { throw RandomEventStoreError.conflict }
}

private func quantity(_ productID: String, in db: Database, for user: UserID) throws -> Int {
    try Int.fetchOne(db, sql: "SELECT quantity FROM bag_item WHERE user_id = ? AND item_id = ?",
                     arguments: [user.rawValue, productID]) ?? 0
}

/// A replacement after a loss starts unworn. A silver already in the bag
/// keeps both its wear and the product terms it was originally issued with.
private func grant(_ gear: SmithGear, wagerID: String, at date: Date, in db: Database, for user: UserID) throws {
    try bindSmithGear(gear, in: db, for: user)
    try bagAdjust(db, item: ItemID(rawValue: gear.productID), by: 1, at: date, for: user)
    try db.execute(sql: """
        INSERT INTO gear_wear(user_id, item_id, source_kind, source_id, worn_at)
        SELECT ?, ?, 'repair', ?, ? WHERE EXISTS (
            SELECT 1 FROM gear_wear WHERE user_id = ? AND item_id = ?
        )
        """, arguments: [user.rawValue, gear.productID, "smith:" + wagerID, date.timeIntervalSince1970,
                         user.rawValue, gear.productID])
}

/// The same transaction freezes the choice and takes exactly one silver,
/// including a worn one. A retry returns the recorded outcome.
func recordSmithDecision(_ request: SmithWagerDecision, at date: Date, in db: Database, for user: UserID) throws -> SmithWager {
    guard let wager = try latestSmithWager(at: date, in: db, for: user),
          wager.id == request.id else { throw RandomEventStoreError.notFound }
    guard try smithEnabledSince(in: db, for: user) != nil else { throw RandomEventStoreError.unavailable }
    if request.accept ? wager.acceptedAt != nil : wager.state == .declined { return wager }
    guard wager.state == .offered else { throw RandomEventStoreError.conflict }
    if request.accept {
        guard try quantity(wager.silver.productID, in: db, for: user) == 1,
              try quantity(wager.gold.productID, in: db, for: user) == 0 else { throw RandomEventStoreError.conflict }
        try bagAdjust(db, item: ItemID(rawValue: wager.silver.productID), by: -1, at: date, for: user)
    }
    let decided = wager.resolved(state: request.accept ? .accepted : .declined, at: date)
    try save(decided, in: db, for: user)
    return decided
}

/// Both health and lifting draws respect a visit from the smith, even
/// after a later capability update or an early decline.
func smithAllowsArrival(at date: Date, rules: RandomEventRules, in db: Database, for user: UserID) throws -> Bool {
    guard let wager = try lastOffer(in: db, for: user) else { return true }
    if date < wager.expiresAt, wager.state == .offered || wager.state == .accepted { return false }
    return date.timeIntervalSince(wager.offeredAt) >= rules.minimumDaysBetweenArrivals * RandomEventRules.secondsPerDay
}

/// An unknown or skipped lift is kept in the original submission but cannot
/// set a target. Once offered, the targets are judged from the raw sets just
/// as they are on the phone, independent of subsequent scoring changes.
private func smithHistorySession(_ row: Row, in db: Database, for user: UserID) throws -> LoggedWorkoutSubmission {
    let session = try APIJSONCoding.decode(LoggedWorkoutSubmission.self, from: row["body"])
    let scored = Set(try String.fetchAll(db, sql: """
        SELECT e.template_id FROM workout_exercise e
        JOIN workout_set s ON s.user_id = e.user_id AND s.workout_id = e.workout_id AND s.exercise_index = e.exercise_index
        WHERE e.user_id = ? AND e.workout_id = ? AND e.template_id IS NOT NULL
          AND s.set_type = 'normal' AND s.is_scored = 1
        """, arguments: [user.rawValue, row["workout_id"] as String]))
    return LoggedWorkoutSubmission(schemaVersion: session.schemaVersion, id: session.id, routineID: session.routineID,
        title: session.title, startedAt: session.startedAt, endedAt: session.endedAt, keepBoth: session.keepBoth,
        exercises: session.exercises.filter { scored.contains($0.templateID) })
}

/// One in five successful lifting visitor draws may instead summon the smith.
/// A separate deterministic stream leaves the regular visitor draw unchanged
/// when no eligible routine or item exists.
func offerSmithWager(workoutID: String, occurredAt: Date, now: Date, rules: RandomEventRules,
                     in db: Database, for user: UserID) throws -> Bool {
    guard let since = try smithEnabledSince(in: db, for: user), occurredAt >= since else { return false }
    var stream = RandomEventGenerator.stream(seed: FNV1a64.hash(user.rawValue.utf8), sourceRef: "smith:" + workoutID)
    let silverID = SmithArmour.silver.productID
    let goldID = SmithArmour.gold.productID
    guard stream.passes(percent: 20), try quantity(goldID, in: db, for: user) == 0 else { return false }
    // A regular visitor can still arrive while a farewell awaits its reader.
    if let previous = try latestSmithWager(at: now, hidingSeen: true, in: db, for: user),
       previous.state == .expired, previous.acceptedAt != nil { return false }
    let count = try quantity(silverID, in: db, for: user)
    guard count == 0 || count == 1 else { return false }
    let start = now.addingTimeInterval(-rules.historyDays * RandomEventRules.secondsPerDay)
    let history = try Row.fetchAll(db, sql: """
        SELECT l.workout_id, l.body FROM logged_workout l
        JOIN workout_log w ON w.user_id = l.user_id AND w.workout_id = l.workout_id
        WHERE l.user_id = ? AND l.routine_id IS NOT NULL AND w.deleted_at IS NULL
          AND w.ended_at BETWEEN ? AND ?
          AND NOT EXISTS (SELECT 1 FROM train_routine r
              WHERE r.user_id = l.user_id AND r.routine_id = l.routine_id AND r.deleted_at IS NOT NULL)
          AND NOT EXISTS (SELECT 1 FROM train_library_routine r
              WHERE r.user_id = l.user_id AND r.source_routine_id = l.routine_id AND r.deleted_at IS NOT NULL)
        ORDER BY w.ended_at DESC, w.workout_id DESC LIMIT 60
        """, arguments: [user.rawValue, start.timeIntervalSince1970, max(now, occurredAt).timeIntervalSince1970])
        .map { try smithHistorySession($0, in: db, for: user) }

    // Prefer another recent routine over repeating the one just trained.
    var seen = Set<String>()
    let routines = history.compactMap(\.routineID).filter { seen.insert($0).inserted }
    for id in routines.dropFirst() + routines.prefix(1) {
        let sessions = history.filter { $0.routineID == id }
        let targets = SmithRules.targets(history: sessions)
        guard let last = sessions.first, !targets.isEmpty else { continue }
        let silver = count == 1 ? try smithGear(productID: silverID, in: db, for: user)
                                : try smithGear(productID: silverID, in: db)
        let gold = try smithGear(productID: goldID, in: db)
        let deadline = now.addingTimeInterval(SmithRules.lifetime)
        let departure = RandomEventGenerator.departure(arrivedAt: now, rules: rules)
        let wager = SmithWager(id: UUID().uuidString.lowercased(), routineID: id, routineTitle: last.title,
            offeredAt: now, expiresAt: min(deadline, departure ?? deadline), state: .offered,
            silver: silver, gold: gold, targets: targets, required: SmithRules.required(for: targets))
        try db.execute(sql: """
            INSERT INTO smith_wager(id, user_id, source_workout_id, offered_at, payload_json, silver_granted)
            VALUES (?, ?, ?, ?, ?, ?)
            """, arguments: [wager.id, user.rawValue, workoutID, now.timeIntervalSince1970,
                             String(decoding: try APIJSONCoding.encode(wager), as: UTF8.self), count == 0 ? silverID : nil])
        if count == 0 { try grant(silver, wagerID: wager.id, at: now, in: db, for: user) }
        return true
    }
    return false
}

/// Called on the first score commit only. As for other visitors, a session
/// completed in time may arrive late. A newer wager supersedes an expired one.
func judgeSmithWager(workoutID: String, now: Date, in db: Database, for user: UserID) throws -> Bool {
    guard let wager = try lastOffer(in: db, for: user), wager.state == .accepted,
          let accepted = wager.acceptedAt,
          let body = try Data.fetchOne(db, sql: """
              SELECT body FROM logged_workout
              WHERE user_id = ? AND workout_id = ? AND routine_id = ?
                AND started_at >= ? AND ended_at < ? AND received_at >= ?
              """, arguments: [user.rawValue, workoutID, wager.routineID, accepted.timeIntervalSince1970,
                               wager.expiresAt.timeIntervalSince1970, accepted.timeIntervalSince1970])
    else { return false }
    let workout = try APIJSONCoding.decode(LoggedWorkoutSubmission.self, from: body)
    let matched = SmithRules.matched(wager.targets, in: workout)
    let won = matched >= wager.required
    var grantedGold: String?
    if won, try quantity(wager.gold.productID, in: db, for: user) == 0 {
        try grant(wager.gold, wagerID: wager.id, at: now, in: db, for: user)
        grantedGold = wager.gold.productID
    }
    try save(wager.resolved(state: won ? .won : .lost, at: now, matched: matched, workoutID: workoutID),
             grantedGold: grantedGold, in: db, for: user)
    return true
}
