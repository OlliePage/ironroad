import Foundation

/// The four lamp grades (spec, *Lamp grades*), in ascending order, each the
/// bag item the drop tables already award.
public enum LampGrade: String, Codable, Sendable, CaseIterable, Comparable {
    case lesser
    case standard
    case greater
    case radiant

    public var itemID: ItemID { ItemID(rawValue: "lamp_\(rawValue)") }

    public init?(itemID: ItemID) {
        guard let grade = Self.allCases.first(where: { $0.itemID == itemID }) else { return nil }
        self = grade
    }

    public static func < (lhs: LampGrade, rhs: LampGrade) -> Bool {
        allCases.firstIndex(of: lhs)! < allCases.firstIndex(of: rhs)!
    }
}

/// What each grade pays, as a share of the chosen skill's next-level cost.
/// Per mille rather than a percentage so the payout is exact integer
/// arithmetic on the phone and the server alike. The spec's 2/5/10/25 per
/// cent remain open to Ollie's calibration, hence tunable.
public struct LampRules: Codable, Sendable, Equatable {
    public var lesserPerMille: Int
    public var standardPerMille: Int
    public var greaterPerMille: Int
    public var radiantPerMille: Int

    public init(lesserPerMille: Int, standardPerMille: Int, greaterPerMille: Int, radiantPerMille: Int) {
        self.lesserPerMille = lesserPerMille
        self.standardPerMille = standardPerMille
        self.greaterPerMille = greaterPerMille
        self.radiantPerMille = radiantPerMille
    }

    public static let `default` = LampRules(
        lesserPerMille: 20, standardPerMille: 50, greaterPerMille: 100, radiantPerMille: 250
    )

    public func perMille(for grade: LampGrade) -> Int {
        switch grade {
        case .lesser: lesserPerMille
        case .standard: standardPerMille
        case .greater: greaterPerMille
        case .radiant: radiantPerMille
        }
    }

    public enum ValidationError: Error, Equatable {
        case perMilleOutOfRange(LampGrade)
    }

    /// A share of zero would spend a lamp for nothing; above a whole level
    /// is outside anything the spec contemplates.
    public func validate() throws(ValidationError) {
        for grade in LampGrade.allCases where !(1...1_000).contains(perMille(for: grade)) {
            throw .perMilleOutOfRange(grade)
        }
    }
}

/// Wire-facing constants for `POST /bag/lamps/spend`.
public enum LampSpendConstants {
    /// The most lamps one request rubs. Lamps stack without a cap, so this is
    /// a request-size bound, the same figure the shop uses, not a game rule.
    public static let maximumQuantity = 1_000

    public static let requestIDPrefix = "lamp-"

    /// A lowercase UUID prefixed with `lamp-`, anchored `\A…\z` for the
    /// reason `ShopConstants.transactionIDPattern` gives: `$` would accept a
    /// trailing newline and mint a second spend under what looks like the
    /// same id.
    public static let requestIDPattern =
        #"\A"# + NSRegularExpression.escapedPattern(for: requestIDPrefix)
            + #"[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\z"#

    public static func isValidRequestID(_ id: String) -> Bool {
        guard let match = id.range(of: requestIDPattern, options: .regularExpression) else { return false }
        return match == id.startIndex..<id.endIndex
    }
}

/// The lamp rule (spec, *Lamp grades*; decision 3). A lamp pays its grade's
/// share of the chosen skill's next-level cost at the moment it is rubbed.
/// A batch is lamps rubbed one after another, never one merged lamp, so a
/// lamp rubbed after the batch crosses a level is priced at the new, dearer
/// level.
///
/// Priced from the current level only, never from a session: Ollie withdrew
/// the spec's session term on 2026-09-23 ("Okay not based on a session, but
/// the current level. That's how OSRS works.").
public enum LampSpend {
    public struct Lamp: Sendable, Equatable {
        public let xp: Int
        public let levelBefore: Int
        public let levelAfter: Int

        public init(xp: Int, levelBefore: Int, levelAfter: Int) {
            self.xp = xp
            self.levelBefore = levelBefore
            self.levelAfter = levelAfter
        }
    }

    public struct Outcome: Sendable, Equatable {
        public let lamps: [Lamp]
        public let totalXPBefore: Double

        public var xp: Int { lamps.reduce(0) { $0 + $1.xp } }
        public var totalXPAfter: Double { totalXPBefore + Double(xp) }
        public var levelBefore: Int { lamps.first?.levelBefore ?? LampSpend.level(forTotalXP: totalXPBefore) }
        public var levelAfter: Int { lamps.last?.levelAfter ?? levelBefore }
    }

    public enum Refusal: Error, Equatable, Sendable {
        case invalidQuantity
        /// Rubbing a lamp on a skill already at 99 would waste it, so the
        /// whole batch is refused instead (plan `[ASSUMPTION]` 4).
        case skillAtMaximumLevel
    }

    /// The level a skill holding `totalXP` is at, as `SkillTotals.level`
    /// reads it: an empty, negative or unreadable total is level 1.
    public static func level(forTotalXP totalXP: Double) -> Int {
        guard !totalXP.isNaN else { return LevelCurve.minimumLevel }
        return SkillTotals.level(forTotal: totalXP)
    }

    /// The XP one lamp pays on a skill holding `totalXP`, or nil when the
    /// skill is at 99 and the lamp would be wasted. Rounded up to whole XP,
    /// so four Radiant lamps are always a whole level and a batch of cheaper
    /// lamps never pays less than their shares add up to.
    public static func xp(for grade: LampGrade, atTotalXP totalXP: Double, rules: LampRules) -> Int? {
        let level = level(forTotalXP: totalXP)
        guard level < LevelCurve.maximumLevel else { return nil }
        let nextLevelCost = LevelCurve.xp(forLevel: level + 1) - LevelCurve.xp(forLevel: level)
        return (nextLevelCost * rules.perMille(for: grade) + 999) / 1_000
    }

    public static func spend(
        grade: LampGrade, quantity: Int, atTotalXP totalXP: Double, rules: LampRules
    ) -> Result<Outcome, Refusal> {
        guard (1...LampSpendConstants.maximumQuantity).contains(quantity) else { return .failure(.invalidQuantity) }
        let start = totalXP.isNaN ? 0 : max(0, totalXP)
        var running = start
        var lamps: [Lamp] = []
        for _ in 0..<quantity {
            guard let xp = xp(for: grade, atTotalXP: running, rules: rules) else {
                return .failure(.skillAtMaximumLevel)
            }
            let before = level(forTotalXP: running)
            running += Double(xp)
            lamps.append(Lamp(xp: xp, levelBefore: before, levelAfter: level(forTotalXP: running)))
        }
        return .success(Outcome(lamps: lamps, totalXPBefore: start))
    }

    /// How many lamps of `grade` can be rubbed on a skill holding `totalXP`
    /// before one would land on a level-99 skill, capped at `limit`.
    public static func maximumUsable(grade: LampGrade, atTotalXP totalXP: Double, limit: Int, rules: LampRules) -> Int {
        var running = totalXP.isNaN ? 0 : max(0, totalXP)
        var usable = 0
        while usable < limit, let xp = xp(for: grade, atTotalXP: running, rules: rules) {
            running += Double(xp)
            usable += 1
        }
        return usable
    }

    /// The `xp_award` id for one lamp of one spend. `xp_award` ids are
    /// global rather than per account, so the spend's own row id keeps them
    /// unique; the grade leads so the skill ledger can name the lamp.
    public static func awardID(grade: LampGrade, spendID: Int64, ordinal: Int) -> String {
        "\(grade.itemID.rawValue):\(spendID):\(ordinal)"
    }

    public static func grade(fromAwardID id: String) -> LampGrade? {
        let parts = id.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 3, Int64(parts[1]) != nil, Int(parts[2]) != nil else { return nil }
        return LampGrade(itemID: ItemID(rawValue: String(parts[0])))
    }
}

/// `POST /bag/lamps/spend`'s body: rub `quantity` lamps of `itemID` on
/// `skill`. `requestID` makes a retry safe (`LampSpendConstants`).
public struct LampSpendRequest: Codable, Sendable, Equatable {
    public let requestID: String
    public let itemID: String
    public let skill: Skill
    public let quantity: Int

    public init(requestID: String, itemID: String, skill: Skill, quantity: Int) {
        self.requestID = requestID
        self.itemID = itemID
        self.skill = skill
        self.quantity = quantity
    }
}

/// What a spend paid, lamp by lamp, whether this call recorded it or
/// replayed an identical earlier one.
public struct LampSpendResponse: Codable, Sendable, Equatable {
    public let requestID: String
    public let itemID: String
    public let skill: Skill
    public let quantity: Int
    public let xpByLamp: [Int]
    public let xp: Int
    public let levelBefore: Int
    public let levelAfter: Int
    public let bag: BagPayload
    public let duplicate: Bool
    /// The skill's best before this spend: a level up to it was held before
    /// and lost. Nil from an older server, and for a replay.
    public let bestLevelBefore: Int?

    public init(
        requestID: String, itemID: String, skill: Skill, quantity: Int, xpByLamp: [Int],
        levelBefore: Int, levelAfter: Int, bag: BagPayload, duplicate: Bool, bestLevelBefore: Int? = nil
    ) {
        self.bestLevelBefore = bestLevelBefore
        self.requestID = requestID
        self.itemID = itemID
        self.skill = skill
        self.quantity = quantity
        self.xpByLamp = xpByLamp
        self.xp = xpByLamp.reduce(0, +)
        self.levelBefore = levelBefore
        self.levelAfter = levelAfter
        self.bag = bag
        self.duplicate = duplicate
    }
}
