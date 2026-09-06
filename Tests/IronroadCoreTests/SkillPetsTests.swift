import Foundation
import Testing

@testable import IronroadCore

@Suite("Skill pets")
struct SkillPetsTests {

    @Test("The default xpForCertainty is exactly the level-99 XP")
    func xpForCertaintyIsLevel99() {
        #expect(
            SkillPetConstants.default.xpForCertainty
                == Double(LevelCurve.xp(forLevel: LevelCurve.maximumLevel))
        )
    }

    /// The spec's table, within one decimal place of a percentage. Computed
    /// from the real `LevelCurve`, not hand-typed XP figures.
    @Test("F at the XP of levels 50, 70, 80, 90, 92, 97, 99 matches the spec's table")
    func cumulativeProbabilityTable() {
        let table: [(level: Int, expectedPercent: Double)] = [
            (50, 0.8),
            (70, 5.7),
            (80, 15.2),
            (90, 41.0),
            (92, 50.0),
            (97, 82.0),
            (99, 100.0)
        ]
        for (level, expectedPercent) in table {
            let xp = Double(LevelCurve.xp(forLevel: level))
            let probability = SkillPets.cumulativeProbability(peakEarnedXP: xp)
            let roundedPercent = (probability * 1_000).rounded() / 10
            #expect(
                abs(roundedPercent - expectedPercent) < 0.05,
                "level \(level): expected \(expectedPercent)%, got \(roundedPercent)%"
            )
        }
    }

    @Test("F is clamped to [0, 1] and 0 for non-finite or non-positive x")
    func cumulativeProbabilityIsClamped() {
        #expect(SkillPets.cumulativeProbability(peakEarnedXP: 0) == 0)
        #expect(SkillPets.cumulativeProbability(peakEarnedXP: -1) == 0)
        #expect(SkillPets.cumulativeProbability(peakEarnedXP: .nan) == 0)
        #expect(SkillPets.cumulativeProbability(peakEarnedXP: .infinity) == 0)
        #expect(
            SkillPets.cumulativeProbability(
                peakEarnedXP: SkillPetConstants.default.xpForCertainty * 2
            ) == 1
        )
    }

    @Test("A session that reaches 99 has chance == 1 regardless of before")
    func reachingCertaintyIsAlwaysAWin() {
        let certainty = SkillPetConstants.default.xpForCertainty
        for before in [0.0, 1.0, certainty / 2, certainty - 1] {
            #expect(
                SkillPets.chance(peakEarnedXPBefore: before, after: certainty) == 1,
                "before \(before)"
            )
        }
    }

    @Test("chance is 0 for after <= before, non-finite inputs, and before >= xpForCertainty")
    func chanceIsZeroInDegenerateCases() {
        let certainty = SkillPetConstants.default.xpForCertainty
        #expect(SkillPets.chance(peakEarnedXPBefore: 100, after: 100) == 0)
        #expect(SkillPets.chance(peakEarnedXPBefore: 100, after: 50) == 0)
        #expect(SkillPets.chance(peakEarnedXPBefore: .nan, after: 100) == 0)
        #expect(SkillPets.chance(peakEarnedXPBefore: 0, after: .nan) == 0)
        #expect(SkillPets.chance(peakEarnedXPBefore: .infinity, after: .infinity + 1) == 0)
        #expect(SkillPets.chance(peakEarnedXPBefore: certainty, after: certainty + 1) == 0)
        #expect(SkillPets.chance(peakEarnedXPBefore: certainty * 2, after: certainty * 3) == 0)
    }

    /// This is what makes the running, one-roll-per-session probability
    /// exact: the chance of *not* winning across two consecutive sessions
    /// equals the chance of not winning across the combined session.
    @Test("Telescoping: for a < m < b, (1 - P(a→b)) == (1 - P(a→m)) × (1 - P(m→b))")
    func telescopingProperty() {
        let certainty = SkillPetConstants.default.xpForCertainty
        let triples: [(a: Double, m: Double, b: Double)] = [
            (0, certainty / 4, certainty / 2),
            (1_000, 500_000, 4_000_000),
            (certainty / 3, certainty / 2, certainty * 0.9),
            (0, 1, 2)
        ]
        for (a, m, b) in triples {
            let combined = 1 - SkillPets.chance(peakEarnedXPBefore: a, after: b)
            let first = 1 - SkillPets.chance(peakEarnedXPBefore: a, after: m)
            let second = 1 - SkillPets.chance(peakEarnedXPBefore: m, after: b)
            #expect(abs(combined - first * second) < 1e-12, "a=\(a) m=\(m) b=\(b)")
        }
    }

    @Test("wins compares roll against chance, with roll 1 or NaN a miss")
    func winsDecidesCorrectly() {
        #expect(SkillPets.wins(roll: 0.1, chance: 0.5) == true)
        #expect(SkillPets.wins(roll: 0.5, chance: 0.5) == false)
        #expect(SkillPets.wins(roll: 0.9, chance: 0.5) == false)
        #expect(SkillPets.wins(roll: 0, chance: 0.0001) == true)
        #expect(SkillPets.wins(roll: 1, chance: 1) == false)
        #expect(SkillPets.wins(roll: .nan, chance: 1) == false)
        #expect(SkillPets.wins(roll: -0.1, chance: 1) == false)
    }

    @Test("SkillPetPayload and SkillPetsPayload round-trip through JSON")
    func payloadRoundTrips() throws {
        let payload = SkillPetsPayload(
            pets: Skill.allCases.map { skill in
                SkillPetPayload(
                    skill: skill.rawValue,
                    owned: skill == .chest,
                    acquiredAt: skill == .chest ? Date(timeIntervalSince1970: 1_700_000_000) : nil,
                    sourceWorkoutID: skill == .chest ? "w1" : nil,
                    cumulativeProbability: skill == .chest ? 1 : 0.05
                )
            },
            owned: 1
        )

        let encoder = JSONEncoder()
        let decoder = JSONDecoder()
        let data = try encoder.encode(payload)
        let decoded = try decoder.decode(SkillPetsPayload.self, from: data)
        #expect(decoded == payload)
        #expect(decoded.pets.count == Skill.allCases.count)
        #expect(decoded.owned == 1)
    }
}
