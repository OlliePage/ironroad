import Foundation
import Testing

@testable import IronroadCore

/// Roadmap node `pr-presession-best`, agreed with Ollie in design review on
/// 4 October 2026: under `ScoringVersion.v7` a working set in an exercise
/// with history is scored against the rolling best from before the session,
/// intensity capped at 1, so more reps or more weight never lowers XP. A new
/// best becomes the yardstick from the next session; an exercise with no
/// history keeps the session's own best.

private let sessionDate = Date(timeIntervalSince1970: 2_000_000_000)

private func daysBefore(_ days: Double) -> Date {
    sessionDate.addingTimeInterval(-days * 86_400)
}

/// Bench press as the brief's example credits it: two thirds chest.
private let benchAttribution: [LiftingXP.Attribution] = [
    .init(skill: .chest, share: 2.0 / 3),
    .init(skill: .triceps, share: 1.0 / 3)
]

private let warmup = LiftingXP.Set(weightKilograms: 40, repetitions: 10, kind: .warmup)

private func working(_ kilograms: Double, _ repetitions: Double, _ kind: LiftingXP.SetKind = .normal) -> LiftingXP.Set {
    .init(weightKilograms: kilograms, repetitions: repetitions, kind: kind)
}

/// The rolling best the brief's lifter carries in: 80 kg × 8 a week ago,
/// e1RM 101.3 kg, still inside the 21-day hold.
private let briefHistory = LiftingXP.RollingBest(
    peak: 80 * (1 + 8.0 / 30),
    referenceValue: 80 * (1 + 8.0 / 30),
    lastObservation: daysBefore(7)
)

private func chestXP(
    _ sets: [LiftingXP.Set],
    history: LiftingXP.RollingBest? = briefHistory,
    version: ScoringVersion = .v7
) throws -> Double {
    let result = try LiftingXP.calculate(
        exercises: [.init(id: "bench", sets: sets, attribution: benchAttribution, rollingBest: history)],
        at: sessionDate,
        constants: version.lifting
    )
    return try #require(result.xpBySkill[.chest])
}

/// The full v7 path, strength term and level multiplier included, for an
/// 80 kg lifter at level 1.
private func sessionXP(_ sets: [LiftingXP.Set], history: LiftingXP.RollingBest? = briefHistory) throws -> Double {
    let result = try WorkoutScoring.calculate(
        exercises: [.init(id: "bench", sets: sets, attribution: benchAttribution, rollingBest: history)],
        at: sessionDate,
        version: .v7,
        totalsBefore: [:],
        bodyMassKilograms: 80
    )
    return result.progressionBeforeEnergy.xpBySkill.values.reduce(0, +)
}

private let briefSession = [warmup] + Array(repeating: working(80, 8), count: 4)

private func replacing(_ sets: [LiftingXP.Set], at index: Int, with set: LiftingXP.Set) -> [LiftingXP.Set] {
    var copy = sets
    copy[index] = set
    return copy
}

@Suite("Lifting sets score against the pre-session best (v7)")
struct LiftingXPPreSessionBestTests {

    @Test("v7 is v6 with only the pre-session-best rule switched on")
    func v7IsV6PlusTheRule() {
        let v6 = ScoringVersion.v6
        let v7 = ScoringVersion.v7
        #expect(v7.id == 7)
        #expect(v7.lifting.scoresAgainstPreSessionBest)
        var v6LiftingWithRule = v6.lifting
        v6LiftingWithRule.scoresAgainstPreSessionBest = true
        #expect(v7.lifting == v6LiftingWithRule)
        #expect(v7.levelMultiplierCoefficient == v6.levelMultiplierCoefficient)
        #expect(v7.strengthExponent == v6.strengthExponent)
        #expect(v7.skillsTakingLevelMultiplier == v6.skillsTakingLevelMultiplier)
        #expect(v7.muscleMemory == v6.muscleMemory)
        #expect(v7.decay == v6.decay)
        #expect(v7.cardio == v6.cardio)
        #expect(v7.activity == v6.activity)
        #expect(ScoringVersion.supported(id: 7) == .v7)
        #expect(ScoringVersion.current == .v7)
    }

    @Test("Every earlier version keeps the end-of-exercise best, so stored sessions replay unchanged")
    func earlierVersionsAreFrozen() {
        for version in [ScoringVersion.v1, .v2, .v3, .v4, .v5, .v6] {
            #expect(!version.lifting.scoresAgainstPreSessionBest, "v\(version.id) must stay frozen")
        }
    }

    @Test("The brief's example: one more rep earns 92.3 XP and 2.5 kg more earns 59.0, on every set")
    func briefExample() throws {
        let before = try chestXP(briefSession)
        for index in 1...4 {
            let oneMoreRep = try chestXP(replacing(briefSession, at: index, with: working(80, 9)))
            let heavier = try chestXP(replacing(briefSession, at: index, with: working(82.5, 8)))
            #expect(abs((oneMoreRep - before) - 92.298_128_459_7) < 1e-6, "set \(index)")
            #expect(abs((heavier - before) - 59.045_368_189_4) < 1e-6, "set \(index)")
        }
    }

    @Test("Under v6 the same changes cost XP, which is why the rule moved")
    func v6LosesXPForTheSameChanges() throws {
        let before = try chestXP(briefSession, version: .v6)
        let oneMoreRep = try chestXP(replacing(briefSession, at: 1, with: working(80, 9)), version: .v6)
        let heavier = try chestXP(replacing(briefSession, at: 1, with: working(82.5, 8)), version: .v6)
        #expect(abs((oneMoreRep - before) + 99.209_278_645_9) < 1e-6)
        #expect(abs((heavier - before) + 164.020_142_889_1) < 1e-6)
    }

    /// A mixed session: warm-ups, a ramp past the old best, a top set, a
    /// back-off set to failure and a drop set.
    private static let mixedSession: [LiftingXP.Set] = [
        working(20, 12, .warmup),
        working(40, 10, .warmup),
        working(60, 8),
        working(85, 6),
        working(95, 3),
        working(75, 10, .failure),
        working(55, 12, .dropSet)
    ]

    @Test("More reps never lowers XP, for every working set position", arguments: [2, 3, 4, 5, 6])
    func monotonicInRepetitions(index: Int) throws {
        let set = Self.mixedSession[index]
        let more = replacing(Self.mixedSession, at: index,
                             with: working(set.weightKilograms, set.repetitions + 1, set.kind))
        let base = try chestXP(Self.mixedSession)
        let baseSession = try sessionXP(Self.mixedSession)
        #expect(try chestXP(more) > base)
        #expect(try sessionXP(more) > baseSession)
    }

    @Test("More weight never lowers XP, for every working set position", arguments: [2, 3, 4, 5, 6])
    func monotonicInWeight(index: Int) throws {
        let set = Self.mixedSession[index]
        let base = try chestXP(Self.mixedSession)
        let baseSession = try sessionXP(Self.mixedSession)
        for extra in [2.5, 10, 40] {
            let heavier = replacing(Self.mixedSession, at: index,
                                    with: working(set.weightKilograms + extra, set.repetitions, set.kind))
            // The base formula caps intensity at 1, so past the old best it
            // holds level; the strength term then still rewards the load.
            #expect(try chestXP(heavier) >= base, "+\(extra) kg")
            #expect(try sessionXP(heavier) > baseSession, "+\(extra) kg")
        }
    }

    @Test("Set order within a session cannot change the result")
    func orderIndependent() throws {
        let forwards = try LiftingXP.calculate(
            exercises: [.init(id: "bench", sets: Self.mixedSession, attribution: benchAttribution,
                              rollingBest: briefHistory)],
            at: sessionDate, constants: ScoringVersion.v7.lifting
        )
        for order in [Array(Self.mixedSession.reversed()),
                      [3, 0, 6, 2, 1, 5, 4].map { Self.mixedSession[$0] }] {
            let shuffled = try LiftingXP.calculate(
                exercises: [.init(id: "bench", sets: order, attribution: benchAttribution,
                                  rollingBest: briefHistory)],
                at: sessionDate, constants: ScoringVersion.v7.lifting
            )
            for skill in [Skill.chest, .triceps] {
                let expected = try #require(forwards.xpBySkill[skill])
                let actual = try #require(shuffled.xpBySkill[skill])
                #expect(abs(actual - expected) < 1e-9)
            }
            #expect(shuffled.rollingBestsByExerciseID == forwards.rollingBestsByExerciseID)
        }
    }

    @Test("An exercise with no history keeps the session's own best, exactly as v6 scores it")
    func noHistoryFallsBackToSessionBest() throws {
        let v7 = try chestXP(Self.mixedSession, history: nil)
        let v6 = try chestXP(Self.mixedSession, history: nil, version: .v6)
        #expect(abs(v7 - v6) < 1e-9)
        // A lone set is measured against its own e1RM, 95 × 1.1 = 104.5 kg.
        let top = try chestXP([working(95, 3)], history: nil)
        let ownBest = 95 * (1 + 3.0 / 30)
        #expect(abs(top - 3 * 250 * pow(95 / ownBest, 2.5) * (2.0 / 3)) < 1e-9)
    }

    @Test("A new best is recorded at once and becomes the yardstick from the next session")
    func newBestCountsFromNextSession() throws {
        let today = try LiftingXP.calculate(
            exercises: [.init(id: "bench", sets: [working(90, 8)], attribution: benchAttribution,
                              rollingBest: briefHistory)],
            at: sessionDate, constants: ScoringVersion.v7.lifting
        )
        let newBest = 90 * (1 + 8.0 / 30)
        let recorded = try #require(today.rollingBestsByExerciseID["bench"])
        #expect(abs(recorded.peak - newBest) < 1e-9)
        #expect(abs(recorded.referenceValue - newBest) < 1e-9)
        // Today the 90 kg set is still measured against the old 101.3 kg best.
        let oldBest = 80 * (1 + 8.0 / 30)
        let todayChest = try #require(today.xpBySkill[.chest])
        #expect(abs(todayChest - 8 * 250 * pow(90 / oldBest, 2.5) * (2.0 / 3)) < 1e-9)

        // Next session, the same 80 kg × 8 is measured against 114 kg.
        let nextDate = sessionDate.addingTimeInterval(2 * 86_400)
        let next = try LiftingXP.calculate(
            exercises: [.init(id: "bench", sets: [working(80, 8)], attribution: benchAttribution,
                              rollingBest: recorded)],
            at: nextDate, constants: ScoringVersion.v7.lifting
        )
        let expected = 8 * 250 * pow(80 / newBest, 2.5) * (2.0 / 3)
        let nextChest = try #require(next.xpBySkill[.chest])
        #expect(abs(nextChest - expected) < 1e-9)
    }

    @Test("The yardstick is the decayed rolling best, floor included")
    func usesDecayedRollingBest() throws {
        // 81 days since the last observation: 60 days past the 21-day hold,
        // two months of 4% decay.
        let stale = LiftingXP.RollingBest(peak: 120, referenceValue: 120, lastObservation: daysBefore(81))
        let yardstick = 120 * pow(0.96, 2.0)
        let xp = try chestXP([working(80, 8)], history: stale)
        #expect(abs(xp - 8 * 250 * pow(80 / yardstick, 2.5) * (2.0 / 3)) < 1e-9)
    }

    @Test("Warm-ups keep 0.5 intensity and the three-set cap; failure keeps ×1.15")
    func warmupsAndFailureAreUnchanged() throws {
        let warmups = Array(repeating: working(40, 10, .warmup), count: 4)
        let v7Warmups = try chestXP(warmups)
        #expect(abs(v7Warmups - 3 * 10 * 250 * pow(0.5, 2.5) * (2.0 / 3)) < 1e-9)
        let v6Warmups = try chestXP(warmups, version: .v6)
        #expect(abs(v7Warmups - v6Warmups) < 1e-9)

        let normal = try chestXP([working(80, 8)])
        let failure = try chestXP([working(80, 8, .failure)])
        #expect(abs(failure - normal * 1.15) < 1e-9)
    }

    @Test("Scoring a planned session writes nothing and gives the same answer twice")
    func plannedSessionIsPure() throws {
        // The XP forecast (`pr-xp-forecast`) calls this same function for a
        // session that has not happened; the result depends only on its inputs.
        let first = try chestXP(Self.mixedSession)
        let second = try chestXP(Self.mixedSession)
        #expect(first == second)
    }
}
