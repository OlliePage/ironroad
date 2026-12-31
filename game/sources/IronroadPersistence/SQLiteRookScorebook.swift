import Foundation
import GRDB
import IronroadCore
import IronroadServer

/// A result is sealed once, even if the device retries after a prize is
/// unlocked. It carries no set log, gear, name or financial details.
func migrateRookScorebook(in db: Database) throws {
    try db.execute(sql: """
        CREATE TABLE rook_result (
            sequence INTEGER PRIMARY KEY,
            user_id TEXT NOT NULL,
            workout_id TEXT NOT NULL,
            mode TEXT NOT NULL,
            player INTEGER NOT NULL,
            rival INTEGER NOT NULL,
            outcome TEXT NOT NULL CHECK (outcome IN ('won','lost','draw')),
            played_at DOUBLE NOT NULL,
            plum_eligible INTEGER NOT NULL CHECK (plum_eligible IN (0,1)),
            metres INTEGER,
            target INTEGER,
            UNIQUE(user_id, workout_id),
            CHECK (plum_eligible = 0 OR outcome = 'won')
        );
        CREATE INDEX rook_results_recent ON rook_result(user_id, played_at DESC, sequence DESC);
        CREATE UNIQUE INDEX rook_keepsake_once ON random_event_reward(user_id, item_id)
            WHERE item_id IN ('rook_plum_knot','rook_missing_page','rook_last_laugh');
        """)

    // Keep provable wins from the previous release. An unopened or expired
    // visit and a local-only race are not evidence. Never reprice XP or lamps.
    let visits = try Row.fetchAll(db, sql: """
        SELECT e.id, e.user_id, e.payload_json, e.completed_ref, e.completed_at
        FROM random_event e WHERE e.completed_at IS NOT NULL AND e.payload_json LIKE '%"rook"%'
        ORDER BY e.completed_at, e.id
        """)
    for row in visits {
        guard let proof: String = row["completed_ref"],
              let frozen = try? APIJSONCoding.decode(RandomEventPayload.self, from: Data((row["payload_json"] as String).utf8)),
              let visit = frozen.rook, visit.won else { continue }
        let user = try UserID(row["user_id"])
        let id: Int64 = row["id"]
        guard try Bool.fetchOne(db, sql: """
            SELECT EXISTS (SELECT 1 FROM random_event_reward
                WHERE event_id = ? AND user_id = ? AND proof_award_id = ? AND item_id = ?)
            """, arguments: [id, user.rawValue, proof, frozen.lampGrade.itemID.rawValue]) == true else { continue }
        let date = Date(timeIntervalSince1970: row["completed_at"])
        try visit.recordResult(workoutID: proof, at: date, historical: true, in: db, for: user)
        try awardVisitKeepsake(eventID: id, proof: proof, at: date, in: db, for: user)
    }
    for row in try Row.fetchAll(db, sql: """
        SELECT w.user_id, w.workout_id, w.detail, l.received_at FROM rook_wager w
        JOIN logged_workout l ON l.user_id = w.user_id AND l.workout_id = w.workout_id
        WHERE w.state IN ('won','lost','draw') AND w.detail IS NOT NULL
        """) {
        guard let wager = try? APIJSONCoding.decode(RookWager.self, from: row["detail"]),
              let receipt = wager.receipt else { continue }
        try saveRookResult(workoutID: row["workout_id"], mode: "kinetics", player: receipt.you, rival: receipt.rook,
                           won: wager.state == .won, at: Date(timeIntervalSince1970: row["received_at"]),
                           in: db, for: UserID(row["user_id"]), historical: true)
    }
    // A historical row can have a measured outcome even when its upload
    // omitted the meeting token. Only a recorded transfer proves it matched.
    try db.execute(sql: """
        INSERT OR IGNORE INTO rook_result(user_id, workout_id, mode, player, rival, outcome, played_at, plum_eligible)
        SELECT user_id, activity_id, 'row', 0, 0, 'won', met_at, 0
        FROM row_rival_outcome WHERE meeting_id IS NOT NULL AND activity_id IS NOT NULL AND outcome = 'won' AND drop_item IS NOT NULL
        """)
}

private func ownsKeepsake(_ item: RookKeepsake, in db: Database, for user: UserID) throws -> Bool {
    try Bool.fetchOne(db, sql: """
        SELECT EXISTS (SELECT 1 FROM random_event_reward WHERE user_id = ? AND item_id = ?)
        """, arguments: [user.rawValue, item.rawValue]) == true
}

func grantKeepsake(_ item: RookKeepsake, eventID: Int64, proof: String, at now: Date,
                   in db: Database, for user: UserID) throws {
    guard try !ownsKeepsake(item, in: db, for: user) else { return }
    try db.execute(sql: """
        INSERT INTO random_event_reward (event_id, user_id, proof_award_id, item_id, quantity, granted_at)
        SELECT id, user_id, ?, ?, 1, ? FROM random_event WHERE id = ? AND user_id = ? AND completed_at IS NOT NULL
        """, arguments: [proof, item.rawValue, now.timeIntervalSince1970, eventID, user.rawValue])
    guard db.changesCount == 1 else { throw RandomEventStoreError.conflict }
}

private func visitorWins(in db: Database, for user: UserID) throws -> Int {
    try Int.fetchOne(db, sql: """
        SELECT count(*) FROM rook_result WHERE user_id = ? AND outcome = 'won'
            AND mode IN ('walk','ride','run','yard','inn')
        """, arguments: [user.rawValue]) ?? 0
}

func awardVisitKeepsake(eventID: Int64, proof: String, at now: Date, in db: Database, for user: UserID) throws {
    let wins = try visitorWins(in: db, for: user)
    var stream = SeededStream(seed: FNV1a64.hash(user.rawValue.utf8), name: "rook-keepsake-\(eventID)")
    if let item = RookKeepsake.reward(win: wins, roll: stream.draw(0, 99)) {
        try grantKeepsake(item, eventID: eventID, proof: proof, at: now, in: db, for: user)
    }
}

func rookLamp(_ base: RandomEventLampGrade, source: String, in db: Database, for user: UserID) throws -> RandomEventLampGrade {
    var stream = SeededStream(seed: FNV1a64.hash(user.rawValue.utf8), name: "rook-cloak-\(source)")
    return try RookKeepsake.lamp(base, ownsCloak: ownsKeepsake(.lastLaugh, in: db, for: user), roll: stream.draw(0, 99))
}

/// Ownership starts on the first visitor victory. A draw breaks the
/// streak but leaves the ribbon with the last winner. Looking only at sealed
/// results keeps duplicate submissions and unfinished matches inert.
func plumKnotState(in db: Database, for user: UserID) throws -> PlumKnotState? {
    guard let since = try Double.fetchOne(db, sql: """
        SELECT granted_at FROM random_event_reward WHERE user_id = ? AND item_id = 'rook_plum_knot'
        """, arguments: [user.rawValue]) else { return nil }
    let recent = try String.fetchOne(db, sql: """
        SELECT outcome FROM rook_result WHERE user_id = ? AND played_at >= ?
        ORDER BY played_at DESC, sequence DESC LIMIT 1
        """, arguments: [user.rawValue, since])
    if recent == "lost" { return .rival }
    if recent != "draw" { return .active }
    let lastWinner = try String.fetchOne(db, sql: """
        SELECT outcome FROM rook_result WHERE user_id = ? AND played_at >= ? AND outcome <> 'draw'
        ORDER BY played_at DESC, sequence DESC LIMIT 1
        """, arguments: [user.rawValue, since])
    return lastWinner == "lost" ? .rival : .resting
}

func plumEligible(workoutID: String, in db: Database, for user: UserID) throws -> Bool {
    guard try db.tableExists("rook_result") else { return false }
    return try Bool.fetchOne(db, sql: """
        SELECT plum_eligible FROM rook_result WHERE user_id = ? AND workout_id = ? AND outcome = 'won'
        """, arguments: [user.rawValue, workoutID]) == true
}

@discardableResult
func saveRookResult(workoutID: String, mode: String, player: Int, rival: Int, won: Bool,
                    at now: Date, in db: Database, for user: UserID, metres: Int? = nil, target: Int? = nil,
                    historical: Bool = false) throws -> Bool {
    guard try db.tableExists("rook_result"), let kind = RookScorebookEntry.Mode(rawValue: mode) else { return false }
    let draw = player == rival && kind != .row && (kind == .yard || target == nil || target == rival + 1)
    let eligible = try won && !historical && plumKnotState(in: db, for: user) == .active
    try db.execute(sql: """
        INSERT INTO rook_result(user_id, workout_id, mode, player, rival, outcome, played_at, plum_eligible, metres, target)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?) ON CONFLICT(user_id, workout_id) DO NOTHING
        """, arguments: [user.rawValue, workoutID, mode, player, rival, won ? "won" : draw ? "draw" : "lost",
                         now.timeIntervalSince1970, eligible, metres, target])
    return try plumEligible(workoutID: workoutID, in: db, for: user)
}

extension RookVisit {
    func recordResult(workoutID: String, at now: Date, historical: Bool = false, in db: Database, for user: UserID) throws {
        if let race, let attempt, attempt.metres >= race.metres {
            let mode = race.kind == .walking ? "walk" : race.kind == .cycling ? "ride" : "run"
            try saveRookResult(workoutID: workoutID, mode: mode, player: attempt.seconds, rival: race.seconds,
                               won: won, at: now, in: db, for: user, metres: race.metres, historical: historical)
        } else if scores.count == 3 {
            let against = scene == .yard ? zip(scores, rounds).filter { $0 < $1.xp }.count : theirTotal
            try saveRookResult(workoutID: workoutID, mode: scene.rawValue, player: progress, rival: against,
                               won: won, at: now, in: db, for: user, target: target, historical: historical)
        }
    }
}

func readRookCollection(in db: Database, for user: UserID) throws -> RookCollection {
    let owned = try RookKeepsake.allCases.filter { try ownsKeepsake($0, in: db, for: user) }
    let wins = try visitorWins(in: db, for: user)
    let knot = try plumKnotState(in: db, for: user)
    guard owned.contains(.missingPage) else { return RookCollection(owned: owned, visitorWins: wins, scores: nil, plumKnot: knot) }
    let rows = try Row.fetchAll(db, sql: """
        SELECT mode, player, rival, outcome, played_at, metres, target FROM rook_result
        WHERE user_id = ? ORDER BY played_at DESC, sequence DESC
        """, arguments: [user.rawValue])
    let scores = rows.compactMap { row -> RookScorebookEntry? in
        guard let mode = RookScorebookEntry.Mode(rawValue: row["mode"]),
              let outcome = RookScorebookEntry.Outcome(rawValue: row["outcome"]) else { return nil }
        return .init(mode: mode, playedAt: Date(timeIntervalSince1970: row["played_at"]),
                     player: row["player"], rival: row["rival"], outcome: outcome,
                     metres: row["metres"], target: row["target"])
    }
    return RookCollection(owned: owned, visitorWins: wins, scores: scores, plumKnot: knot)
}
