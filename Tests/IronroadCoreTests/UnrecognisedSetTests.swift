import Foundation
import Testing

@testable import IronroadCore

private let date = Date(timeIntervalSince1970: 1_700_000_000)

private func exercise(
    id: String = "bench",
    sets: [LiftingXP.Set]
) -> LiftingXP.Exercise {
    LiftingXP.Exercise(
        id: id,
        sets: sets,
        attribution: [LiftingXP.Attribution(skill: .chest, share: 1.0)]
    )
}

private func set(
    _ weight: Double,
    _ reps: Double,
    _ kind: LiftingXP.SetKind = .normal
) -> LiftingXP.Set {
    LiftingXP.Set(weightKilograms: weight, repetitions: reps, kind: kind)
}

@Suite("Unrecognised set types")
struct UnrecognisedSetTests {

    @Test("An unrecognised set scores nothing but does not lose the session")
    func scoresNothingKeepsTheRest() throws {
        // Hevy can ship a new set type at any time — the response schema
        // declares no enum. Throwing would lose a good session over one
        // unfamiliar label; scoring it would write permanent XP on a guess.
        let withUnknown = try LiftingXP.calculate(
            exercises: [exercise(sets: [
                set(100, 5),
                set(100, 5, .unrecognised("cluster"))
            ])],
            at: date
        )
        let control = try LiftingXP.calculate(
            exercises: [exercise(sets: [set(100, 5)])],
            at: date
        )

        #expect(withUnknown.xpBySkill == control.xpBySkill)
        #expect(withUnknown.xpBySkill[.chest] ?? 0 > 0, "The known set still scores")
    }

    @Test("It is reported with its position and raw label")
    func reportsPositionAndLabel() throws {
        // The raw label is the thing that makes this fixable: it names exactly
        // what needs adding, and the index lets the UI mark the right row.
        let result = try LiftingXP.calculate(
            exercises: [exercise(id: "squat", sets: [
                set(100, 5),
                set(120, 3, .unrecognised("myorep_match")),
                set(100, 5)
            ])],
            at: date
        )

        #expect(result.unrecognisedSets.count == 1)
        let reported = try #require(result.unrecognisedSets.first)
        #expect(reported.exerciseID == "squat")
        #expect(reported.setIndex == 1)
        #expect(reported.rawType == "myorep_match")
    }

    @Test("The message names the type and says the effort was not scored")
    func gracefulMessage() {
        let reported = LiftingXP.UnrecognisedSet(
            exerciseID: "squat",
            setIndex: 1,
            rawType: "myorep_match"
        )
        #expect(reported.message == "Unrecognised effort type ‘myorep_match’. This effort hasn’t been scored.")
    }

    @Test("It cannot inflate the rolling best and depress everything else")
    func excludedFromRollingBest() throws {
        // The wider error. A heavy unknown set — an assisted or partial-range
        // variant, say — setting the e1RM denominator would quietly reduce the
        // intensity fraction of every other set in the session.
        let withHeavyUnknown = try LiftingXP.calculate(
            exercises: [exercise(sets: [
                set(100, 5),
                set(200, 1, .unrecognised("partial"))
            ])],
            at: date
        )
        let control = try LiftingXP.calculate(
            exercises: [exercise(sets: [set(100, 5)])],
            at: date
        )

        #expect(withHeavyUnknown.xpBySkill == control.xpBySkill)
        #expect(
            withHeavyUnknown.rollingBestsByExerciseID["bench"]?.peak
                == control.rollingBestsByExerciseID["bench"]?.peak
        )
    }

    @Test("A session of nothing but unrecognised sets scores zero and still reports")
    func entirelyUnrecognised() throws {
        let result = try LiftingXP.calculate(
            exercises: [exercise(sets: [
                set(100, 5, .unrecognised("cluster")),
                set(100, 5, .unrecognised("cluster"))
            ])],
            at: date
        )

        #expect(result.xpBySkill.isEmpty)
        #expect(result.unrecognisedSets.count == 2)
        #expect(result.unrecognisedSets.map(\.setIndex) == [0, 1])
    }

    @Test("A normal session reports nothing")
    func normalSessionIsClean() throws {
        // Non-empty means Hevy shipped a new set type. It must stay empty
        // otherwise, or the signal is worthless.
        let result = try LiftingXP.calculate(
            exercises: [exercise(sets: [
                set(60, 10, .warmup),
                set(100, 5),
                set(90, 8, .dropSet),
                set(100, 3, .failure)
            ])],
            at: date
        )
        #expect(result.unrecognisedSets.isEmpty)
    }

    @Test("An unrecognised set is not validated, so odd values cannot lose the session")
    func notValidated() throws {
        // There is no point rejecting the reps on a set that is not going to
        // be scored.
        let result = try LiftingXP.calculate(
            exercises: [exercise(sets: [
                set(100, 5),
                set(0, 0, .unrecognised("hold"))
            ])],
            at: date
        )
        #expect(result.unrecognisedSets.count == 1)
        #expect(result.xpBySkill[.chest] ?? 0 > 0)
    }
}
