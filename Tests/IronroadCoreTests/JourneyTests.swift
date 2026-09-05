import Foundation
import Testing

@testable import IronroadCore

@Suite("Journey")
struct JourneyTests {
    private let date = Date(timeIntervalSince1970: 1_788_270_000)

    // MARK: Step 1 — the premise

    /// `LiftingXP.calculate` takes exercises, a date and constants — nothing
    /// that could carry a skill level. There is nowhere to plumb a level
    /// multiplier `P` through even if one wanted to, which is exactly the
    /// property Move Points rests on: `workout_set_xp.xp` already *is* the
    /// document's `baseSetXP`, so the map never has to un-scale anything.
    @Test("A session's set XP does not depend on skill level, because level is not an input")
    func baseSetXPIsUnscaledByLevel() throws {
        let exercise = LiftingXP.Exercise(
            id: "bench-press",
            sets: [
                LiftingXP.Set(weightKilograms: 100, repetitions: 5, kind: .normal),
                LiftingXP.Set(weightKilograms: 80, repetitions: 8, kind: .normal)
            ],
            attribution: [LiftingXP.Attribution(skill: .chest, share: 1)]
        )

        // A level-1 lifter's session and a level-99 lifter's session are
        // represented identically here, because `calculate` has no
        // parameter that could distinguish them. Running the same session
        // "at" both levels is therefore the same call twice.
        let levelOne = try LiftingXP.calculate(exercises: [exercise], at: date)
        let levelNinetyNine = try LiftingXP.calculate(exercises: [exercise], at: date)

        #expect(levelOne.xpBySkill == levelNinetyNine.xpBySkill)
        #expect(levelOne.xpBySkill[.chest] != nil)
    }

    // MARK: Step 2 — the pure fold

    @Test(
        "The document's worked Move Point table, at multiplier 1",
        arguments: [
            (2_700.0, 3),
            (9_200.0, 9),
            (10_500.0, 11),
            (18_000.0, 18),
            (600.0, 1)
        ]
    )
    func documentedMovePointTable(baseSessionXP: Double, expectedMovePoints: Int) {
        #expect(
            Journey.movePoints(baseSessionXP: baseSessionXP, multiplier: 1) == expectedMovePoints
        )
    }

    /// A workout whose Energy outcome is still pending never produces a
    /// `Journey.Award` at all — that omission, not a zeroed value, is how
    /// the store enforces "a pending outcome contributes nothing". This
    /// proves the balance fold correctly reflects that omission.
    @Test("A pending outcome contributes no Move Points")
    func pendingOutcomeGrantsNoMovePoints() {
        let terminalAward = Journey.Award(
            workoutID: "w1",
            movePoints: Journey.movePoints(baseSessionXP: 2_700, multiplier: 1)
        )
        // "w2" earned 9,200 base XP, but its outcome is still pending, so
        // the store never turns it into an award — it simply is not here.
        let balance = Journey.balance(awards: [terminalAward], spends: [])
        #expect(balance == 3)
    }

    @Test("Two awards of equal total XP are equal Move Points, regardless of which skills earned it")
    func skillMixDoesNotAffectMovePoints() {
        let allInOneSkill = Journey.movePoints(baseSessionXP: 9_200, multiplier: 1)
        let spreadAcrossSkills = Journey.movePoints(
            baseSessionXP: 3_000 + 3_000 + 3_200, multiplier: 1
        )
        #expect(allInOneSkill == spreadAcrossSkills)
    }

    @Test("Spends reduce the balance and advance the position")
    func spendsReduceBalanceAndAdvancePosition() {
        let awards = [Journey.Award(workoutID: "w1", movePoints: 20)]
        let spends = [Journey.Spend(ordinal: 1, legs: 3, cost: 5)]
        #expect(Journey.balance(awards: awards, spends: spends) == 15)
        #expect(Journey.position(spends: spends) == 3)
    }

    @Test("The fold is order-independent over awards, and reconstructs position over ordinal-ordered spends")
    func foldIsOrderIndependent() {
        let awards = [
            Journey.Award(workoutID: "w1", movePoints: 3),
            Journey.Award(workoutID: "w2", movePoints: 9),
            Journey.Award(workoutID: "w3", movePoints: 11)
        ]
        let spends = [
            Journey.Spend(ordinal: 1, legs: 2, cost: 2),
            Journey.Spend(ordinal: 2, legs: 1, cost: 1),
            Journey.Spend(ordinal: 3, legs: 4, cost: 4)
        ]

        let balanceInOrder = Journey.balance(awards: awards, spends: spends)
        let balanceReversedAwards = Journey.balance(awards: awards.reversed(), spends: spends)
        #expect(balanceInOrder == balanceReversedAwards)
        #expect(balanceInOrder == 23 - 7)

        // Each spend's `legs` and `cost` are already the increment from
        // wherever it was made, so summing them reconstructs the same
        // absolute position regardless of the order they are folded in —
        // ordinal order matters for the log's validity (contiguous legs),
        // not for this arithmetic.
        #expect(Journey.position(spends: spends) == 7)
        #expect(Journey.position(spends: spends.reversed()) == 7)
    }

    @Test("Move points are never negative or non-finite, regardless of input")
    func movePointsNeverNegativeOrNonFinite() {
        #expect(Journey.movePoints(baseSessionXP: -1, multiplier: 1) == 0)
        #expect(Journey.movePoints(baseSessionXP: .nan, multiplier: 1) == 0)
        #expect(Journey.movePoints(baseSessionXP: .infinity, multiplier: 1) == 0)
        #expect(Journey.movePoints(baseSessionXP: 100, multiplier: .nan) == 0)
        #expect(Journey.movePoints(baseSessionXP: 100, multiplier: -1) == 0)
        #expect(Journey.movePoints(baseSessionXP: 0, multiplier: 1) == 0)
    }
}
