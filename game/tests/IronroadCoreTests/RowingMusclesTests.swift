import Foundation
import Testing
@testable import IronroadCore

/// Version 10 shares a row's muscle XP by the work each muscle does.
@Suite("Rowing muscles (v10)")
struct RowingMusclesTests {
    private func row(_ version: ScoringVersion, seconds: Double = 1_200) throws -> ActivityScore {
        try ActivityScoring.score(.init(activity: .rowing, source: .health, activeSeconds: seconds, distanceMetres: 5_000), version: version)
    }

    @Test("A row pays the quads most, then the back and glutes, and a little to the arms")
    func weights() throws {
        let score = try row(.v10), muscles = score.skillShares.filter { $0.key != .endurance }
        let expected: [Skill: Double] = [
            .quads: 30, .back: 25, .glutes: 20, .hamstrings: 10, .biceps: 5, .core: 5, .calves: 5,
        ]
        #expect(Set(muscles.keys) == Set(expected.keys))
        for (skill, percent) in expected {
            #expect(abs((muscles[skill] ?? 0) - score.baseXP * 0.99 * percent / 100) < 1e-9, "\(skill)")
        }
    }

    @Test("The total is what version 9 paid, and Endurance or Conditioning is untouched", arguments: [600.0, 1_200, 1_800])
    func sameTotal(seconds: Double) throws {
        let before = try row(.v9, seconds: seconds), after = try row(.v10, seconds: seconds)
        #expect(before.baseXP == after.baseXP && before.method == after.method)
        #expect(abs(before.skillShares.values.reduce(0, +) - after.skillShares.values.reduce(0, +)) < 1e-9)
        for skill in [Skill.endurance, .conditioning] { #expect(before.skillShares[skill] == after.skillShares[skill]) }
    }

    @Test("A row saved before keeps back, hamstrings and core", arguments: [ScoringVersion.v6, .v7, .v8, .v9])
    func savedRowsStand(version: ScoringVersion) throws {
        let score = try row(version)
        #expect(Set(score.skillShares.keys) == [.endurance, .back, .hamstrings, .core])
        for skill in [Skill.back, .hamstrings, .core] { #expect(abs((score.skillShares[skill] ?? 0) - score.baseXP * 0.33) < 1e-9) }
    }

    @Test("Nothing else about version 9 changes")
    func onlyRowing() throws {
        let nine = ScoringVersion.v9, ten = ScoringVersion.v10
        #expect(ScoringVersion.withOutfits == ten)
        #expect(ten == ScoringVersion(
            id: 10, lifting: nine.lifting, levelMultiplierCoefficient: nine.levelMultiplierCoefficient,
            strengthExponent: nine.strengthExponent, skillsTakingLevelMultiplier: nine.skillsTakingLevelMultiplier,
            muscleMemory: nine.muscleMemory, decay: nine.decay, cardio: nine.cardio, activity: ten.activity,
            neglect: nine.neglect, gearLed: nine.gearLed, skillGear: nine.skillGear))
        let before = try #require(nine.activity).registry, after = try #require(ten.activity).registry
        #expect(before.filter { $0.key != .rowing } == after.filter { $0.key != .rowing })
    }
}
