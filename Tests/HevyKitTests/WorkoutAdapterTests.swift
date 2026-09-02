import FitnessXPCore
import Foundation
import Testing

@testable import HevyKit

private let adapterConfiguration = BodyweightConfiguration(bodyMassKilograms: 80)

private func exerciseTemplate(
    id: String,
    type: String,
    primary: HevyMuscleGroup,
    secondary: [HevyMuscleGroup] = [],
    isCustom: Bool? = false
) -> HevyExerciseTemplate {
    HevyExerciseTemplate(
        id: id,
        title: id,
        type: type,
        primaryMuscleGroup: primary,
        secondaryMuscleGroups: secondary,
        isCustom: isCustom
    )
}

private func hevySet(
    _ weight: Double?,
    _ reps: Double?,
    _ type: HevySetType? = .normal
) -> HevySet {
    HevySet(type: type, weightKg: weight, reps: reps)
}

@Suite("Workout adapter")
struct WorkoutAdapterTests {

    @Test("A barbell exercise becomes a scorable exercise with attribution")
    func barbellExercise() throws {
        let workout = HevyWorkout(id: "w1", exercises: [
            HevyExercise(
                title: "Bench Press",
                exerciseTemplateID: "t1",
                sets: [hevySet(100, 5), hevySet(100, 5)]
            )
        ])
        let result = WorkoutAdapter.adapt(
            workout: workout,
            templates: [
                "t1": exerciseTemplate(
                    id: "t1",
                    type: "weight_reps",
                    primary: .chest,
                    secondary: [.triceps]
                )
            ],
            configuration: adapterConfiguration
        )

        let exercise = try #require(result.exercises.first)
        #expect(result.exercises.count == 1)
        #expect(exercise.id == "t1")
        #expect(exercise.sets.count == 2)
        #expect(exercise.sets[0].weightKilograms == 100)
        #expect(exercise.attribution.map(\.skill) == [.chest, .triceps])
        #expect(exercise.attribution.map(\.share) == [1.0, 0.33])
        #expect(result.skipped.isEmpty)
    }

    @Test("A pull-up is scored against body mass")
    func bodyweightExercise() throws {
        let workout = HevyWorkout(id: "w1", exercises: [
            HevyExercise(
                title: "Pull Up",
                exerciseTemplateID: "t2",
                sets: [hevySet(nil, 8)]
            )
        ])
        let result = WorkoutAdapter.adapt(
            workout: workout,
            templates: [
                "t2": exerciseTemplate(
                    id: "t2",
                    type: "reps_only",
                    primary: .lats
                )
            ],
            configuration: adapterConfiguration
        )

        let exercise = try #require(result.exercises.first)
        #expect(exercise.sets[0].weightKilograms == 80)
        #expect(exercise.attribution.map(\.skill) == [.back])
    }

    @Test("Set types carry through, including unrecognised ones")
    func setTypesCarryThrough() throws {
        let workout = HevyWorkout(id: "w1", exercises: [
            HevyExercise(title: "Bench Press", exerciseTemplateID: "t1", sets: [
                hevySet(60, 10, .warmup),
                hevySet(100, 5, .normal),
                hevySet(100, 3, .failure),
                hevySet(90, 6, .unknown("cluster"))
            ])
        ])
        let result = WorkoutAdapter.adapt(
            workout: workout,
            templates: [
                "t1": exerciseTemplate(
                    id: "t1",
                    type: "weight_reps",
                    primary: .chest
                )
            ],
            configuration: adapterConfiguration
        )

        let exercise = try #require(result.exercises.first)
        #expect(exercise.sets.map(\.kind) == [
            .warmup, .normal, .failure, .unrecognised("cluster")
        ])
    }

    @Test("A missing set type is retained as unrecognised and scores nothing")
    func missingSetTypeIsUnrecognised() throws {
        let workout = HevyWorkout(id: "w1", exercises: [
            HevyExercise(
                title: "Bench Press",
                exerciseTemplateID: "t1",
                sets: [hevySet(100, 5, nil)]
            )
        ])
        let adapted = WorkoutAdapter.adapt(
            workout: workout,
            templates: [
                "t1": exerciseTemplate(
                    id: "t1",
                    type: "weight_reps",
                    primary: .chest
                )
            ],
            configuration: adapterConfiguration
        )

        let exercise = try #require(adapted.exercises.first)
        #expect(exercise.sets.map(\.kind) == [
            .unrecognised(WorkoutAdapter.missingSetTypeLabel)
        ])

        let scored = try LiftingXP.calculate(
            exercises: adapted.exercises,
            at: Date(timeIntervalSince1970: 1_700_000_000)
        )
        #expect(scored.xpBySkill.isEmpty)
        #expect(scored.rollingBestsByExerciseID.isEmpty)
        #expect(scored.unrecognisedSets.map(\.rawType) == [WorkoutAdapter.missingSetTypeLabel])
    }

    @Test("A custom template is skipped and reported")
    func customTemplateSkipped() {
        let workout = HevyWorkout(id: "w1", exercises: [
            HevyExercise(
                title: "My Bench Variation",
                exerciseTemplateID: "custom-1",
                sets: [hevySet(100, 5)]
            )
        ])
        let result = WorkoutAdapter.adapt(
            workout: workout,
            templates: [
                "custom-1": exerciseTemplate(
                    id: "custom-1",
                    type: "weight_reps",
                    primary: .chest,
                    isCustom: true
                )
            ],
            configuration: adapterConfiguration
        )

        #expect(result.exercises.isEmpty)
        #expect(result.skipped.count == 1)
        #expect(result.skipped[0].exerciseTitle == "My Bench Variation")
        #expect(result.skipped[0].reason.localizedCaseInsensitiveContains("custom"))
    }

    @Test("A template with unknown custom status is not assumed standard")
    func missingCustomStatusSkipped() {
        let workout = HevyWorkout(id: "w1", exercises: [
            HevyExercise(
                title: "Unclassified Bench",
                exerciseTemplateID: "unknown-1",
                sets: [hevySet(100, 5)]
            )
        ])
        let result = WorkoutAdapter.adapt(
            workout: workout,
            templates: [
                "unknown-1": exerciseTemplate(
                    id: "unknown-1",
                    type: "weight_reps",
                    primary: .chest,
                    isCustom: nil
                )
            ],
            configuration: adapterConfiguration
        )

        #expect(result.exercises.isEmpty)
        #expect(result.skipped.count == 1)
        #expect(result.skipped[0].reason.localizedCaseInsensitiveContains("custom"))
    }

    @Test("An exercise with no template is skipped, not guessed at")
    func missingTemplate() {
        let workout = HevyWorkout(id: "w1", exercises: [
            HevyExercise(
                title: "Mystery Lift",
                exerciseTemplateID: "t9",
                sets: [hevySet(100, 5)]
            )
        ])
        let result = WorkoutAdapter.adapt(
            workout: workout,
            templates: [:],
            configuration: adapterConfiguration
        )

        #expect(result.exercises.isEmpty)
        #expect(result.skipped.count == 1)
        #expect(result.skipped[0].exerciseTitle == "Mystery Lift")
        #expect(result.skipped[0].reason.contains("template"))
    }

    @Test("A duration exercise is skipped as not-lifting")
    func durationExercise() {
        let workout = HevyWorkout(id: "w1", exercises: [
            HevyExercise(
                title: "Plank",
                exerciseTemplateID: "t3",
                sets: [hevySet(nil, nil)]
            )
        ])
        let result = WorkoutAdapter.adapt(
            workout: workout,
            templates: [
                "t3": exerciseTemplate(
                    id: "t3",
                    type: "duration",
                    primary: .abdominals
                )
            ],
            configuration: adapterConfiguration
        )

        #expect(result.exercises.isEmpty)
        #expect(result.skipped.count == 1)
    }

    @Test("An unrecognised exercise type is skipped once and reported")
    func unrecognisedExerciseType() {
        let workout = HevyWorkout(id: "w1", exercises: [
            HevyExercise(
                title: "Isometric Hold",
                exerciseTemplateID: "t8",
                sets: [hevySet(20, 10), hevySet(20, 10)]
            )
        ])
        let result = WorkoutAdapter.adapt(
            workout: workout,
            templates: [
                "t8": exerciseTemplate(
                    id: "t8",
                    type: "isometric_hold",
                    primary: .forearms
                )
            ],
            configuration: adapterConfiguration
        )

        #expect(result.exercises.isEmpty)
        #expect(result.skipped.count == 1)
        #expect(result.skipped[0].reason.contains("isometric_hold"))
    }

    @Test("An exercise whose muscle groups map to nothing is skipped and reported")
    func unmappedMuscleGroups() {
        let workout = HevyWorkout(id: "w1", exercises: [
            HevyExercise(
                title: "Neck Curl",
                exerciseTemplateID: "t4",
                sets: [hevySet(20, 10)]
            )
        ])
        let result = WorkoutAdapter.adapt(
            workout: workout,
            templates: [
                "t4": exerciseTemplate(
                    id: "t4",
                    type: "weight_reps",
                    primary: .neck
                )
            ],
            configuration: adapterConfiguration
        )

        #expect(result.exercises.isEmpty)
        #expect(result.unmappedMuscleGroups == [.neck])
        #expect(result.skipped.count == 1)
    }

    @Test("Sets with no reps are dropped, keeping the rest of the exercise")
    func setsWithoutReps() throws {
        let workout = HevyWorkout(id: "w1", exercises: [
            HevyExercise(title: "Bench Press", exerciseTemplateID: "t1", sets: [
                hevySet(100, 5),
                hevySet(100, nil)
            ])
        ])
        let result = WorkoutAdapter.adapt(
            workout: workout,
            templates: [
                "t1": exerciseTemplate(
                    id: "t1",
                    type: "weight_reps",
                    primary: .chest
                )
            ],
            configuration: adapterConfiguration
        )

        #expect(try #require(result.exercises.first).sets.count == 1)
    }

    @Test("The same template twice in one workout is merged into one exercise")
    func duplicateTemplate() throws {
        let workout = HevyWorkout(id: "w1", exercises: [
            HevyExercise(
                title: "Bench Press",
                exerciseTemplateID: "t1",
                sets: [hevySet(100, 5)]
            ),
            HevyExercise(
                title: "Bench Press",
                exerciseTemplateID: "t1",
                sets: [hevySet(90, 8)]
            )
        ])
        let result = WorkoutAdapter.adapt(
            workout: workout,
            templates: [
                "t1": exerciseTemplate(
                    id: "t1",
                    type: "weight_reps",
                    primary: .chest
                )
            ],
            configuration: adapterConfiguration
        )

        #expect(result.exercises.count == 1)
        #expect(try #require(result.exercises.first).sets.count == 2)
        #expect(result.setSourcesByExerciseID["t1"] == [
            .init(sourceExerciseIndex: 0, sourceSetIndex: 0),
            .init(sourceExerciseIndex: 1, sourceSetIndex: 0)
        ])
    }

    @Test("An empty workout adapts to nothing without error")
    func emptyWorkout() {
        let result = WorkoutAdapter.adapt(
            workout: HevyWorkout(id: "w1", exercises: []),
            templates: [:],
            configuration: adapterConfiguration
        )
        #expect(result.exercises.isEmpty)
        #expect(result.skipped.isEmpty)
    }
}
