import Foundation
import Testing

@testable import IronroadCore

@Suite("Muscle memory")
struct MuscleMemoryTests {

    /// The peak level every threshold test is built around; real curve
    /// numbers, not a made-up threshold.
    private let peakLevel = 50
    private var threshold: Double { Double(LevelCurve.xp(forLevel: peakLevel)) }

    @Test("Default rules are the spec's 2×")
    func defaultRulesMatchSpec() {
        #expect(MuscleMemory.Rules.default == MuscleMemory.Rules(multiplier: 2))
    }

    @Test("At or above peak the mechanic is silent: bonus is 0")
    func atPeakNoBonus() {
        // Exactly at the threshold: nothing to regain.
        #expect(MuscleMemory.bonus(baseXP: 500, total: threshold, peakLevel: peakLevel) == 0)
        // Above it: still nothing.
        #expect(MuscleMemory.bonus(baseXP: 500, total: threshold + 1, peakLevel: peakLevel) == 0)
        #expect(MuscleMemory.bonus(baseXP: 500, total: threshold * 2, peakLevel: peakLevel) == 0)
    }

    @Test("Well below peak, a small session pays the whole multiplier: bonus == (m − 1) × base")
    func smallSessionWellBelowPeak() {
        let baseXP = 120.0
        let total = threshold - 10_000
        let bonus = MuscleMemory.bonus(baseXP: baseXP, total: total, peakLevel: peakLevel)
        #expect(bonus == (2 - 1) * baseXP)
        #expect(bonus == 120)
    }

    @Test("Crossing the threshold: only the part that fills the gap is doubled, the remainder pays 1×")
    func crossingTheThreshold() {
        // 100 below the threshold with 80 base XP: 50 of the base fills the
        // 100 gap at 2×, the other 30 pays 1× and lands 30 past the peak.
        let total = threshold - 100
        let baseXP = 80.0
        let bonus = MuscleMemory.bonus(baseXP: baseXP, total: total, peakLevel: peakLevel)
        #expect(bonus == 50)
        #expect(total + baseXP + bonus == threshold + 30)
    }

    @Test("Multiplier 1 switches the mechanic off; multiplier 3 pays 2× base as bonus while below")
    func multiplierScales() {
        let total = threshold - 10_000
        let off = MuscleMemory.Rules(multiplier: 1)
        #expect(MuscleMemory.bonus(baseXP: 100, total: total, peakLevel: peakLevel, rules: off) == 0)

        let triple = MuscleMemory.Rules(multiplier: 3)
        #expect(MuscleMemory.bonus(baseXP: 100, total: total, peakLevel: peakLevel, rules: triple) == 200)

        // Crossing under 3×: gap 300, base 150 → 100 doubled (×3 = 300 fills
        // the gap), bonus 200, remainder 50 lands past the peak.
        let crossing = MuscleMemory.bonus(
            baseXP: 150, total: threshold - 300, peakLevel: peakLevel, rules: triple
        )
        #expect(crossing == 200)
        #expect((threshold - 300) + 150 + crossing == threshold + 50)
    }

    @Test("validate rejects multipliers below 1 and non-finite ones, accepts 1 and 2")
    func validateRejectsBadMultipliers() throws {
        for bad in [0.5, 0, -1, .nan, .infinity] as [Double] {
            let rules = MuscleMemory.Rules(multiplier: bad)
            #expect(throws: MuscleMemory.RulesError.self) {
                try MuscleMemory.validate(rules)
            }
        }
        // The thrown value names the offending multiplier.
        #expect(throws: MuscleMemory.RulesError.invalidMultiplier(0.5)) {
            try MuscleMemory.validate(MuscleMemory.Rules(multiplier: 0.5))
        }
        try MuscleMemory.validate(MuscleMemory.Rules(multiplier: 1))
        try MuscleMemory.validate(MuscleMemory.Rules(multiplier: 2))
        try MuscleMemory.validate(.default)
    }

    @Test("bonus() with an invalid multiplier returns 0 rather than trapping")
    func invalidMultiplierDegradesToNoBonus() {
        let total = threshold - 10_000
        for bad in [0.5, 0, -1, .nan, .infinity, -.infinity] as [Double] {
            let rules = MuscleMemory.Rules(multiplier: bad)
            #expect(MuscleMemory.bonus(baseXP: 100, total: total, peakLevel: peakLevel, rules: rules) == 0)
        }
    }

    @Test("Non-finite or non-positive inputs produce no bonus")
    func nonFiniteInputs() {
        let total = threshold - 10_000
        #expect(MuscleMemory.bonus(baseXP: .nan, total: total, peakLevel: peakLevel) == 0)
        #expect(MuscleMemory.bonus(baseXP: .infinity, total: total, peakLevel: peakLevel) == 0)
        #expect(MuscleMemory.bonus(baseXP: -50, total: total, peakLevel: peakLevel) == 0)
        #expect(MuscleMemory.bonus(baseXP: 0, total: total, peakLevel: peakLevel) == 0)
        #expect(MuscleMemory.bonus(baseXP: 100, total: .nan, peakLevel: peakLevel) == 0)
        #expect(MuscleMemory.bonus(baseXP: 100, total: .infinity, peakLevel: peakLevel) == 0)
        #expect(MuscleMemory.bonus(baseXP: 100, total: -.infinity, peakLevel: peakLevel) == 0)
    }

    @Test("peakLevel outside the curve is clamped, not trapped")
    func peakLevelIsClamped() {
        // Level 0 clamps to 1, whose threshold is 0: nothing to regain.
        #expect(MuscleMemory.bonus(baseXP: 100, total: 0, peakLevel: 0) == 0)
        #expect(MuscleMemory.bonus(baseXP: 100, total: 0, peakLevel: Int.min) == 0)

        // Level 150 clamps to 99 and behaves exactly as 99.
        let at99 = MuscleMemory.bonus(baseXP: 100, total: 0, peakLevel: 99)
        #expect(MuscleMemory.bonus(baseXP: 100, total: 0, peakLevel: 150) == at99)
        #expect(MuscleMemory.bonus(baseXP: 100, total: 0, peakLevel: Int.max) == at99)
        #expect(at99 == 100)
    }

    @Test("The spec's shape: a skill that fell from 50 to 45 regains 50 with half the base XP")
    func regainsPeakWithHalfTheBase() {
        let fallenTo = Double(LevelCurve.xp(forLevel: 45))
        let needed = (threshold - fallenTo) / 2
        let bonus = MuscleMemory.bonus(baseXP: needed, total: fallenTo, peakLevel: peakLevel)
        #expect(bonus == needed)
        #expect(abs((fallenTo + needed + bonus) - threshold) < 1e-9)
        #expect(LevelCurve.level(forXP: Int((fallenTo + needed + bonus).rounded(.down))) == peakLevel)
    }

    @Test("bonusBySkill omits zero-bonus skills and matches bonus() per skill")
    func bonusBySkillMatchesBonus() {
        let below = threshold - 10_000
        let baseXPBySkill: [Skill: Double] = [
            .chest: 100,      // below peak: bonus 100
            .back: 100,       // at peak: omitted
            .endurance: 80,   // crossing, 100 below: bonus 50
            .quads: 0,        // no base XP: omitted
            .calves: 50,      // no history entry: omitted
        ]
        let totals: [Skill: (total: Double, peakLevel: Int)] = [
            .chest: (total: below, peakLevel: peakLevel),
            .back: (total: threshold, peakLevel: peakLevel),
            .endurance: (total: threshold - 100, peakLevel: peakLevel),
            .quads: (total: below, peakLevel: peakLevel),
            .prayer: (total: below, peakLevel: peakLevel), // no base XP this session: omitted
        ]

        let result = MuscleMemory.bonusBySkill(baseXPBySkill: baseXPBySkill, totals: totals)
        #expect(Set(result.keys) == Set([.chest, .endurance]))
        #expect(result[.chest] == 100)
        #expect(result[.endurance] == 50)

        for (skill, amount) in result {
            let history = totals[skill]!
            #expect(amount == MuscleMemory.bonus(
                baseXP: baseXPBySkill[skill]!, total: history.total, peakLevel: history.peakLevel
            ))
        }
    }

    @Test("bonusBySkill honours the rules it is given")
    func bonusBySkillUsesRules() {
        let below = threshold - 10_000
        let totals: [Skill: (total: Double, peakLevel: Int)] = [
            .chest: (total: below, peakLevel: peakLevel)
        ]
        let off = MuscleMemory.bonusBySkill(
            baseXPBySkill: [.chest: 100], totals: totals, rules: MuscleMemory.Rules(multiplier: 1)
        )
        #expect(off.isEmpty)
        let triple = MuscleMemory.bonusBySkill(
            baseXPBySkill: [.chest: 100], totals: totals, rules: MuscleMemory.Rules(multiplier: 3)
        )
        #expect(triple == [.chest: 200])
    }
}
