import Foundation
import GRDB
import IronroadCore
import IronroadServer

func migrateRookWagers(in db: Database) throws {
    try db.execute(sql: """
        CREATE TABLE rook_training (
            user_id TEXT NOT NULL,
            event_id TEXT NOT NULL,
            units INTEGER NOT NULL CHECK (units >= 0),
            PRIMARY KEY (user_id, event_id)
        );
        CREATE TABLE rook_wager (
            user_id TEXT NOT NULL,
            id TEXT NOT NULL,
            workout_id TEXT NOT NULL UNIQUE,
            state TEXT NOT NULL CHECK (state IN ('offered','accepted','declined','expired','void','won','lost','draw')),
            expires_at DOUBLE NOT NULL,
            accepted_at DOUBLE,
            submitted INTEGER NOT NULL DEFAULT 0 CHECK (submitted IN (0,1)),
            stake INTEGER NOT NULL CHECK (stake BETWEEN 4 AND 6),
            transfer INTEGER NOT NULL DEFAULT 0,
            detail BLOB,
            snapshot BLOB,
            CHECK (transfer = CASE state WHEN 'won' THEN 10 - stake WHEN 'lost' THEN -stake ELSE 0 END),
            PRIMARY KEY (user_id, id)
        );
        CREATE UNIQUE INDEX rook_one_open ON rook_wager (user_id) WHERE state IN ('offered','accepted');
        """)
}

/// Preserve committed amounts, existing holds and scrubbed replay keys.
func migratePositiveRookWagers(in db: Database) throws {
    try db.execute(sql: """
        ALTER TABLE rook_wager RENAME TO rook_prior;
        DROP INDEX rook_one_open;
        CREATE TABLE rook_wager (
            user_id TEXT NOT NULL,
            id TEXT NOT NULL,
            workout_id TEXT NOT NULL UNIQUE,
            state TEXT NOT NULL CHECK (state IN ('offered','accepted','declined','expired','void','won','lost','draw')),
            expires_at DOUBLE NOT NULL,
            accepted_at DOUBLE,
            submitted INTEGER NOT NULL DEFAULT 0 CHECK (submitted IN (0,1)),
            stake INTEGER NOT NULL,
            base_win INTEGER,
            transfer INTEGER NOT NULL DEFAULT 0,
            detail BLOB,
            snapshot BLOB,
            CHECK ((base_win IS NULL AND stake BETWEEN 4 AND 6)
                OR (base_win IS NOT NULL AND stake BETWEEN 2 AND 4 AND base_win BETWEEN stake+1 AND 9)),
            CHECK (CASE state WHEN 'won' THEN transfer BETWEEN COALESCE(base_win,10-stake)
                    AND COALESCE(base_win+2,10-stake)
                   WHEN 'lost' THEN transfer = -stake ELSE transfer = 0 END),
            PRIMARY KEY (user_id, id)
        );
        CREATE UNIQUE INDEX rook_one_open ON rook_wager (user_id) WHERE state IN ('offered','accepted');
        INSERT INTO rook_wager (user_id,id,workout_id,state,expires_at,accepted_at,submitted,stake,transfer,detail,snapshot)
            SELECT user_id,id,workout_id,state,expires_at,accepted_at,submitted,stake,transfer,detail,snapshot FROM rook_prior;
        DROP TABLE rook_prior;
        """)
    for row in try Row.fetchAll(db, sql: "SELECT user_id,detail FROM rook_wager WHERE state = 'offered'") {
        let old = try APIJSONCoding.decode(RookWager.self, from: row["detail"])
        _ = try change(old, to: .void, in: db, for: UserID(row["user_id"]))
    }
}

/// Stakes that grow with both purses. Every wager so far keeps its amounts and is of size one.
func migrateLargerRookWagers(in db: Database) throws {
    try db.execute(sql: """
        ALTER TABLE rook_wager RENAME TO rook_prior;
        DROP INDEX rook_one_open;
        CREATE TABLE rook_wager (
            user_id TEXT NOT NULL,
            id TEXT NOT NULL,
            workout_id TEXT NOT NULL UNIQUE,
            state TEXT NOT NULL CHECK (state IN ('offered','accepted','declined','expired','void','won','lost','draw')),
            expires_at DOUBLE NOT NULL,
            accepted_at DOUBLE,
            submitted INTEGER NOT NULL DEFAULT 0 CHECK (submitted IN (0,1)),
            stake INTEGER NOT NULL,
            base_win INTEGER,
            size INTEGER NOT NULL DEFAULT 1 CHECK (size BETWEEN 1 AND 10),
            transfer INTEGER NOT NULL DEFAULT 0,
            detail BLOB,
            snapshot BLOB,
            CHECK ((base_win IS NULL AND size = 1 AND stake BETWEEN 4 AND 6)
                OR (base_win IS NOT NULL AND stake BETWEEN 2*size AND 4*size AND base_win BETWEEN stake+1 AND 9*size)),
            CHECK (CASE state WHEN 'won' THEN transfer BETWEEN COALESCE(base_win,10-stake)
                    AND COALESCE(base_win+2*size,10-stake)
                   WHEN 'lost' THEN transfer = -stake ELSE transfer = 0 END),
            PRIMARY KEY (user_id, id)
        );
        CREATE UNIQUE INDEX rook_one_open ON rook_wager (user_id) WHERE state IN ('offered','accepted');
        INSERT INTO rook_wager (user_id,id,workout_id,state,expires_at,accepted_at,submitted,stake,base_win,transfer,detail,snapshot)
            SELECT user_id,id,workout_id,state,expires_at,accepted_at,submitted,stake,base_win,transfer,detail,snapshot FROM rook_prior;
        DROP TABLE rook_prior;
        """)
}

/// One transfer is both ledger entries. Neither account gets a separately retryable credit.
func rookTransfers(in db: Database, for user: UserID) throws -> Int64 {
    let coins = try Int64.fetchOne(db, sql: "SELECT COALESCE(SUM(transfer),0) FROM rook_wager WHERE user_id = ?",
                                   arguments: [user.rawValue]) ?? 0
    return coins * Kinetics.thousandthsPerCoin
}

func spendableKinetics(at date: Date, in db: Database, for user: UserID) throws -> Int64 {
    let held = try Int64.fetchOne(db, sql: """
        SELECT stake FROM rook_wager WHERE user_id = ? AND state = 'accepted' AND (submitted = 1 OR expires_at > ?)
        """, arguments: [user.rawValue, date.timeIntervalSince1970]) ?? 0
    return try kineticsBalanceThousandths(in: db, for: user) - held * Kinetics.thousandthsPerCoin
}

private func rookUnits(in db: Database, for user: UserID) throws -> Int64 {
    try Int64.fetchOne(db, sql: "SELECT COALESCE(SUM(units),0) FROM rook_training WHERE user_id = ?",
                       arguments: [user.rawValue]) ?? 0
}

func rookBalance(in db: Database, for user: UserID) throws -> Int64 {
    try Kinetics.balanceThousandths(bankedUnits: rookUnits(in: db, for: user),
                                    ledgerThousandths: -rookTransfers(in: db, for: user))
}

private func funded(_ wager: RookWager, in db: Database, for user: UserID) throws -> Bool {
    try kineticsBalanceThousandths(in: db, for: user) >= Int64(wager.yourStake) * Kinetics.thousandthsPerCoin
        && rookBalance(in: db, for: user) >= Int64(wager.rookStake) * Kinetics.thousandthsPerCoin
}

func trainRook(_ event: String, xp: Double, in db: Database, for user: UserID) throws {
    let units = try Kinetics.units(forXP: xp)
    try db.execute(sql: "INSERT INTO rook_training (user_id,event_id,units) VALUES (?,?,?) ON CONFLICT DO NOTHING",
                   arguments: [user.rawValue, event, units])
}

private func change(_ wager: RookWager, to state: RookWager.State, snapshot: RookContest? = nil,
                    acceptedAt: Date? = nil, receipt: RookWager.Receipt? = nil,
                    in db: Database, for user: UserID) throws -> RookWager {
    let updated = RookWager(id: wager.id, workoutID: wager.workoutID, routineID: wager.routineID,
                            state: state, winChance: wager.winChance, yourStake: wager.yourStake, rookStake: wager.rookStake,
                            expiresAt: acceptedAt?.addingTimeInterval(LoggedWorkoutLimits.length) ?? wager.expiresAt,
                            sets: wager.sets, receipt: receipt, terms: wager.terms, rivalName: wager.rivalName)
    try db.execute(sql: """
        UPDATE rook_wager SET state = ?, detail = ?, expires_at = ?, accepted_at = COALESCE(?,accepted_at),
          transfer = ?, snapshot = ?
        WHERE user_id = ? AND id = ? AND state = ? AND state IN ('accepted','offered')
        """, arguments: [state.rawValue, try APIJSONCoding.encode(updated), updated.expiresAt.timeIntervalSince1970,
                           acceptedAt?.timeIntervalSince1970, receipt?.transfer ?? 0, try snapshot.map { try APIJSONCoding.encode($0) },
                           user.rawValue, wager.id, wager.state.rawValue])
    guard db.changesCount == 1 else { throw RookWagerError.conflict }
    return updated
}

private func expire(at date: Date, in db: Database, for user: UserID) throws {
    if let data = try Data.fetchOne(db, sql: """
        SELECT detail FROM rook_wager WHERE user_id = ? AND state IN ('offered','accepted') AND submitted = 0 AND expires_at <= ?
        """, arguments: [user.rawValue, date.timeIntervalSince1970]) {
        _ = try change(APIJSONCoding.decode(RookWager.self, from: data), to: .expired, in: db, for: user)
    }
}

private func current(_ id: String, in db: Database, for user: UserID) throws -> RookWager? {
    let data = try Data.fetchOne(db, sql: "SELECT detail FROM rook_wager WHERE user_id = ? AND workout_id = ?",
                                 arguments: [user.rawValue, LoggedWorkouts.workoutID(for: id)])
    return try data.map { try APIJSONCoding.decode(RookWager.self, from: $0) }
}

/// Both choices use the same SQLite writer. An unanswered quote cannot
/// turn into a second stake after the player has committed equipment.
func chooseGearStake(_ workoutID: UUID, in db: Database, for user: UserID) throws {
    guard let quote = try current(workoutID.uuidString.lowercased(), in: db, for: user) else { return }
    switch quote.state {
    case .offered: _ = try change(quote, to: .void, in: db, for: user)
    case .declined, .void, .expired: return
    case .accepted, .won, .lost, .draw: throw RivalError.unavailable
    }
}

/// A funded invitation consumes the same meeting and weekly allowance
/// as free play. The visible practice rolls never determine the payout.
private func invited(_ workout: UUID, routine: String, at date: Date, in db: Database, for user: UserID) throws -> RivalMatch? {
    guard let data = try Data.fetchOne(db, sql: """
        SELECT m.match_json FROM rival_meeting m JOIN rival_profile p USING (user_id)
        WHERE m.user_id = ? AND m.workout_id = ? AND m.staked = 0 AND p.state = 'active'
          AND m.joined_at BETWEEN ? AND ? AND m.match_json IS NOT NULL
        ORDER BY m.joined_at DESC LIMIT 1
        """, arguments: [user.rawValue, workout.uuidString, date.timeIntervalSince1970 - 300, date.timeIntervalSince1970])
    else { return nil }
    let match = try JSONDecoder().decode(RivalMatch.self, from: data)
    return match.plannedVisit == nil && match.routineID == routine && match.isFirstSession != true ? match : nil
}

public struct SQLiteRookWagerStore: RookWagerStore {
    private let database: IronroadDatabase

    public init(database: IronroadDatabase) { self.database = database }

    /// Server-only practice. No starting grant, client XP, wallet top-up or HTTP endpoint.
    /// A scheduler must retain a stable event ID across retries.
    public func practice(id: UUID, start: TrainStartPayload, for user: UserID) async throws {
        let contest = try RookContest(start)
        let xp = try contest.score(contest.draw(chance: 50))
        try await database.writer.write { db in
            try trainRook("practice-" + id.uuidString, xp: xp, in: db, for: user)
        }
    }

    public func wager(_ workoutID: String, at date: Date, for user: UserID) async throws -> RookWager? {
        try await database.writer.write { db in
            try expire(at: date, in: db, for: user)
            return try current(workoutID, in: db, for: user)
        }
    }

    public func offer(_ request: RookOfferRequest, start: TrainStartPayload, at date: Date, for user: UserID) async throws -> RookWager {
        guard let id = UUID(uuidString: request.workoutID), id.uuidString.lowercased() == request.workoutID,
              request.routineID == start.routineID, !start.routineID.isEmpty, start.planID == nil else {
            throw RookWagerError.unavailable
        }
        return try await database.writer.write { db in
            try expire(at: date, in: db, for: user)
            if let old = try current(request.workoutID, in: db, for: user) {
                guard old.routineID == request.routineID else { throw RookWagerError.conflict }
                return old
            }
            let key = LoggedWorkouts.workoutID(for: request.workoutID)
            guard try Int.fetchOne(db, sql: """
                SELECT 1 FROM rook_wager WHERE workout_id = ? OR (user_id = ? AND state IN ('offered','accepted'))
                UNION ALL SELECT 1 FROM logged_workout WHERE workout_id = ?
                UNION ALL SELECT 1 FROM workout_log WHERE workout_id = ?
                UNION ALL SELECT 1 FROM rival_meeting WHERE user_id = ? AND workout_id = ? AND staked = 1
                """, arguments: [key, user.rawValue, key, key, user.rawValue, id.uuidString]) == nil else { throw RookWagerError.conflict }
            // One acceptance per rolling day even after deletion, abandonment
            // or a void. All scheduled lifts must have fresh evidence since it.
            let prior = try Double.fetchOne(db, sql: "SELECT MAX(accepted_at) FROM rook_wager WHERE user_id = ?",
                                            arguments: [user.rawValue])
            if let prior {
                guard date.timeIntervalSince1970 - prior >= 86_400,
                      start.exercises.allSatisfy({ exercise in
                          guard let last = start.figures.exercises.first(where: { $0.templateID == exercise.templateID })?.lastDoneAt
                          else { return false }
                          return last.timeIntervalSince1970 > prior
                      }) else { throw RookWagerError.unavailable }
            }
            guard let meeting = try invited(id, routine: start.routineID, at: date, in: db, for: user) else {
                throw RookWagerError.unavailable
            }
            var contest = try RookContest(start)
            let floor = try contest.corroborate(at: date, in: db, for: user)
            _ = try contest.price(at: date, conservativeXP: floor, meeting: meeting)
            let terms = try contest.raise(yours: kineticsBalanceThousandths(in: db, for: user), rooks: rookBalance(in: db, for: user))
            let wager = RookWager(id: UUID().uuidString.lowercased(), workoutID: request.workoutID,
                                  routineID: request.routineID, state: .offered, winChance: terms.chance,
                                  yourStake: terms.risk, rookStake: terms.reserve,
                                  expiresAt: date.addingTimeInterval(300),
                                  sets: contest.baseline.map { .init(templateID: $0.templateID, index: $0.index, lift: nil) },
                                  receipt: nil, terms: terms, rivalName: meeting.name)
            guard try funded(wager, in: db, for: user) else { throw RookWagerError.unavailable }
            try db.execute(sql: """
                INSERT INTO rook_wager (user_id,id,workout_id,state,expires_at,stake,base_win,size,detail,snapshot)
                VALUES (?,?,?,'offered',?,?,?,?,?,?)
                """, arguments: [user.rawValue, wager.id, key, wager.expiresAt.timeIntervalSince1970, wager.yourStake, terms.baseWin, terms.size,
                                   try APIJSONCoding.encode(wager), try APIJSONCoding.encode(contest)])
            return wager
        }
    }

    public func decide(_ request: RookDecisionRequest, at date: Date, for user: UserID) async throws -> RookWager {
        try await database.writer.write { db in
            try expire(at: date, in: db, for: user)
            guard let row = try Row.fetchOne(db, sql: """
                SELECT detail, snapshot, accepted_at FROM rook_wager WHERE user_id = ? AND id = ?
                """, arguments: [user.rawValue, request.id]), let data: Data = row["detail"] else { throw RookWagerError.notFound }
            let wager = try APIJSONCoding.decode(RookWager.self, from: data)
            if wager.state != .offered {
                let accepted: Double? = row["accepted_at"]
                if accepted != nil && !request.accept || wager.state == .declined && request.accept { throw RookWagerError.conflict }
                return wager
            }
            if !request.accept { return try change(wager, to: .declined, in: db, for: user) }
            guard let id = UUID(uuidString: wager.workoutID),
                  try invited(id, routine: wager.routineID, at: date, in: db, for: user) != nil,
                  try funded(wager, in: db, for: user) else {
                return try change(wager, to: .void, in: db, for: user)
            }
            var contest = try APIJSONCoding.decode(RookContest.self, from: row["snapshot"])
            guard let dice = contest.dice, dice.terms == wager.validTerms, contest.rolledXP == nil else {
                throw RookWagerError.unavailable
            }
            var random = SystemRandomNumberGenerator()
            let draw = dice.performance(using: &random)
            contest.rolledXP = draw.xp
            if let lifts = draw.lifts {
                guard lifts.count == contest.baseline.count else { throw RookWagerError.unavailable }
                var byID: [String: [RookLift]] = [:]
                for (slot, lift) in zip(contest.baseline, lifts) { byID[slot.templateID, default: []].append(lift) }
                contest.rolledLifts = byID
            }
            return try change(wager, to: .accepted, snapshot: contest, acceptedAt: date, in: db, for: user)
        }
    }
}

/// The recording writer and the decision writer serialize. A saved session cannot
/// later acquire a stake, and a timely submission can safely wait for final XP.
func bindRookWager(_ submission: LoggedWorkoutSubmission, receivedAt: Date, in db: Database, for user: UserID) throws {
    let key = LoggedWorkouts.workoutID(for: submission.id)
    guard let row = try Row.fetchOne(db, sql: """
        SELECT detail, snapshot, accepted_at FROM rook_wager WHERE workout_id = ? AND user_id = ?
        """, arguments: [key, user.rawValue]), let detail: Data = row["detail"] else {
        try validateGearSlots(submission, receivedAt: receivedAt, in: db, for: user)
        return
    }
    let wager = try APIJSONCoding.decode(RookWager.self, from: detail)
    if wager.state == .offered {
        _ = try change(wager, to: .declined, in: db, for: user)
        return
    }
    guard wager.state == .accepted else {
        // An accepted Kinetic match may already have expired while the
        // recorder was offline. Its slot map still belongs to that match.
        if (row["accepted_at"] as Double?) == nil {
            try validateGearSlots(submission, receivedAt: receivedAt, in: db, for: user)
        }
        return
    }
    guard receivedAt < wager.expiresAt else {
        _ = try change(wager, to: .expired, in: db, for: user)
        return
    }
    let accepted: Double = row["accepted_at"]
    guard submission.routineID == wager.routineID, submission.planID == nil,
          submission.startedAt.timeIntervalSince1970 >= accepted - 300 - LoggedWorkoutLimits.ahead,
          submission.endedAt.timeIntervalSince1970 >= accepted - LoggedWorkoutLimits.ahead else {
        throw LoggedWorkoutError.invalid("rookSlots")
    }
    let contest = try APIJSONCoding.decode(RookContest.self, from: row["snapshot"])
    _ = try contest.score(submission)
    try db.execute(sql: "UPDATE rook_wager SET submitted = 1 WHERE user_id = ? AND id = ?", arguments: [user.rawValue, wager.id])
}

func rookAwaitingResult(_ workoutID: String, in db: Database, for user: UserID) throws -> Bool {
    try Int.fetchOne(db, sql: """
        SELECT submitted FROM rook_wager WHERE user_id = ? AND workout_id = ? AND state = 'accepted'
        """, arguments: [user.rawValue, workoutID]) == 1
}

/// Inside the same writer and transaction as the final XP and personal forge.
/// Later edits to XP do not roll a new opponent or replay a wallet movement.
func settleRookWager(_ workoutID: String, forged: KineticsForgeReceipt?, at now: Date, in db: Database, for user: UserID) throws {
    guard LoggedWorkouts.isLoggedHere(workoutID: workoutID),
          let row = try Row.fetchOne(db, sql: """
            SELECT w.detail, w.snapshot, l.body FROM rook_wager w
            JOIN logged_workout l ON l.workout_id = w.workout_id AND l.user_id = w.user_id
            WHERE w.user_id = ? AND w.workout_id = ? AND w.state = 'accepted' AND w.submitted = 1
            """, arguments: [user.rawValue, workoutID]) else { return }
    let wager = try APIJSONCoding.decode(RookWager.self, from: row["detail"])
    guard let forged, try readKineticsReceipt(workoutID: workoutID, in: db, for: user) == forged,
          try funded(wager, in: db, for: user) else {
        _ = try change(wager, to: .void, in: db, for: user)
        return
    }
    let contest = try APIJSONCoding.decode(RookContest.self, from: row["snapshot"])
    let submission = try APIJSONCoding.decode(LoggedWorkoutSubmission.self, from: row["body"])
    let opponent: Double
    if wager.terms != nil {
        guard let terms = wager.validTerms, contest.dice?.terms == terms, let xp = contest.rolledXP else {
            throw RookWagerError.unavailable
        }
        opponent = Double(xp)
    } else {
        opponent = try contest.score(wager.sets)
    }
    guard let you = try Int(exactly: contest.score(submission).rounded(.toNearestOrEven)),
          let rook = Int(exactly: opponent.rounded(.toNearestOrEven)) else { throw RookWagerError.unavailable }
    if let lifts = contest.rolledLifts {
        // Only the transfer is settled here. The private session awards the
        // actual workout XP and funds the wallet once at the day boundary.
        try RivalCalendar.remember(lifts, endedAt: submission.endedAt, in: db, for: user)
    } else {
        // Honour already accepted contracts with the original funding terms.
        try trainRook("match-" + wager.id, xp: opponent, in: db, for: user)
    }
    let state: RookWager.State = you == rook ? .draw : you > rook ? .won : .lost
    let transfer = wager.validTerms?.transfer(you: you, rook: rook)
        ?? (state == .draw ? 0 : state == .won ? wager.rookStake : -wager.yourStake)
    let amount = Int64(transfer) * Kinetics.thousandthsPerCoin
    let yours = try kineticsBalanceThousandths(in: db, for: user)
    let his = try rookBalance(in: db, for: user)
    let receipt = RookWager.Receipt(you: you, rook: rook, transfer: transfer, yourBefore: yours, rookBefore: his,
                                    yourAfter: yours + amount, rookAfter: his - amount)
    _ = try change(wager, to: state, receipt: receipt, in: db, for: user)
    try saveRookResult(workoutID: workoutID, mode: "kinetics", player: you, rival: rook, won: state == .won,
                       at: now, in: db, for: user)
}
