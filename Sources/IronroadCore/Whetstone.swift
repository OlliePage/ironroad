import Foundation

/// The Whetstone (spec, *The Whetstone*; plan `2026-12-22-next-features/whetstone.md`).
/// Used on one skill, it pays that skill's earned XP a second time, session by
/// session, until half a level has been paid.
///
/// Every number it turns on is in this one place.
public enum Whetstone {
    public static let itemID: ItemID = "whetstone"

    /// A session finds one with the chance its earned XP bears to this: the
    /// whole of level 99. So one turns up for every 13 million XP on average,
    /// never sooner by training little and often.
    public static let xpPerStone = LevelCurve.xp(forLevel: LevelCurve.maximumLevel)

    /// What a stone holds when it is used on a skill at `totalXP`: half the
    /// cost of that skill's next level, rounded up. Nil at 99, where there is
    /// no next level and the stone would be wasted.
    public static func charge(atTotalXP totalXP: Double) -> Int? {
        let level = LampSpend.level(forTotalXP: totalXP)
        guard level < LevelCurve.maximumLevel else { return nil }
        return (LevelCurve.xp(forLevel: level + 1) - LevelCurve.xp(forLevel: level) + 1) / 2
    }

    /// The chance that a session finds one, from all it earned before Energy.
    public static func chance(earnedXP: Double) -> Double {
        guard earnedXP.isFinite, earnedXP > 0 else { return 0 }
        return min(1, earnedXP / Double(xpPerStone))
    }

    /// A stored chance judged again for a session whose base XP has been
    /// corrected. The roll itself is never drawn a second time.
    public static func chance(_ chance: Double, storedBaseXP: Double, correctedBaseXP: Double) -> Double {
        guard chance > 0, storedBaseXP > 0, correctedBaseXP > 0 else { return 0 }
        return min(1, chance * correctedBaseXP / storedBaseXP)
    }

    /// What one session draws from a stone with `left` in it. `earnedXP` is
    /// what the session earned in the stone's skill after Energy, and
    /// `boosts` the weekend, comeback and drink factors already inside it: a
    /// bonus is not doubled, and uses up none of the stone.
    public static func bonus(earnedXP: Double, boosts: Double, left: Double) -> Double {
        guard earnedXP.isFinite, earnedXP > 0, boosts.isFinite, boosts > 0, left > 0 else { return 0 }
        return min(left, earnedXP / boosts)
    }

    /// The `xp_award` id for what one stone pays one session. `use` is the
    /// row the stone's use was recorded in, so no two stones share an id.
    public static func awardID(use: Int64, sessionID: String) -> String {
        "\(itemID.rawValue):\(use):\(sessionID)"
    }

    /// The use and the session an award id names, or nil when it is not a
    /// stone's. A session id may hold a colon of its own.
    public static func parse(awardID: String) -> (use: Int64, sessionID: String)? {
        let parts = awardID.split(separator: ":", maxSplits: 2, omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0] == itemID.rawValue, let use = Int64(parts[1]), !parts[2].isEmpty else { return nil }
        return (use, String(parts[2]))
    }

    public static let requestIDPrefix = "whetstone-"

    /// Anchored `\A…\z` for the reason `LampSpendConstants` gives.
    public static func isValidRequestID(_ id: String) -> Bool {
        let pattern = #"\A"# + requestIDPrefix + #"[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\z"#
        return id.range(of: pattern, options: .regularExpression) == id.startIndex..<id.endIndex
    }

    /// The most sessions `GET /bag/whetstones` lists, newest first.
    public static let maximumPaymentsListed = 100

    // MARK: Words

    /// What the bag's button says.
    public static let verb = "Use"

    public static func usedMessage(on skill: Skill, charge: Int) -> String {
        "\(skill.displayName) earns double XP until the Whetstone has added \(grouped(charge)) XP."
    }

    /// How much a stone at work has still to add, never shown as nothing.
    public static func leftMessage(_ left: Double) -> String { "\(grouped(max(1, Int(left.rounded(.up))))) XP left" }

    /// What the plan says of a session's XP while a stone is at work.
    public static func forecastMessage(_ xp: Double) -> String { "Includes \(grouped(max(1, Int(xp.rounded())))) XP from your Whetstone." }

    public static func alreadyAtWorkMessage(on skill: Skill) -> String {
        "\(skill.displayName) already has a Whetstone at work. Wait until it is used up, or pick another skill."
    }

    public static func skillAtMaximumLevelMessage(on skill: Skill) -> String {
        "\(skill.displayName) is already level 99, so a Whetstone would do nothing for it."
    }

    /// A line for the wording rules to read (`DisplayCopyRegistry`).
    public static func sampleStrings() -> [String] {
        [verb, usedMessage(on: .chest, charge: 413_472), leftMessage(413_472), forecastMessage(4_250), alreadyAtWorkMessage(on: .chest),
         skillAtMaximumLevelMessage(on: .chest), XPForecast.Assumption.whetstone.copy]
    }

    private static func grouped(_ value: Int) -> String {
        value.formatted(.number.locale(Locale(identifier: "en_GB")))
    }
}

/// `POST /bag/whetstones/use`'s body: use one stone on `skill`. `requestID`
/// makes a retry safe (`Whetstone.isValidRequestID`).
public struct WhetstoneUseRequest: Codable, Sendable, Equatable {
    public let requestID: String
    public let skill: Skill

    public init(requestID: String, skill: Skill) {
        self.requestID = requestID
        self.skill = skill
    }
}

/// The stone now at work and the bag without it, whether this call used it or
/// an identical earlier one did.
public struct WhetstoneUseResponse: Codable, Sendable, Equatable {
    public let requestID: String
    public let stone: WhetstoneAtWork
    public let bag: BagPayload
    public let duplicate: Bool

    public init(requestID: String, stone: WhetstoneAtWork, bag: BagPayload, duplicate: Bool) {
        self.requestID = requestID
        self.stone = stone
        self.bag = bag
        self.duplicate = duplicate
    }
}

/// One used stone.
public struct WhetstoneAtWork: Codable, Sendable, Equatable {
    public let skill: Skill
    /// The level the skill was at when the stone was used, which set `charge`.
    public let level: Int
    /// The bonus XP it held when used.
    public let charge: Int
    /// The bonus XP it has still to pay. Zero when it is finished.
    public let left: Double
    public let usedAt: Date

    public init(skill: Skill, level: Int, charge: Int, left: Double, usedAt: Date) {
        self.skill = skill
        self.level = level
        self.charge = charge
        self.left = left
        self.usedAt = usedAt
    }
}

/// What stones added to one entry in the Log.
public struct WhetstonePayment: Codable, Sendable, Equatable {
    /// The Log entry that shows the session: the gym workout, when an activity
    /// is kept inside one.
    public let workoutID: String
    public let skill: Skill
    public let xp: Double
    public let paidAt: Date

    public init(workoutID: String, skill: Skill, xp: Double, paidAt: Date) {
        self.workoutID = workoutID
        self.skill = skill
        self.xp = xp
        self.paidAt = paidAt
    }
}

/// `GET /bag/whetstones`.
public struct WhetstonesPayload: Codable, Sendable, Equatable {
    /// Whether a stone in the bag can be used now. A stone already at work
    /// goes on paying either way.
    public let canUse: Bool
    /// The stones with something left to pay, one to a skill at most.
    public let atWork: [WhetstoneAtWork]
    /// Newest first, `Whetstone.maximumPaymentsListed` at most.
    public let payments: [WhetstonePayment]

    public init(canUse: Bool, atWork: [WhetstoneAtWork], payments: [WhetstonePayment]) {
        self.canUse = canUse
        self.atWork = atWork
        self.payments = payments
    }

    public func stone(on skill: Skill) -> WhetstoneAtWork? { atWork.first { $0.skill == skill } }
}
