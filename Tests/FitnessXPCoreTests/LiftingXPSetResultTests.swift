import Foundation
import Testing

@testable import FitnessXPCore

@Suite("Lifting XP set results")
struct LiftingXPSetResultTests {
    @Test("Set attribution reconciles with the award using the exact scoring pass")
    func setAttributionReconciles() throws {
        let date = Date(timeIntervalSince1970: 1_788_270_000)
        let exercise = LiftingXP.Exercise(
            id: "bench",
            sets: [
                .init(weightKilograms: 50, repetitions: 10, kind: .warmup),
                .init(weightKilograms: 50, repetitions: 10, kind: .warmup),
                .init(weightKilograms: 50, repetitions: 10, kind: .warmup),
                .init(weightKilograms: 50, repetitions: 10, kind: .warmup),
                .init(weightKilograms: 100, repetitions: 5, kind: .normal),
                .init(weightKilograms: 90, repetitions: 8, kind: .failure),
                .init(weightKilograms: 0, repetitions: 0, kind: .unrecognised("cluster"))
            ],
            attribution: [
                .init(skill: .chest, share: 1),
                .init(skill: .triceps, share: 0.33)
            ],
            rollingBest: .init(
                peak: 200,
                referenceValue: 200,
                lastObservation: date
            )
        )

        let result = try LiftingXP.calculate(exercises: [exercise], at: date)
        #expect(result.setResults.count == exercise.sets.count)
        #expect(result.setResults[0...2].allSatisfy { $0.isScored })
        #expect(result.setResults[3].isScored == false)
        #expect(result.setResults[3].message?.contains("first 3") == true)
        #expect(result.setResults[6].isScored == false)
        #expect(result.setResults[6].message?.contains("cluster") == true)

        for skill in [Skill.chest, .triceps] {
            let fromSets = result.setResults.reduce(0) {
                $0 + ($1.xpBySkill[skill] ?? 0)
            }
            #expect(abs(fromSets - (result.xpBySkill[skill] ?? 0)) < 1e-10)
        }

        let normal = try #require(result.setResults[4].xpBySkill[.chest])
        let failure = try #require(result.setResults[5].xpBySkill[.chest])
        let expectedNormal = 5 * 100 * pow(100 / 200, 2.5)
        let expectedFailure = 8 * 100 * pow(90 / 200, 2.5) * 1.15
        #expect(abs(normal - expectedNormal) < 1e-10)
        #expect(abs(failure - expectedFailure) < 1e-10)
    }
}
