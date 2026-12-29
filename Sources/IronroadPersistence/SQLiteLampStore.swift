import Foundation
import GRDB
import IronroadCore
import IronroadServer

/// Rubbing lamps, over `bag_item`, the XP ledger and its own append-only
/// audit table (`lamp_spend`, migration `v48-lamp-spend`). One write
/// transaction removes the lamps, records the spend and pays each lamp as
/// its own granted award, so a failure part-way leaves nothing behind.
///
/// Granted, never earned (spec, *The earned / granted ledger*): the XP counts
/// towards level and peak but never towards the neglect bonus or the pet
/// curve, pays no muscle-memory bonus, is never scaled by `P` or Energy, and
/// does not reset decay grace.
public struct SQLiteLampStore: LampStore {
    private let database: IronroadDatabase
    private let rules: LampRules
    private let liveDecay: Bool
    private let bodyMassResolver: ProjectionBodyMassResolver

    /// Traps on invalid rules, so a bad share stops the server at boot
    /// rather than at the first lamp rubbed. `liveDecay` must match whether
    /// `GET /skills` serves the decay forecast (`decayDigestEnabled`), so the
    /// spend prices from the level the phone was shown.
    public init(database: IronroadDatabase, rules: LampRules = .default, liveDecay: Bool = false,
                bodyMassResolver: @escaping ProjectionBodyMassResolver = { _, _, _ in nil }) {
        precondition((try? rules.validate()) != nil, "Invalid lamp rules: \(rules)")
        self.database = database
        self.rules = rules
        self.liveDecay = liveDecay
        self.bodyMassResolver = bodyMassResolver
    }

    public func spend(_ request: LampSpendRequest, at date: Date, for user: UserID) async throws -> LampSpendResult {
        try validate(occurredAt: date)
        return try await database.writer.write { [rules, liveDecay, bodyMassResolver] db in
            if let existing = try Row.fetchOne(
                db,
                sql: """
                    SELECT id, item_id, skill, quantity, level_before, level_after
                    FROM lamp_spend WHERE user_id = ? AND request_id = ?
                    """,
                arguments: [user.rawValue, request.requestID]
            ) {
                let sameBody = (existing["item_id"] as String) == request.itemID
                    && (existing["skill"] as String) == request.skill.rawValue
                    && (existing["quantity"] as Int) == request.quantity
                guard sameBody, let grade = LampGrade(itemID: ItemID(rawValue: request.itemID)) else { return .conflict }
                let spendID: Int64 = existing["id"]
                return .duplicate(LampSpendResponse(
                    requestID: request.requestID, itemID: request.itemID, skill: request.skill,
                    quantity: request.quantity,
                    xpByLamp: try storedXPByLamp(db, grade: grade, spendID: spendID, quantity: request.quantity, for: user),
                    levelBefore: existing["level_before"], levelAfter: existing["level_after"],
                    bag: try bagReadBag(db, for: user), duplicate: true
                ))
            }

            guard let grade = LampGrade(itemID: ItemID(rawValue: request.itemID)) else { return .refused(.notALamp) }
            guard (1...LampSpendConstants.maximumQuantity).contains(request.quantity) else {
                return .refused(.invalidQuantity)
            }
            let held = try Int.fetchOne(
                db, sql: "SELECT quantity FROM bag_item WHERE user_id = ? AND item_id = ?",
                arguments: [user.rawValue, request.itemID]
            ) ?? 0
            guard held >= request.quantity else { return .refused(.insufficientHeld) }

            // Read inside this write, so nothing lands between the price and the pay.
            let (totals, best) = try readShownStanding(of: request.skill, at: date, liveDecay: liveDecay, in: db, for: user,
                                                       bodyMassResolver: bodyMassResolver)
            let outcome: LampSpend.Outcome
            switch LampSpend.spend(grade: grade, quantity: request.quantity,
                                   atTotalXP: totals?.total ?? 0, rules: rules) {
            case .success(let value): outcome = value
            case .failure(.invalidQuantity): return .refused(.invalidQuantity)
            case .failure(.skillAtMaximumLevel): return .refused(.skillAtMaximumLevel)
            }

            try bagAdjust(db, item: grade.itemID, by: -request.quantity, at: date, for: user)
            try db.execute(
                sql: """
                    INSERT INTO lamp_spend
                        (user_id, request_id, item_id, skill, quantity, xp, level_before, level_after, occurred_at)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
                    """,
                arguments: [
                    user.rawValue, request.requestID, request.itemID, request.skill.rawValue, request.quantity,
                    outcome.xp, outcome.levelBefore, outcome.levelAfter, date.timeIntervalSince1970
                ]
            )
            let spendID = db.lastInsertedRowID
            for (index, lamp) in outcome.lamps.enumerated() {
                let awardID = LampSpend.awardID(grade: grade, spendID: spendID, ordinal: index + 1)
                try claimAward(workoutID: awardID, kind: .granted, occurredAt: date, in: db, for: user)
                try writeAward(
                    xpBySkill: [request.skill: Double(lamp.xp)], workoutID: awardID, kind: .granted,
                    occurredAt: date, muscleMemoryRules: .default, to: db, for: user
                )
            }
            try giveSkillCapes(levelsBySkill: [request.skill: outcome.levelAfter], at: date, in: db, for: user)
            return .recorded(LampSpendResponse(
                requestID: request.requestID, itemID: request.itemID, skill: request.skill,
                quantity: request.quantity, xpByLamp: outcome.lamps.map(\.xp),
                levelBefore: outcome.levelBefore, levelAfter: outcome.levelAfter,
                bag: try bagReadBag(db, for: user), duplicate: false, bestLevelBefore: best
            ))
        }
    }
}

/// The XP behind the level `GET /skills` shows: with the decay forecast on,
/// decay evaluated up to `date` from the source history; otherwise the ledger
/// with the nightly decay rows written so far.
func readShownTotals(of skill: Skill, at date: Date, liveDecay: Bool, in db: Database, for user: UserID,
                     bodyMassResolver: ProjectionBodyMassResolver) throws -> SkillTotals? {
    liveDecay
        ? try readDecayedTotals(at: [date], in: db, for: user, bodyMassResolver: bodyMassResolver)[0][skill]
        : try readTotals(in: db, for: user).first { $0.skill == skill }
}

/// `readShownTotals`, and the highest level the skill has stood at, which the result names.
private func readShownStanding(of skill: Skill, at date: Date, liveDecay: Bool, in db: Database, for user: UserID,
                               bodyMassResolver: ProjectionBodyMassResolver) throws -> (totals: SkillTotals?, best: Int?) {
    if liveDecay {
        let shown = try readDecayedStanding(at: [date], in: db, for: user, bodyMassResolver: bodyMassResolver, keepsBests: true)[0]
        let totals = shown.totals[skill]
        return (totals, totals.flatMap { shown.bestsHeld?.level(of: $0) })
    }
    guard let totals = try readTotals(in: db, for: user).first(where: { $0.skill == skill }) else { return (nil, nil) }
    let hasFaded = totals.level < totals.peakLevel
    return (totals, try hasFaded ? readBestsHeld(of: [skill], for: user, from: db).level(of: totals) : totals.level)
}

public enum SQLiteLampStoreError: Error, Equatable {
    /// A recorded spend whose ledger row is missing: the audit row and the
    /// awards are written together, so this is corruption, not a retry.
    case missingAward(String)
}

/// The XP each lamp of an earlier spend actually paid, read back from the
/// ledger rows it wrote rather than recomputed, which could differ now.
private func storedXPByLamp(
    _ db: Database, grade: LampGrade, spendID: Int64, quantity: Int, for user: UserID
) throws -> [Int] {
    try (1...quantity).map { ordinal in
        let awardID = LampSpend.awardID(grade: grade, spendID: spendID, ordinal: ordinal)
        guard let xp = try Double.fetchOne(
            db,
            sql: "SELECT xp FROM xp_event WHERE user_id = ? AND workout_id = ? AND kind = 'granted'",
            arguments: [user.rawValue, awardID]
        ) else { throw SQLiteLampStoreError.missingAward(awardID) }
        return Int(xp)
    }
}
