import Foundation

/// The odds of finding a skill's pet: one versioned rule, with every number it
/// uses in it.
///
/// `ironroad-app-spec.md`, *Drops → Skill pet*: each of the fifteen skills has
/// a unique pet, and pets have no mechanical effect. The odds read **earned XP
/// only** (spec, *The earned / granted ledger*), never granted XP, muscle
/// memory or decay.
///
/// A session's pets are rolled once, as it is recorded, and a win keeps the
/// chance it won at. No replay rolls again, so a new version changes the
/// sessions recorded after it and nothing before it.
public struct SkillPetRules: Sendable, Equatable {
    enum Shape: Sendable, Equatable {
        /// The chance climbs with progress until the pet is certain.
        case certainAtTheEnd
        /// The same XP gives the same chance at any level, and none makes it
        /// certain.
        case flat
    }

    public let id: Int
    /// v1: the XP that made a pet certain. v2: the XP in which a player finds
    /// one on average.
    public let xpPerPet: Double
    let shape: Shape

    /// - Precondition: `xpPerPet` is finite and strictly positive. Anything
    ///   else would make every chance undefined or trivially wrong, so this
    ///   fails loudly at construction rather than producing a plausible-looking
    ///   curve.
    init(id: Int, xpPerPet: Double, shape: Shape) {
        precondition(xpPerPet.isFinite && xpPerPet > 0)
        self.id = id
        self.xpPerPet = xpPerPet
        self.shape = shape
    }

    private static let levelNinetyNineXP = Double(LevelCurve.xp(forLevel: LevelCurve.maximumLevel))

    /// The rule until 28 December 2026: a straight line that made the pet
    /// certain at level 99. EP2 ruled that out.
    public static let v1 = SkillPetRules(id: 1, xpPerPet: levelNinetyNineXP, shape: .certainAtTheEnd)

    /// No level makes a pet certain (EP2), and a session past level 99 has the
    /// chance the same session has below it. The XP is v1's own, so a skill's
    /// first sessions roll at the odds they always had.
    public static let v2 = SkillPetRules(id: 2, xpPerPet: levelNinetyNineXP, shape: .flat)

    /// What every new session rolls under.
    public static let current = v2
}

/// Pure skill-pet maths. No I/O, no state: every entry point takes the totals
/// it needs and returns a number.
public enum SkillPets {
    /// `F(x)`: the cumulative probability of already owning the pet at peak
    /// earned XP `x`. A non-finite or non-positive `x` reads as 0 rather than
    /// trapping.
    public static func cumulativeProbability(peakEarnedXP: Double, rules: SkillPetRules = .current) -> Double {
        guard peakEarnedXP.isFinite, peakEarnedXP > 0 else { return 0 }
        let share = peakEarnedXP / rules.xpPerPet
        return switch rules.shape {
        case .certainAtTheEnd: min(1, share)
        case .flat: -expm1(-share)
        }
    }

    /// `P` for one session that moves a skill's peak earned XP from `before`
    /// to `after`: `(F(after) − F(before)) / (1 − F(before))`, the chance of
    /// finding the pet now, given that nobody has yet. Splitting a session in
    /// two therefore changes nothing. The flat rule needs only the XP between
    /// the two, so it is worked out from that, and stays exact far past 99.
    ///
    /// 0 for `after <= before` and for non-finite inputs, and under v1 once the
    /// pet was already certain, where the division would be by zero.
    public static func chance(
        peakEarnedXPBefore before: Double, after: Double, rules: SkillPetRules = .current
    ) -> Double {
        guard before.isFinite, after.isFinite, after > before else { return 0 }
        guard rules.shape == .certainAtTheEnd else {
            return cumulativeProbability(peakEarnedXP: after - max(0, before), rules: rules)
        }
        let probabilityBefore = cumulativeProbability(peakEarnedXP: before, rules: rules)
        guard probabilityBefore < 1 else { return 0 }
        let probabilityAfter = cumulativeProbability(peakEarnedXP: after, rules: rules)
        return min(1, max(0, (probabilityAfter - probabilityBefore) / (1 - probabilityBefore)))
    }

    /// The roll decision, pure: wins when `roll < chance`. `roll` must be in
    /// `[0, 1)`; anything else — including NaN, which fails every comparison
    /// — is treated as a miss rather than trapping, so a corrupt roll can
    /// never mint a pet.
    public static func wins(roll: Double, chance: Double) -> Bool {
        guard roll.isFinite, (0..<1).contains(roll) else { return false }
        return roll < chance
    }
}

/// A won pet, as committed beside the award.
public struct WorkoutPetDrop: Sendable, Equatable {
    public let skill: Skill
    public let peakEarnedXPBefore: Double
    public let peakEarnedXPAfter: Double
    public let roll: Double
    public let chance: Double
    public let acquiredAt: Date

    public init(
        skill: Skill,
        peakEarnedXPBefore: Double,
        peakEarnedXPAfter: Double,
        roll: Double,
        chance: Double,
        acquiredAt: Date
    ) {
        self.skill = skill
        self.peakEarnedXPBefore = peakEarnedXPBefore
        self.peakEarnedXPAfter = peakEarnedXPAfter
        self.roll = roll
        self.chance = chance
        self.acquiredAt = acquiredAt
    }
}
