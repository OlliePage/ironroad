import Foundation
import Testing

@testable import IronroadCore

@Suite("Skill pets")
struct SkillPetsTests {

    private let xp99 = Double(LevelCurve.xp(forLevel: LevelCurve.maximumLevel))

    @Test("New sessions roll under the rule that never makes a pet certain")
    func currentRule() {
        #expect(SkillPetRules.current == .v2)
        #expect(SkillPetRules.v2.xpPerPet == xp99)
    }

    /// The spec's table, to a tenth of a percentage point, from the real
    /// `LevelCurve` rather than hand-typed XP.
    @Test("The chance of having the pet at levels 50 to 99 matches the spec's table")
    func cumulativeProbabilityTable() {
        let table: [(level: Int, percent: Double)] = [
            (50, 0.8), (70, 5.5), (80, 14.1), (90, 33.6), (92, 39.3), (97, 56.0), (99, 63.2)
        ]
        for (level, percent) in table {
            let probability = SkillPets.cumulativeProbability(peakEarnedXP: Double(LevelCurve.xp(forLevel: level)))
            let rounded = (probability * 1_000).rounded() / 10
            #expect(abs(rounded - percent) < 0.05, "level \(level): expected \(percent)%, got \(rounded)%")
        }
    }

    @Test("Nothing makes a pet certain: not reaching 99, and not twenty times its XP")
    func neverCertain() {
        #expect(SkillPets.cumulativeProbability(peakEarnedXP: xp99 * 20) < 1)
        for before in [0.0, 1.0, xp99 / 2, xp99 - 1] {
            #expect(SkillPets.chance(peakEarnedXPBefore: before, after: xp99) < 0.64, "before \(before)")
        }
    }

    @Test("A session past 99 has the chance the same session has at the start")
    func sameChanceAtEveryLevel() {
        let session = 25_000.0
        let first = SkillPets.chance(peakEarnedXPBefore: 0, after: session)
        #expect(first > 0)
        for before in [1_000.0, xp99 / 2, xp99, xp99 * 3] {
            let chance = SkillPets.chance(peakEarnedXPBefore: before, after: before + session)
            #expect(abs(chance - first) < 1e-12, "before \(before)")
        }
    }

    @Test("A skill's first sessions roll at the odds they had under the old rule")
    func startsWhereTheOldRuleDid() {
        for session in [100.0, 1_250, 20_000] {
            let old = SkillPets.chance(peakEarnedXPBefore: 0, after: session, rules: .v1)
            let new = SkillPets.chance(peakEarnedXPBefore: 0, after: session)
            #expect(abs(new - old) / old < 0.001, "a session of \(session) XP")
        }
    }

    @Test("The old rule still says what it said: certain at 99, and nothing after it")
    func oldRule() {
        #expect(SkillPets.cumulativeProbability(peakEarnedXP: xp99 / 2, rules: .v1) == 0.5)
        #expect(SkillPets.cumulativeProbability(peakEarnedXP: xp99 * 2, rules: .v1) == 1)
        #expect(SkillPets.chance(peakEarnedXPBefore: xp99 - 1, after: xp99, rules: .v1) == 1)
        #expect(SkillPets.chance(peakEarnedXPBefore: xp99, after: xp99 + 1, rules: .v1) == 0)
    }

    @Test("No XP, no chance, under either rule", arguments: [SkillPetRules.v1, .v2])
    func degenerateCases(rules: SkillPetRules) {
        for xp in [0, -1, Double.nan, .infinity] {
            #expect(SkillPets.cumulativeProbability(peakEarnedXP: xp, rules: rules) == 0)
        }
        #expect(SkillPets.chance(peakEarnedXPBefore: 100, after: 100, rules: rules) == 0)
        #expect(SkillPets.chance(peakEarnedXPBefore: 100, after: 50, rules: rules) == 0)
        #expect(SkillPets.chance(peakEarnedXPBefore: .nan, after: 100, rules: rules) == 0)
        #expect(SkillPets.chance(peakEarnedXPBefore: 0, after: .nan, rules: rules) == 0)
        #expect(SkillPets.chance(peakEarnedXPBefore: .infinity, after: .infinity, rules: rules) == 0)
    }

    /// The chance of *not* finding it across two sessions in a row is the
    /// chance of not finding it across the two as one.
    @Test("Splitting a session in two changes nothing", arguments: [SkillPetRules.v1, .v2])
    func splittingChangesNothing(rules: SkillPetRules) {
        let triples: [(a: Double, m: Double, b: Double)] = [
            (0, xp99 / 4, xp99 / 2), (1_000, 500_000, 4_000_000), (xp99 / 3, xp99 / 2, xp99 * 0.9), (0, 1, 2)
        ]
        for (a, m, b) in triples {
            let combined = 1 - SkillPets.chance(peakEarnedXPBefore: a, after: b, rules: rules)
            let first = 1 - SkillPets.chance(peakEarnedXPBefore: a, after: m, rules: rules)
            let second = 1 - SkillPets.chance(peakEarnedXPBefore: m, after: b, rules: rules)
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
