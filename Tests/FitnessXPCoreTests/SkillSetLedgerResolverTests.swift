import Foundation
import Testing

@testable import FitnessXPCore

private let skillSetLedgerOccurredAt = Date(timeIntervalSince1970: 1_788_270_000)

@Suite("Skill set ledger resolver")
struct SkillSetLedgerResolverTests {
    @Test("Only detailed earned exercise rows can open set detail")
    func eligibilityFailsClosed() {
        #expect(SkillSetLedgerResolver.isEligible(entry(kind: "EARNED")))
        #expect(!SkillSetLedgerResolver.isEligible(entry(kind: "granted")))
        #expect(!SkillSetLedgerResolver.isEligible(entry(detailsAvailable: false)))
        #expect(!SkillSetLedgerResolver.isEligible(entry(exerciseIndex: nil)))
        #expect(!SkillSetLedgerResolver.isEligible(entry(exerciseIndex: -1)))
        #expect(!SkillSetLedgerResolver.isEligible(entry(exerciseTitle: nil)))
        #expect(!SkillSetLedgerResolver.isEligible(entry(exerciseTitle: "  ")))
        #expect(throws: SkillSetLedgerResolutionError.ineligibleEntry) {
            try SkillSetLedgerResolver.resolve(
                entry: entry(kind: "granted"),
                skill: .biceps,
                workout: workout()
            )
        }
    }

    @Test("A matching row resolves with mixed and unscored set context intact")
    func resolvesMatchingExerciseWithoutDroppingContext() throws {
        let expectedExercise = exercise()

        let resolved = try SkillSetLedgerResolver.resolve(
            entry: entry(),
            skill: .biceps,
            workout: workout(exercises: [
                exercise(index: 0, title: expectedExercise.title),
                expectedExercise
            ])
        )

        #expect(resolved == expectedExercise)
        #expect(resolved.sets.count == 4)
        #expect(resolved.sets[0].totalXP == 50)
        #expect(resolved.sets[1].attributions.first?.xp == 0)
        #expect(resolved.sets[2].attributions.map(\.skill) == ["forearms"])
        #expect(!resolved.sets[3].isScored)
    }

    @Test("Workout ID, title and completion date must all match the ledger row")
    func validatesWorkoutIdentity() {
        let ledgerEntry = entry()

        #expect(throws: SkillSetLedgerResolutionError.workoutIdentityMismatch) {
            try SkillSetLedgerResolver.resolve(
                entry: ledgerEntry,
                skill: .biceps,
                workout: workout(id: "another-workout")
            )
        }
        #expect(throws: SkillSetLedgerResolutionError.workoutIdentityMismatch) {
            try SkillSetLedgerResolver.resolve(
                entry: ledgerEntry,
                skill: .biceps,
                workout: workout(title: "Another workout")
            )
        }
        #expect(throws: SkillSetLedgerResolutionError.workoutIdentityMismatch) {
            try SkillSetLedgerResolver.resolve(
                entry: ledgerEntry,
                skill: .biceps,
                workout: workout(endedAt: skillSetLedgerOccurredAt.addingTimeInterval(1))
            )
        }
    }

    @Test("The linked exercise occurrence and title must resolve uniquely")
    func validatesExerciseIdentity() {
        let ledgerEntry = entry()

        #expect(throws: SkillSetLedgerResolutionError.exerciseOccurrenceMismatch) {
            try SkillSetLedgerResolver.resolve(
                entry: ledgerEntry,
                skill: .biceps,
                workout: workout(exercises: [exercise(index: 4)])
            )
        }
        #expect(throws: SkillSetLedgerResolutionError.exerciseOccurrenceMismatch) {
            try SkillSetLedgerResolver.resolve(
                entry: ledgerEntry,
                skill: .biceps,
                workout: workout(exercises: [exercise(), exercise()])
            )
        }
        #expect(throws: SkillSetLedgerResolutionError.exerciseIdentityMismatch) {
            try SkillSetLedgerResolver.resolve(
                entry: ledgerEntry,
                skill: .biceps,
                workout: workout(exercises: [exercise(title: "Hammer Curl")])
            )
        }
    }

    @Test("Duplicate or missing selected-skill attribution fails closed")
    func validatesSelectedAttributionShape() {
        let duplicated = exercise(sets: [
            scoredSet(
                index: 0,
                attributions: [
                    .init(skill: .biceps, xp: 20),
                    .init(skill: .biceps, xp: 20)
                ]
            ),
            scoredSet(index: 1, attributions: [.init(skill: .biceps, xp: 0)])
        ])
        #expect(
            throws: SkillSetLedgerResolutionError
                .duplicateSelectedSkillAttribution(setIndex: 0)
        ) {
            try SkillSetLedgerResolver.resolve(
                entry: entry(),
                skill: .biceps,
                workout: workout(exercises: [duplicated])
            )
        }

        let missing = exercise(sets: [
            scoredSet(index: 0, attributions: [.init(skill: .biceps, xp: 40)]),
            scoredSet(index: 1, attributions: [.init(skill: .forearms, xp: 10)])
        ])
        #expect(
            throws: SkillSetLedgerResolutionError.selectedAttributionCountMismatch(
                expected: 2,
                actual: 1
            )
        ) {
            try SkillSetLedgerResolver.resolve(
                entry: entry(),
                skill: .biceps,
                workout: workout(exercises: [missing])
            )
        }
    }

    @Test("Unscored sets cannot carry attribution for any skill")
    func rejectsUnscoredAttribution() {
        let invalid = exercise(sets: [
            scoredSet(index: 0, attributions: [.init(skill: .biceps, xp: 40)]),
            scoredSet(index: 1, attributions: [.init(skill: .biceps, xp: 0)]),
            unscoredSet(
                index: 2,
                attributions: [.init(skill: .forearms, xp: 5)]
            )
        ])

        #expect(
            throws: SkillSetLedgerResolutionError.unscoredSetHasAttributions(
                setIndex: 2
            )
        ) {
            try SkillSetLedgerResolver.resolve(
                entry: entry(),
                skill: .biceps,
                workout: workout(exercises: [invalid])
            )
        }
    }

    @Test("Ledger and set XP must be finite and nonnegative")
    func validatesNumericXP() {
        #expect(throws: SkillSetLedgerResolutionError.invalidLedgerEntry) {
            try SkillSetLedgerResolver.resolve(
                entry: entry(xp: .infinity),
                skill: .biceps,
                workout: workout()
            )
        }
        #expect(throws: SkillSetLedgerResolutionError.invalidLedgerEntry) {
            try SkillSetLedgerResolver.resolve(
                entry: entry(setCount: -1),
                skill: .biceps,
                workout: workout()
            )
        }

        let invalidSet = exercise(sets: [
            scoredSet(index: 0, attributions: [.init(skill: .biceps, xp: -1)])
        ])
        #expect(
            throws: SkillSetLedgerResolutionError.invalidAttributionXP(setIndex: 0)
        ) {
            try SkillSetLedgerResolver.resolve(
                entry: entry(setCount: 1, xp: 0),
                skill: .biceps,
                workout: workout(exercises: [invalidSet])
            )
        }
    }

    @Test("Selected XP uses the shared absolute and relative tolerance")
    func reconcilesSelectedXPWithinToleranceOnly() throws {
        let absoluteExercise = exercise(sets: [
            scoredSet(index: 0, attributions: [.init(skill: .biceps, xp: 100)])
        ])
        _ = try SkillSetLedgerResolver.resolve(
            entry: entry(setCount: 1, xp: 100 + 5e-9),
            skill: .biceps,
            workout: workout(exercises: [absoluteExercise])
        )
        #expect(throws: SkillSetLedgerResolutionError.selectedXPMismatch) {
            try SkillSetLedgerResolver.resolve(
                entry: entry(setCount: 1, xp: 100 + 2e-8),
                skill: .biceps,
                workout: workout(exercises: [absoluteExercise])
            )
        }

        let largeXP = 1_000_000_000_000.0
        let relativeExercise = exercise(sets: [
            scoredSet(index: 0, attributions: [.init(skill: .biceps, xp: largeXP)])
        ])
        _ = try SkillSetLedgerResolver.resolve(
            entry: entry(setCount: 1, xp: largeXP + 0.5),
            skill: .biceps,
            workout: workout(exercises: [relativeExercise])
        )
        #expect(throws: SkillSetLedgerResolutionError.selectedXPMismatch) {
            try SkillSetLedgerResolver.resolve(
                entry: entry(setCount: 1, xp: largeXP + 2),
                skill: .biceps,
                workout: workout(exercises: [relativeExercise])
            )
        }
    }

    @Test("Summary-only workout detail is never resolved")
    func rejectsSummaryOnlyWorkout() {
        #expect(throws: SkillSetLedgerResolutionError.workoutDetailUnavailable) {
            try SkillSetLedgerResolver.resolve(
                entry: entry(),
                skill: .biceps,
                workout: workout(detailsAvailable: false)
            )
        }
    }

    private func entry(
        kind: String = "earned",
        detailsAvailable: Bool = true,
        exerciseIndex: Int? = 2,
        exerciseTitle: String? = "Cable Curl",
        setCount: Int = 2,
        xp: Double = 40
    ) -> SkillLedgerEntryPayload {
        SkillLedgerEntryPayload(
            id: "xp-1-exercise-2",
            workoutID: "workout-1",
            workoutTitle: "Arms Day",
            occurredAt: skillSetLedgerOccurredAt,
            exerciseIndex: exerciseIndex,
            exerciseTitle: exerciseTitle,
            setCount: setCount,
            xp: xp,
            kind: kind,
            detailsAvailable: detailsAvailable
        )
    }

    private func workout(
        id: String = "workout-1",
        title: String = "Arms Day",
        endedAt: Date = skillSetLedgerOccurredAt,
        exercises: [WorkoutExercisePayload]? = nil,
        detailsAvailable: Bool = true
    ) -> WorkoutDetailPayload {
        let exercises = exercises ?? [exercise()]
        return WorkoutDetailPayload(
            id: id,
            title: title,
            startedAt: endedAt.addingTimeInterval(-3_600),
            endedAt: endedAt,
            attributions: exercises.flatMap(\.attributions),
            exercises: exercises,
            detailsAvailable: detailsAvailable,
            detailMessage: detailsAvailable ? nil : "Set detail was not recorded."
        )
    }

    private func exercise(
        index: Int = 2,
        title: String = "Cable Curl",
        sets: [WorkoutSetPayload]? = nil
    ) -> WorkoutExercisePayload {
        WorkoutExercisePayload(
            index: index,
            title: title,
            templateID: "cable-curl",
            sets: sets ?? [
                scoredSet(
                    index: 0,
                    attributions: [
                        .init(skill: .biceps, xp: 40),
                        .init(skill: .forearms, xp: 10)
                    ]
                ),
                scoredSet(
                    index: 1,
                    attributions: [.init(skill: .biceps, xp: 0)]
                ),
                scoredSet(
                    index: 2,
                    attributions: [.init(skill: .forearms, xp: 20)]
                ),
                unscoredSet(index: 3)
            ]
        )
    }

    private func scoredSet(
        index: Int,
        attributions: [WorkoutXPAttributionPayload]
    ) -> WorkoutSetPayload {
        WorkoutSetPayload(
            index: index,
            type: "normal",
            weightKilograms: 20,
            repetitions: 10,
            distanceMetres: nil,
            durationSeconds: nil,
            rpe: 8,
            attributions: attributions,
            isScored: true,
            message: nil
        )
    }

    private func unscoredSet(
        index: Int,
        attributions: [WorkoutXPAttributionPayload] = []
    ) -> WorkoutSetPayload {
        WorkoutSetPayload(
            index: index,
            type: "future_set_type",
            weightKilograms: 15,
            repetitions: 8,
            distanceMetres: nil,
            durationSeconds: nil,
            rpe: nil,
            attributions: attributions,
            isScored: false,
            message: "This set type was not scored."
        )
    }
}
