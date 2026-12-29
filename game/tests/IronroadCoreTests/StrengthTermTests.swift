import Foundation
import Testing

@testable import IronroadCore

@Suite("Strength term: the approved shared lifting scorer")
struct StrengthTermTests {
    private let date = Date(timeIntervalSince1970: 1_700_000_000)

    private func exercise(weight: Double, reps: Double = 10, count: Int = 1,
                          kind: LiftingXP.SetKind = .normal) -> LiftingXP.Exercise {
        .init(id: "strength", sets: Array(repeating: .init(
            weightKilograms: weight, repetitions: reps, kind: kind
        ), count: count), attribution: [.init(skill: .chest, share: 1)])
    }

    @Test("Three real fresh-best sets at 32 kg and 80 kg mass give level 14")
    func firstSessionUsesItsActualIntensity() throws {
        let result = try WorkoutScoring.calculate(
            exercises: [exercise(weight: 32, reps: 8, count: 3)], at: date,
            version: .v2, totalsBefore: [:], bodyMassKilograms: 80
        )
        let xp = try #require(result.progressionBeforeEnergy.xpBySkill[.chest])
        #expect(abs(xp - 2367.3102604681) < 1e-8)
        #expect(LevelCurve.level(forXP: Int(xp)) == 14)
    }

    @Test("Twice versus one-third body mass at equal intensity has the literal sqrt(6) ratio")
    func relativeStrengthRatio() throws {
        let low = try WorkoutScoring.calculate(exercises: [exercise(weight: 20)], at: date,
            version: .v2, totalsBefore: [:], bodyMassKilograms: 80)
        let high = try WorkoutScoring.calculate(exercises: [exercise(weight: 120)], at: date,
            version: .v2, totalsBefore: [:], bodyMassKilograms: 80)
        let highXP = try #require(high.unmodified.xpBySkill[.chest])
        let lowXP = try #require(low.unmodified.xpBySkill[.chest])
        #expect(abs(highXP / lowXP - 2.449489742783178) < 1e-12)
    }

    @Test("Effective bodyweight load, including assistance, has no special S floor", arguments: [40.0, 80.0, 100.0])
    func bodyweightUsesEffectiveLoad(_ effectiveLoad: Double) throws {
        let exercises = [exercise(weight: effectiveLoad)]
        let base = try LiftingXP.calculate(exercises: exercises, at: date, constants: ScoringVersion.v2.lifting)
        let result = try WorkoutScoring.calculate(exercises: exercises, at: date,
            version: .v2, totalsBefore: [:], bodyMassKilograms: 80)
        let actual = try #require(result.unmodified.xpBySkill[.chest])
        let baseXP = try #require(base.xpBySkill[.chest])
        #expect(abs(actual / baseXP - sqrt(effectiveLoad * (1 + 10.0 / 30) / 80)) < 1e-12)
    }

    @Test("Warm-up S uses the warm-up's actual load despite its fixed intensity")
    func warmupUsesActualLoad() throws {
        let exercises = [exercise(weight: 20, kind: .warmup)]
        let base = try LiftingXP.calculate(exercises: exercises, at: date, constants: ScoringVersion.v2.lifting)
        let result = try WorkoutScoring.calculate(exercises: exercises, at: date,
            version: .v2, totalsBefore: [:], bodyMassKilograms: 80)
        let actual = try #require(result.unmodified.xpBySkill[.chest])
        let baseXP = try #require(base.xpBySkill[.chest])
        #expect(abs(actual / baseXP - sqrt(1.0 / 3)) < 1e-12)
    }

    @Test("v2 refuses missing body mass")
    func requiredMass() {
        #expect(throws: WorkoutScoring.Error.bodyMassRequired) {
            try WorkoutScoring.calculate(exercises: [exercise(weight: 32)], at: date,
                version: .v2, totalsBefore: [:], bodyMassKilograms: nil)
        }
    }

    @Test("v1 retains the shipped lifting arithmetic and needs no mass")
    func v1IgnoresStrength() throws {
        let exercises = [exercise(weight: 32, reps: 8, count: 3)]
        let base = try LiftingXP.calculate(exercises: exercises, at: date, constants: .default)
        let result = try WorkoutScoring.calculate(exercises: exercises, at: date,
            version: .v1, totalsBefore: [:], bodyMassKilograms: nil)
        #expect(result.unmodified == base)
        #expect(result.progressionBeforeEnergy == base)
    }
}
