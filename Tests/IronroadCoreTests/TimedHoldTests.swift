import Foundation
import Testing

@testable import IronroadCore

/// A timed hold is a bodyweight set whose repetitions are its seconds over
/// a tempo (`docs/superpowers/specs/2026-09-14-timed-holds-design.md`).
/// The maths lives in one function so ingest and replay cannot disagree.
@Suite("Timed holds")
struct TimedHoldTests {
    private let sessionDate = Date(timeIntervalSince1970: 2_000_000_000)

    @Test("Hold seconds divide by the tempo into repetitions")
    func repetitionsFromSeconds() throws {
        #expect(LiftingXP.holdRepetitions(durationSeconds: 51, secondsPerRepetition: 3) == 17)
        let plank = try #require(LiftingXP.holdRepetitions(durationSeconds: 41, secondsPerRepetition: 3))
        #expect(abs(plank - 41.0 / 3) < 1e-12)
    }

    @Test("A missing or invalid duration scores no repetitions", arguments: [
        nil, 0.0, -5.0, Double.nan, Double.infinity
    ] as [Double?])
    func invalidDuration(seconds: Double?) {
        #expect(LiftingXP.holdRepetitions(durationSeconds: seconds, secondsPerRepetition: 3) == nil)
    }

    @Test("An invalid tempo scores no repetitions", arguments: [0.0, -3.0, Double.nan, Double.infinity])
    func invalidTempo(tempo: Double) {
        #expect(LiftingXP.holdRepetitions(durationSeconds: 40, secondsPerRepetition: tempo) == nil)
    }

    @Test("The default constants do not score holds")
    func defaultConstantsHaveNoTempo() {
        #expect(LiftingXP.Constants.default.holdSecondsPerRepetition == nil)
    }

    @Test("Constants reject a non-positive or non-finite tempo", arguments: [0.0, -1.0, Double.nan])
    func constantsRejectBadTempo(tempo: Double) {
        let constants = LiftingXP.Constants(holdSecondsPerRepetition: tempo)
        #expect(throws: LiftingXP.Error.invalidConstants) {
            try LiftingXP.calculate(exercises: [], at: sessionDate, constants: constants)
        }
    }

    @Test("A hold expressed as repetitions scores through the ordinary engine")
    func holdScoresAsBodyweightSet() throws {
        let reps = try #require(LiftingXP.holdRepetitions(durationSeconds: 51, secondsPerRepetition: 3))
        let result = try LiftingXP.calculate(
            exercises: [
                .init(
                    id: "plank",
                    sets: [.init(weightKilograms: 80, repetitions: reps, kind: .normal)],
                    attribution: [.init(skill: .core, share: 1)]
                )
            ],
            at: sessionDate
        )
        let best = 80 * (1 + reps / 30)
        let expected = reps * 100 * pow(80 / best, 2.5)
        #expect(abs((result.xpBySkill[.core] ?? 0) - expected) < 1e-9)
        #expect(abs((result.rollingBestsByExerciseID["plank"]?.peak ?? 0) - best) < 1e-9)
        #expect(result.setResults.first?.isScored == true)
    }

    @Test("A hold without a valid time has its own reason")
    func holdTimeMessage() {
        #expect(IngestCopy.missingOrInvalidHoldTime.message
            == "Missing or invalid hold time. This effort hasn’t been scored.")
        #expect(IngestCopy.allCases.contains(.missingOrInvalidHoldTime))
    }
}
