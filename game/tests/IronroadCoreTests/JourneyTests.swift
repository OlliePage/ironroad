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
        let spends = [walk(1, to: 3, cost: 5)]
        #expect(Journey.balance(awards: awards, spends: spends) == 15)
        #expect(standing(spends) == Journey.Standing(position: 3, respawnLeg: nil))
    }

    @Test("Neither fold depends on the order its rows are read in")
    func foldIsOrderIndependent() {
        let awards = [
            Journey.Award(workoutID: "w1", movePoints: 3),
            Journey.Award(workoutID: "w2", movePoints: 9),
            Journey.Award(workoutID: "w3", movePoints: 11)
        ]
        let spends = [
            walk(1, to: 2, cost: 2),
            walk(2, to: 3, cost: 1),
            walk(3, to: 7, cost: 4)
        ]

        let balanceInOrder = Journey.balance(awards: awards, spends: spends)
        let balanceReversedAwards = Journey.balance(awards: awards.reversed(), spends: spends)
        #expect(balanceInOrder == balanceReversedAwards)
        #expect(balanceInOrder == 23 - 7)

        // The ordinal says which walk came last, not the row's place.
        #expect(standing(spends).position == 7)
        #expect(standing(spends.reversed()).position == 7)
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

    // MARK: Step 3 — knock-outs and campfires

    @Test("Before any walk the traveller stands at the entrance, knocked out there or not")
    func startsAtTheEntrance() {
        #expect(standing([]) == Journey.Standing(position: 0, respawnLeg: nil))
        #expect(standing([], knockOuts: [knockOut(at: 5)]) == Journey.Standing(position: 0, respawnLeg: nil))
    }

    @Test("A knock-out before any rest goes back to the entrance, and after one to the last campfire")
    func knockOutGoesBackToTheLastRest() {
        #expect(standing([walk(1, to: 1, at: 10)], knockOuts: [knockOut(at: 20)])
            == Journey.Standing(position: 0, respawnLeg: nil))

        // One walk through both campfires rests at the second last; a later
        // walk's rest is later still, whichever row is read first.
        let walks = [walk(1, to: 11, at: 10)]
        let rests = [rest(1, leg: 9), rest(1, leg: 2)]
        #expect(standing(walks, rests: rests) == Journey.Standing(position: 11, respawnLeg: 9))
        #expect(standing(walks, rests: rests, knockOuts: [knockOut(at: 20)])
            == Journey.Standing(position: 9, respawnLeg: 9))
        #expect(standing(
            [walk(1, to: 3, at: 10), walk(2, to: 9, at: 30)], rests: [rest(2, leg: 9), rest(1, leg: 2)],
            knockOuts: [knockOut(at: 20), knockOut(at: 40), knockOut(at: 50)]
        ) == Journey.Standing(position: 9, respawnLeg: 9))
    }

    @Test("A walk after a knock-out stands where it ended; only a knock-out at or after the last walk counts")
    func onlyAKnockOutSinceTheLastWalkCounts() {
        let walks = [walk(1, to: 8, at: 10), walk(2, to: 4, at: 30)]
        let rests = [rest(1, leg: 2)]
        func position(knockedOutAt seconds: Double) -> Int {
            standing(walks, rests: rests, knockOuts: [knockOut(at: seconds)]).position
        }
        #expect(position(knockedOutAt: 20) == 4)
        #expect(position(knockedOutAt: 29.999) == 4)
        // The tie: a fight is met where a walk ends, so it comes second.
        #expect(position(knockedOutAt: 30) == 2)
        #expect(position(knockedOutAt: 31) == 2)
    }

    @Test("The last walk is the last ordinal, even when the clock says otherwise")
    func ledgerOrderBeatsTheClock() {
        let walks = [walk(1, to: 3, at: 100), walk(2, to: 5, at: 50)]
        #expect(standing(walks).position == 5)
        #expect(standing(walks, rests: [rest(1, leg: 2)], knockOuts: [knockOut(at: 75)]).position == 2)
    }

    @Test("Another region's walks, rests and knock-outs are left out")
    func standingIsRegionScoped() {
        let walks = [walk(1, to: 4, at: 10), walk(2, to: 10, at: 20, in: "elsewhere")]
        let rests = [rest(1, leg: 2), rest(2, leg: 9, in: "elsewhere")]
        let fell = [knockOut(at: 30, in: "elsewhere")]
        #expect(standing(walks, rests: rests, knockOuts: fell) == Journey.Standing(position: 4, respawnLeg: 2))
        #expect(standing(walks, rests: rests, knockOuts: fell, in: "elsewhere")
            == Journey.Standing(position: 9, respawnLeg: 9))
        #expect(standing(walks, rests: rests, knockOuts: fell, in: "nowhere")
            == Journey.Standing(position: 0, respawnLeg: nil))
    }

    /// The contract words the rule as a left fold, one event at a time;
    /// `standing` says the same in one step. This plays made-up journeys
    /// through two regions both ways, comparing after every event.
    @Test("The standing agrees with a fold over the log one event at a time")
    func standingAgreesWithTheEventByEventFold() {
        var random = SeededStream(seed: 1, name: "journey-standing")
        let regions = ["lowlands", "elsewhere"]
        for journey in 0..<200 {
            var folded = Dictionary(uniqueKeysWithValues: regions.map {
                ($0, Journey.Standing(position: 0, respawnLeg: nil))
            })
            var spends: [Journey.Spend] = []
            var rests: [Journey.Rest] = []
            var knockOuts: [Journey.KnockOut] = []
            var clock = 0
            for _ in 0..<12 {
                let here = regions[random.draw(0, 1)]
                let before = folded[here]!
                if before.position == 11 || random.passes(percent: 40) {
                    // Often at the very instant of the walk that led to it.
                    clock += random.draw(0, 1)
                    knockOuts.append(knockOut(at: Double(clock), in: here))
                    folded[here] = Journey.Standing(
                        position: before.respawnLeg ?? 0, respawnLeg: before.respawnLeg
                    )
                } else {
                    // The store stamps a walk past every knock-out before it.
                    clock += 1
                    let ordinal = Int64(spends.count + 1)
                    let toLeg = random.draw(before.position + 1, 11)
                    let rested = Journey.arrivals(from: before.position, to: toLeg).filter { [2, 9].contains($0) }
                    spends.append(walk(ordinal, to: toLeg, at: Double(clock), in: here))
                    rests += rested.map { rest(ordinal, leg: $0, in: here) }
                    folded[here] = Journey.Standing(position: toLeg, respawnLeg: rested.last ?? before.respawnLeg)
                }
                for (region, expected) in folded {
                    let actual = standing(
                        spends.reversed(), rests: rests.reversed(), knockOuts: knockOuts, in: region
                    )
                    guard actual == expected else {
                        Issue.record("journey \(journey), \(region): \(actual), expected \(expected)")
                        return
                    }
                }
            }
        }
    }

    // MARK: Helpers

    private func walk(
        _ ordinal: Int64, to leg: Int, cost: Int = 1, at seconds: Double = 0, in regionID: String = "lowlands"
    ) -> Journey.Spend {
        Journey.Spend(
            ordinal: ordinal, regionID: regionID, toLeg: leg, cost: cost, spentAt: date.addingTimeInterval(seconds)
        )
    }

    /// The build on the phone in December 2026 decodes these types as they
    /// were then. It must read a walk with something on the road as the walk
    /// it always was, and this build must read a server from before.
    @Test("A phone from before wild encounters reads the same walk, and a server from before them says nothing met")
    func wildEncountersAreAnAddition() throws {
        struct ArrivalThen: Codable, Equatable {
            let leg: Int
            let kind: String
            let outcome: JourneyArrivalOutcomePayload?
        }
        let met = JourneyArrivalPayload(leg: 9, kind: "campfire", outcome: .rest, wildSpeciesID: "moor_bandit")
        let then = try APIJSONCoding.decode(ArrivalThen.self, from: try APIJSONCoding.encode(met))
        #expect(then == ArrivalThen(leg: 9, kind: "campfire", outcome: .rest))
        #expect(try APIJSONCoding.decode(JourneyArrivalPayload.self, from: try APIJSONCoding.encode(then))
            == JourneyArrivalPayload(leg: 9, kind: "campfire", outcome: .rest))
    }

    private func rest(_ ordinal: Int64, leg: Int, in regionID: String = "lowlands") -> Journey.Rest {
        Journey.Rest(spendOrdinal: ordinal, regionID: regionID, leg: leg)
    }

    private func knockOut(at seconds: Double, in regionID: String = "lowlands") -> Journey.KnockOut {
        Journey.KnockOut(regionID: regionID, occurredAt: date.addingTimeInterval(seconds))
    }

    private func standing(
        _ spends: [Journey.Spend], rests: [Journey.Rest] = [], knockOuts: [Journey.KnockOut] = [],
        in regionID: String = "lowlands"
    ) -> Journey.Standing {
        Journey.standing(in: regionID, spends: spends, rests: rests, knockOuts: knockOuts)
    }
}
