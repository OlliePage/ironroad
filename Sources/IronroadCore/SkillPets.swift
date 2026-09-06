import Foundation

/// Every number the skill-pet curve uses, in one place.
///
/// `ironroad-app-spec.md`, *Drops → Skill pet*: each of the fifteen skills has
/// a unique pet whose ownership becomes certain at level 99. The curve reads
/// **earned XP only** (spec, *The earned / granted ledger*), never granted
/// XP, muscle memory or decay, and pets have no mechanical effect.
public struct SkillPetConstants: Sendable, Equatable {
    /// XP at which owning the pet is certain: the level-99 XP.
    public var xpForCertainty: Double

    /// - Precondition: `xpForCertainty` is finite and strictly positive. A
    ///   non-positive or non-finite value would make every chance either
    ///   undefined or trivially wrong, so this fails loudly at construction
    ///   rather than producing a plausible-looking curve.
    public init(
        xpForCertainty: Double = Double(LevelCurve.xp(forLevel: LevelCurve.maximumLevel))
    ) {
        precondition(xpForCertainty.isFinite && xpForCertainty > 0)
        self.xpForCertainty = xpForCertainty
    }

    public static let `default` = SkillPetConstants()
}

/// Pure skill-pet maths. No I/O, no state: every entry point takes the totals
/// it needs and returns a number.
public enum SkillPets {
    /// `F(x)`: the cumulative probability of already owning the pet at peak
    /// earned XP `x`. Clamped to `[0, 1]`; a non-finite or non-positive `x`
    /// reads as 0 rather than trapping.
    public static func cumulativeProbability(
        peakEarnedXP: Double,
        constants: SkillPetConstants = .default
    ) -> Double {
        guard peakEarnedXP.isFinite, peakEarnedXP > 0 else { return 0 }
        return min(1, peakEarnedXP / constants.xpForCertainty)
    }

    /// `P` for one session that moves a skill's peak earned XP from `before`
    /// to `after`: the conditional form `(F(after) − F(before)) / (1 −
    /// F(before))` — "given the pet is not already certain, how much of the
    /// remaining distance to certainty does this session cover".
    ///
    /// `F(before) == 1` would divide by zero; the pet would already be
    /// certain (and, in practice, already owned) at that point, so 0 is the
    /// safe answer. 0 also for `after <= before` and for non-finite inputs.
    public static func chance(
        peakEarnedXPBefore before: Double,
        after: Double,
        constants: SkillPetConstants = .default
    ) -> Double {
        guard before.isFinite, after.isFinite, after > before else { return 0 }
        let probabilityBefore = cumulativeProbability(peakEarnedXP: before, constants: constants)
        guard probabilityBefore < 1 else { return 0 }
        let probabilityAfter = cumulativeProbability(peakEarnedXP: after, constants: constants)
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
