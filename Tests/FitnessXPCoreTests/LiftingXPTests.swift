import Foundation
import Testing

@testable import FitnessXPCore

private let sessionDate = Date(timeIntervalSince1970: 2_000_000_000)

private func daysBefore(_ days: Double) -> Date {
    sessionDate.addingTimeInterval(-days * 86_400)
}

private func close(
    _ actual: Double?,
    _ expected: Double,
    tolerance: Double = 1e-9
) {
    #expect(actual != nil)
    guard let actual else { return }
    #expect(
        abs(actual - expected) <= tolerance,
        "Expected \(expected), got \(actual)"
    )
}

private func exercise(
    id: String = "bench",
    sets: [LiftingXP.Set],
    attribution: [LiftingXP.Attribution] = [.init(skill: .chest, share: 1)],
    rollingBest: LiftingXP.RollingBest? = nil
) -> LiftingXP.Exercise {
    .init(id: id, sets: sets, attribution: attribution, rollingBest: rollingBest)
}

private func best(
    peak: Double = 100,
    reference: Double = 100,
    daysAgo: Double = 0
) -> LiftingXP.RollingBest {
    .init(peak: peak, referenceValue: reference, lastObservation: daysBefore(daysAgo))
}

@Suite("Lifting XP formula")
struct LiftingXPFormulaTests {

    @Test("Epley e1RM is used verbatim")
    func epley() throws {
        let estimate = try LiftingXP.estimatedOneRepMax(
            weightKilograms: 100,
            repetitions: 5
        )
        close(estimate, 100 * (1 + 5.0 / 30))
    }

    @Test("Working set XP is reps × 100 × intensity^2.5")
    func workingSet() throws {
        // 90 × (1 + 3/30) = 99, so the existing 100 kg best remains the
        // denominator and intensity is exactly 0.9.
        let result = try LiftingXP.calculate(
            exercises: [exercise(
                sets: [.init(weightKilograms: 90, repetitions: 3, kind: .normal)],
                rollingBest: best()
            )],
            at: sessionDate
        )
        close(result.xpBySkill[.chest], 3 * 100 * pow(0.9, 2.5))
    }

    @Test("Set order cannot change the exercise result")
    func orderIndependent() throws {
        let ascending: [LiftingXP.Set] = [
            .init(weightKilograms: 60, repetitions: 10, kind: .normal),
            .init(weightKilograms: 75, repetitions: 5, kind: .normal)
        ]
        let descending = Array(ascending.reversed())

        let first = try LiftingXP.calculate(
            exercises: [exercise(sets: ascending)], at: sessionDate
        )
        let second = try LiftingXP.calculate(
            exercises: [exercise(sets: descending)], at: sessionDate
        )
        close(first.xpBySkill[.chest], try #require(second.xpBySkill[.chest]))
    }

    @Test("Warm-ups use fixed intensity and only the first three score")
    func warmupCap() throws {
        let warmup = LiftingXP.Set(weightKilograms: 20, repetitions: 10, kind: .warmup)
        let result = try LiftingXP.calculate(
            exercises: [exercise(sets: [warmup, warmup, warmup, warmup])],
            at: sessionDate
        )
        close(result.xpBySkill[.chest], 3 * 10 * 100 * pow(0.5, 2.5))
    }

    @Test("Warm-up load does not affect its fixed-intensity score")
    func warmupLoadIgnored() throws {
        let light = try LiftingXP.calculate(
            exercises: [exercise(sets: [
                .init(weightKilograms: 0, repetitions: 8, kind: .warmup)
            ])],
            at: sessionDate
        )
        let heavy = try LiftingXP.calculate(
            exercises: [exercise(sets: [
                .init(weightKilograms: 100, repetitions: 8, kind: .warmup)
            ])],
            at: sessionDate
        )
        close(light.xpBySkill[.chest], try #require(heavy.xpBySkill[.chest]))
    }

    @Test("Drop sets score normally on actual load")
    func dropSet() throws {
        let normal = try LiftingXP.calculate(
            exercises: [exercise(
                sets: [.init(weightKilograms: 80, repetitions: 5, kind: .normal)],
                rollingBest: best()
            )],
            at: sessionDate
        )
        let drop = try LiftingXP.calculate(
            exercises: [exercise(
                sets: [.init(weightKilograms: 80, repetitions: 5, kind: .dropSet)],
                rollingBest: best()
            )],
            at: sessionDate
        )
        close(drop.xpBySkill[.chest], try #require(normal.xpBySkill[.chest]))
    }

    @Test("Failure sets receive exactly the 1.15 multiplier")
    func failure() throws {
        let normal = try LiftingXP.calculate(
            exercises: [exercise(
                sets: [.init(weightKilograms: 80, repetitions: 5, kind: .normal)],
                rollingBest: best()
            )],
            at: sessionDate
        )
        let failure = try LiftingXP.calculate(
            exercises: [exercise(
                sets: [.init(weightKilograms: 80, repetitions: 5, kind: .failure)],
                rollingBest: best()
            )],
            at: sessionDate
        )
        close(
            failure.xpBySkill[.chest],
            try #require(normal.xpBySkill[.chest]) * 1.15
        )
    }

    @Test("XP is split by every attribution share")
    func attribution() throws {
        let result = try LiftingXP.calculate(
            exercises: [exercise(
                sets: [.init(weightKilograms: 90, repetitions: 3, kind: .normal)],
                attribution: [
                    .init(skill: .chest, share: 1),
                    .init(skill: .triceps, share: 0.33),
                    .init(skill: .shoulders, share: 0.33)
                ],
                rollingBest: best()
            )],
            at: sessionDate
        )

        let chest = try #require(result.xpBySkill[.chest])
        close(result.xpBySkill[.triceps], chest * 0.33)
        close(result.xpBySkill[.shoulders], chest * 0.33)
    }

    @Test("Formula constants are tunable")
    func constants() throws {
        var constants = LiftingXP.Constants.default
        constants.workingSetScale = 10
        constants.intensityExponent = 1

        let result = try LiftingXP.calculate(
            exercises: [exercise(
                sets: [.init(weightKilograms: 90, repetitions: 3, kind: .normal)],
                rollingBest: best()
            )],
            at: sessionDate,
            constants: constants
        )
        close(result.xpBySkill[.chest], 3 * 10 * 0.9)
    }
}

@Suite("Rolling e1RM")
struct RollingBestTests {

    @Test("Best is held throughout the 21-day grace period")
    func grace() throws {
        let rolling = best(daysAgo: 21)
        close(try rolling.value(at: sessionDate), 100)
    }

    @Test("Best retains 96% after one month beyond grace")
    func oneMonthDecay() throws {
        let rolling = best(daysAgo: 51)
        close(try rolling.value(at: sessionDate), 96)
    }

    @Test("Decay never passes 15% below peak")
    func floor() throws {
        let rolling = best(daysAgo: 10_000)
        close(try rolling.value(at: sessionDate), 85)
    }

    @Test("A new PR raises both live best and peak")
    func newPeak() throws {
        let result = try LiftingXP.calculate(
            exercises: [exercise(
                sets: [.init(weightKilograms: 100, repetitions: 3, kind: .normal)],
                rollingBest: best()
            )],
            at: sessionDate
        )
        let updated = try #require(result.rollingBestsByExerciseID["bench"])
        close(updated.peak, 110)
        close(updated.referenceValue, 110)
        #expect(updated.lastObservation == sessionDate)
    }

    @Test("Sub-peak work after decay holds the live value without restoring peak")
    func postDecayObservation() throws {
        // At 51 days the old 100 kg estimate has decayed to 96. A 90 × 2 set
        // estimates 96, so it refreshes that live value but not the old peak.
        let result = try LiftingXP.calculate(
            exercises: [exercise(
                sets: [.init(weightKilograms: 90, repetitions: 2, kind: .normal)],
                rollingBest: best(daysAgo: 51)
            )],
            at: sessionDate
        )
        let updated = try #require(result.rollingBestsByExerciseID["bench"])
        close(updated.peak, 100)
        close(updated.referenceValue, 96)
        close(try updated.value(at: sessionDate.addingTimeInterval(21 * 86_400)), 96)
    }

    @Test("An observation older than stored state fails loudly")
    func outOfOrder() {
        #expect(throws: LiftingXP.Error.outOfOrderObservation) {
            try best().value(at: sessionDate.addingTimeInterval(-1))
        }
    }
}

@Suite("Lifting XP input safety")
struct LiftingXPInputTests {

    @Test("Empty input produces an empty result")
    func empty() throws {
        let result = try LiftingXP.calculate(exercises: [], at: sessionDate)
        #expect(result.xpBySkill.isEmpty)
        #expect(result.rollingBestsByExerciseID.isEmpty)
    }

    @Test("Duplicate exercise IDs fail rather than overwrite state")
    func duplicateID() {
        let row = exercise(sets: [])
        #expect(throws: LiftingXP.Error.duplicateExerciseID("bench")) {
            try LiftingXP.calculate(exercises: [row, row], at: sessionDate)
        }
    }

    @Test("Non-positive working weight fails loudly")
    func invalidWeight() {
        #expect(throws: LiftingXP.Error.invalidWeight) {
            try LiftingXP.calculate(
                exercises: [exercise(sets: [
                    .init(weightKilograms: 0, repetitions: 10, kind: .normal)
                ])],
                at: sessionDate
            )
        }
    }

    @Test("Non-positive repetitions fail loudly")
    func invalidRepetitions() {
        #expect(throws: LiftingXP.Error.invalidRepetitions) {
            try LiftingXP.calculate(
                exercises: [exercise(sets: [
                    .init(weightKilograms: 50, repetitions: 0, kind: .normal)
                ])],
                at: sessionDate
            )
        }
    }

    @Test("Invalid attribution fails loudly")
    func invalidAttribution() {
        #expect(throws: LiftingXP.Error.invalidAttributionShare) {
            try LiftingXP.calculate(
                exercises: [exercise(
                    sets: [],
                    attribution: [.init(skill: .chest, share: -.infinity)]
                )],
                at: sessionDate
            )
        }
    }

    @Test("Invalid constants fail loudly")
    func invalidConstants() {
        var constants = LiftingXP.Constants.default
        constants.intensityExponent = 0
        #expect(throws: LiftingXP.Error.invalidConstants) {
            try LiftingXP.calculate(exercises: [], at: sessionDate, constants: constants)
        }
    }
}

@Suite("Lifting calibration")
struct LiftingCalibrationTests {

    @Test("200,000 kg representative annual volume is measured against level 70")
    func annualVolumeFixture() throws {
        // 400 sets × 10 reps × 50 kg = 200,000 kg. With a stable 10-rep
        // Epley best each set is at 75% intensity. This fixture deliberately
        // records the formula's output; see the handover for the target.
        let sets = (0..<400).map { _ in
            LiftingXP.Set(weightKilograms: 50, repetitions: 10, kind: .normal)
        }
        let result = try LiftingXP.calculate(
            exercises: [exercise(sets: sets)],
            at: sessionDate
        )
        let xp = try #require(result.xpBySkill[.chest])

        close(xp, 400 * 10 * 100 * pow(0.75, 2.5), tolerance: 1e-6)
        #expect(Int(xp) < LevelCurve.xp(forLevel: 70))
    }
}
