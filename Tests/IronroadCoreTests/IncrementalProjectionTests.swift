import Foundation
import Testing

@testable import IronroadCore

private let incrementalEpoch = Date(timeIntervalSince1970: 1_700_000_000)
private let incrementalDay: Double = 86_400

private func incrementalDate(_ days: Double) -> Date {
    incrementalEpoch.addingTimeInterval(days * incrementalDay)
}

private func incrementalExercise(
    id: String,
    skill: Skill,
    weight: Double,
    kind: LiftingXP.SetKind = .normal
) -> LiftingXP.Exercise {
    .init(
        id: id,
        sets: [.init(weightKilograms: weight, repetitions: 5, kind: kind)],
        attribution: [.init(skill: skill, share: 1)]
    )
}

private func incrementalWorkout(
    id: String,
    days: Double,
    exercise: LiftingXP.Exercise,
    bodyMassKilograms: Double?,
    deleted: Bool = false,
    frozen: FrozenWorkoutRecord? = nil,
    modifiersByExerciseID: [String: [Skill: Double]] = [:]
) -> ProjectionEntry {
    .workout(WorkoutEntry(
        id: id,
        occurredAt: incrementalDate(days),
        scoringVersion: ScoringVersion.v2.id,
        exercises: [exercise],
        energyMultiplier: 1,
        bodyMassKilograms: bodyMassKilograms,
        deleted: deleted,
        frozen: frozen,
        modifiersByExerciseID: modifiersByExerciseID
    ))
}

@Suite("Incremental projection")
struct IncrementalProjectionTests {

    @Test("An accumulator preserves every replay row and state across calibration history")
    func accumulatorMatchesReplayAcrossCalibrationHistory() throws {
        let frozen = FrozenWorkoutRecord(setXP: [
            .init(exerciseIndex: 0, setIndex: 0, skill: .chest, xp: 123.45)
        ])
        let stream: [ProjectionEntry] = [
            .grant(.init(id: "lamp", occurredAt: incrementalDate(0), xpBySkill: [.chest: 250])),
            .derivedAward(.init(
                id: "mindful", occurredAt: incrementalDate(1), scoringVersion: ScoringVersion.v2.id,
                xpBySkill: [.prayer: 180], source: "healthkit.mindful-minutes"
            )),
            incrementalWorkout(
                id: "legacy", days: 2,
                exercise: .init(
                    id: "bench", sets: [.init(weightKilograms: 100, repetitions: 5, kind: .normal)], attribution: []
                ),
                bodyMassKilograms: 80,
                frozen: frozen
            ),
            incrementalWorkout(
                id: "modified", days: 4,
                exercise: incrementalExercise(id: "row", skill: .back, weight: 90, kind: .failure),
                bodyMassKilograms: 80,
                modifiersByExerciseID: ["row": [.back: 1.1]]
            ),
            incrementalWorkout(
                id: "deleted", days: 6,
                exercise: incrementalExercise(id: "bench", skill: .chest, weight: 500),
                bodyMassKilograms: 80,
                deleted: true
            ),
            incrementalWorkout(
                id: "after-break", days: 60,
                exercise: incrementalExercise(id: "bench", skill: .chest, weight: 105),
                bodyMassKilograms: 92
            )
        ]
        let versions = ScoringVersion.registry
        let horizon = incrementalDate(90)
        let expected = try Projection.replay(stream: stream, versions: versions, evaluateDecayThrough: horizon)

        var accumulator = Projection.Accumulator(versions: versions)
        for entry in stream.prefix(5) {
            try accumulator.append(entry)
        }

        let midnightReport = try accumulator.snapshot(evaluateDecayThrough: incrementalDate(40))
        let noonReport = try accumulator.snapshot(evaluateDecayThrough: incrementalDate(40.5))
        let expectedMidnight = try Projection.replay(
            stream: Array(stream.prefix(5)), versions: versions, evaluateDecayThrough: incrementalDate(40)
        )
        let expectedNoon = try Projection.replay(
            stream: Array(stream.prefix(5)), versions: versions, evaluateDecayThrough: incrementalDate(40.5)
        )
        #expect(midnightReport == expectedMidnight)
        #expect(noonReport == expectedNoon)

        try accumulator.append(stream[5])

        #expect(accumulator.rollingBests["bench"] == expected.rollingBests["bench"])
        #expect(accumulator.lastBaseAward == expected.baseAwards.last)
        #expect(accumulator.lastMovePointAward == expected.movePointAwards.last)
        let lastScoringResult = try #require(accumulator.lastWorkoutScoringResult)
        #expect(lastScoringResult.baseBeforeP.xpBySkill.values.reduce(0, +) == expected.baseAwards.last?.baseXPBeforeP)
        #expect(try accumulator.totals(evaluateDecayThrough: horizon) == expected.totals)
        #expect(try accumulator.snapshot(evaluateDecayThrough: horizon) == expected)
    }

    @Test("An accumulator rejects invalid versions, entries, and chronological reversals")
    func accumulatorRejectsInvalidInput() throws {
        let versions = ScoringVersion.registry
        var accumulator = Projection.Accumulator(versions: versions)

        #expect(throws: Projection.Error.invalidEntry) {
            try accumulator.append(.grant(.init(id: "", occurredAt: incrementalDate(0), xpBySkill: [.chest: 1])))
        }

        let unknownVersion = ScoringVersion.v2.id + 10_000
        #expect(throws: Projection.Error.unsupportedScoringVersion(unknownVersion)) {
            try accumulator.append(.derivedAward(.init(
                id: "unknown", occurredAt: incrementalDate(0), scoringVersion: unknownVersion,
                xpBySkill: [.prayer: 1], source: "test"
            )))
        }

        try accumulator.append(.grant(.init(id: "later", occurredAt: incrementalDate(2), xpBySkill: [.chest: 1])))
        #expect(throws: Projection.Error.invalidEntry) {
            try accumulator.append(.grant(.init(id: "earlier", occurredAt: incrementalDate(1), xpBySkill: [.chest: 1])))
        }
        try accumulator.append(incrementalWorkout(
            id: "same-instant", days: 3,
            exercise: incrementalExercise(id: "bench", skill: .chest, weight: 80), bodyMassKilograms: 80
        ))
        #expect(throws: Projection.Error.invalidEntry) {
            try accumulator.append(.grant(.init(
                id: "same-instant", occurredAt: incrementalDate(3), xpBySkill: [.chest: 1]
            )))
        }
        #expect(throws: Projection.Error.invalidEntry) {
            try accumulator.snapshot(evaluateDecayThrough: Date(timeIntervalSince1970: .nan))
        }
    }

    @Test("An unsupported workout version is rejected before it replaces the current scoring result")
    func unsupportedWorkoutVersionDoesNotReplaceCurrentResult() throws {
        var accumulator = Projection.Accumulator(versions: ScoringVersion.registry)
        try accumulator.append(incrementalWorkout(
            id: "scored", days: 0,
            exercise: incrementalExercise(id: "bench", skill: .chest, weight: 80), bodyMassKilograms: 80
        ))
        let scoredResult = try #require(accumulator.lastWorkoutScoringResult)

        let unknownVersion = ScoringVersion.v2.id + 10_000
        let unsupported = WorkoutEntry(
            id: "unsupported", occurredAt: incrementalDate(1), scoringVersion: unknownVersion,
            exercises: [incrementalExercise(id: "bench", skill: .chest, weight: 85)],
            energyMultiplier: 1, bodyMassKilograms: 80, deleted: false
        )
        #expect(throws: Projection.Error.unsupportedScoringVersion(unknownVersion)) {
            try accumulator.append(.workout(unsupported))
        }
        #expect(accumulator.lastWorkoutScoringResult == scoredResult)
    }
}
