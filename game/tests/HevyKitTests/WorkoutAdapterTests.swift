import IronroadCore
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

private let holdConstants = LiftingXP.Constants(holdSecondsPerRepetition: 3)

private func holdSet(_ seconds: Double?, _ type: HevySetType? = .normal) -> HevySet {
    HevySet(type: type, durationSeconds: seconds)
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

    /// One custom template under one scoring version's own constants.
    private func adaptVariation(isCustom: Bool?, under version: ScoringVersion) -> AdaptedWorkout {
        WorkoutAdapter.adapt(
            workout: HevyWorkout(id: "w1", exercises: [
                HevyExercise(
                    title: "My Bench Variation",
                    exerciseTemplateID: "custom-1",
                    sets: [hevySet(60, 10, .warmup), hevySet(100, 5)]
                )
            ]),
            templates: [
                "custom-1": exerciseTemplate(
                    id: "custom-1",
                    type: "weight_reps",
                    primary: .chest,
                    secondary: [.triceps],
                    isCustom: isCustom
                )
            ],
            configuration: adapterConfiguration,
            lifting: version.lifting
        )
    }

    @Test("v1 to v7 skip a custom template, each saying so",
          arguments: [ScoringVersion.v1, .v2, .v3, .v4, .v5, .v6, .v7])
    func customTemplateSkippedBeforeV8(_ version: ScoringVersion) {
        let result = adaptVariation(isCustom: true, under: version)
        #expect(result.exercises.isEmpty)
        #expect(result.skipped.map(\.reason) == [IngestCopy.customExerciseNotScored.message])
        #expect(result.setSourcesByExerciseID.isEmpty)
    }

    @Test("v8 scores a custom template exactly as it would the same built-in one")
    func customTemplateScoresUnderV8() throws {
        let custom = adaptVariation(isCustom: true, under: .v8)
        let exercise = try #require(custom.exercises.first)
        #expect(exercise.id == "custom-1")
        #expect(exercise.sets.map(\.weightKilograms) == [60, 100])
        #expect(exercise.sets.map(\.kind) == [.warmup, .normal])
        // No authored row, so Hevy's own tags: the main muscle in full and
        // the supporting one at a third.
        #expect(exercise.attribution.map(\.skill) == [.chest, .triceps])
        #expect(exercise.attribution.map(\.share) == [1.0, 0.33])
        #expect(custom.skipped.isEmpty)
        #expect(custom == adaptVariation(isCustom: false, under: .v8))
    }

    @Test("A template that does not say whether it is custom is skipped under every version")
    func missingCustomStatusSkippedUnderEveryVersion() {
        for version in ScoringVersion.registry.values {
            let result = adaptVariation(isCustom: nil, under: version)
            #expect(result.exercises.isEmpty, "v\(version.id)")
            #expect(result.skipped.map(\.reason) == [IngestCopy.customTemplateFlagMissing.message], "v\(version.id)")
        }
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

    @Test("A timed hold is skipped when the constants set no tempo")
    func timedHoldWithoutTempoIsSkipped() {
        let workout = HevyWorkout(id: "w1", exercises: [
            HevyExercise(title: "Plank", exerciseTemplateID: "t3", sets: [holdSet(41)])
        ])
        let result = WorkoutAdapter.adapt(
            workout: workout,
            templates: ["t3": exerciseTemplate(id: "t3", type: "duration", primary: .abdominals)],
            configuration: adapterConfiguration
        )

        #expect(result.exercises.isEmpty)
        #expect(result.skipped.count == 1)
        #expect(result.skipped[0].reason == IngestCopy.timedOrMeasuredNotScored.message)
        #expect(result.skipped[0].sourceSetIndex == nil)
    }

    @Test("A timed hold scores as a bodyweight set of seconds over the tempo")
    func timedHoldScoresAsBodyweightSet() throws {
        let workout = HevyWorkout(id: "w1", exercises: [
            HevyExercise(title: "Plank", exerciseTemplateID: "t3", sets: [
                holdSet(51), holdSet(30), holdSet(31, .failure)
            ])
        ])
        let result = WorkoutAdapter.adapt(
            workout: workout,
            templates: ["t3": exerciseTemplate(id: "t3", type: "duration", primary: .abdominals)],
            configuration: adapterConfiguration,
            lifting: holdConstants
        )

        #expect(result.skipped.isEmpty)
        let exercise = try #require(result.exercises.first)
        #expect(exercise.id == "t3")
        #expect(exercise.attribution == [.init(skill: .core, share: 1)])
        #expect(exercise.sets.map(\.weightKilograms) == [80, 80, 80])
        #expect(exercise.sets.map(\.kind) == [.normal, .normal, .failure])
        let reps = exercise.sets.map(\.repetitions)
        #expect(reps.count == 3)
        #expect(abs(reps[0] - 17) < 1e-12)
        #expect(abs(reps[1] - 10) < 1e-12)
        #expect(abs(reps[2] - 31.0 / 3) < 1e-12)
        #expect(result.setSourcesByExerciseID["t3"]?.map(\.sourceSetIndex) == [0, 1, 2])
    }

    @Test("A hold without a valid time is skipped with its own reason")
    func holdWithoutTimeIsSkipped() throws {
        let workout = HevyWorkout(id: "w1", exercises: [
            HevyExercise(title: "Plank", exerciseTemplateID: "t3", sets: [
                holdSet(nil), holdSet(0), holdSet(40)
            ])
        ])
        let result = WorkoutAdapter.adapt(
            workout: workout,
            templates: ["t3": exerciseTemplate(id: "t3", type: "duration", primary: .abdominals)],
            configuration: adapterConfiguration,
            lifting: holdConstants
        )

        let exercise = try #require(result.exercises.first)
        #expect(exercise.sets.count == 1)
        #expect(abs(exercise.sets[0].repetitions - 40.0 / 3) < 1e-12)
        #expect(result.skipped.map(\.sourceSetIndex) == [0, 1])
        #expect(result.skipped.allSatisfy { $0.reason == IngestCopy.missingOrInvalidHoldTime.message })
        #expect(result.setSourcesByExerciseID["t3"]?.map(\.sourceSetIndex) == [2])
    }

    @Test("Distance work stays unscored under a hold tempo")
    func distanceWorkStaysUnscored() {
        let workout = HevyWorkout(id: "w1", exercises: [
            HevyExercise(title: "Running", exerciseTemplateID: "t4", sets: [
                HevySet(type: .normal, distanceMeters: 5000, durationSeconds: 1500)
            ])
        ])
        let result = WorkoutAdapter.adapt(
            workout: workout,
            templates: ["t4": exerciseTemplate(id: "t4", type: "distance_duration", primary: .cardio)],
            configuration: adapterConfiguration,
            lifting: holdConstants
        )

        #expect(result.exercises.isEmpty)
        #expect(result.skipped.map(\.reason) == [IngestCopy.timedOrMeasuredNotScored.message])
    }

    @Test("An unrecognised set type on a hold stays a marked, unscored row")
    func unrecognisedHoldSetStaysMarked() throws {
        let workout = HevyWorkout(id: "w1", exercises: [
            HevyExercise(title: "Plank", exerciseTemplateID: "t3", sets: [
                holdSet(40, .unknown("tempo")), holdSet(40)
            ])
        ])
        let result = WorkoutAdapter.adapt(
            workout: workout,
            templates: ["t3": exerciseTemplate(id: "t3", type: "duration", primary: .abdominals)],
            configuration: adapterConfiguration,
            lifting: holdConstants
        )

        let exercise = try #require(result.exercises.first)
        #expect(exercise.sets.count == 2)
        #expect(exercise.sets[0].kind == .unrecognised("tempo"))
        #expect(exercise.sets[0].repetitions == 0)
        #expect(exercise.sets[1].kind == .normal)
        #expect(result.skipped.isEmpty)
    }

    @Test("A hold on a template with no mapped muscle group scores nothing")
    func holdWithoutMappedMuscleScoresNothing() {
        let workout = HevyWorkout(id: "w1", exercises: [
            HevyExercise(title: "Jump Rope", exerciseTemplateID: "t5", sets: [holdSet(600)])
        ])
        let result = WorkoutAdapter.adapt(
            workout: workout,
            templates: ["t5": exerciseTemplate(id: "t5", type: "duration", primary: .cardio)],
            configuration: adapterConfiguration,
            lifting: holdConstants
        )

        #expect(result.exercises.isEmpty)
        #expect(result.skipped.map(\.reason) == [IngestCopy.noMuscleGroupMapping.message])
        #expect(result.unmappedMuscleGroups == [.cardio])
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

    @Test("A row that became an activity says so; the default keeps today's message")
    func activityRowsAreLabelled() throws {
        let rowing = HevyExerciseTemplate(id: "0222DB42", title: "Rowing Machine", type: "distance_duration",
                                          primaryMuscleGroup: .cardio, secondaryMuscleGroups: [], isCustom: false)
        let hiit = HevyExerciseTemplate(id: "023947AB", title: "HIIT", type: "duration",
                                        primaryMuscleGroup: .cardio, secondaryMuscleGroups: [], isCustom: false)
        let workout = HevyWorkout(id: "w", startTime: "2026-09-19T09:30:00Z", exercises: [
            HevyExercise(title: "Rowing Machine", exerciseTemplateID: "0222DB42",
                         sets: [HevySet(type: .normal, distanceMeters: 1000, durationSeconds: 300)]),
            HevyExercise(title: "HIIT", exerciseTemplateID: "023947AB",
                         sets: [HevySet(type: .normal, durationSeconds: 600)]),
        ])
        let templates = ["0222DB42": rowing, "023947AB": hiit]
        let today = WorkoutAdapter.adapt(workout: workout, templates: templates,
                                         configuration: .init(bodyMassKilograms: 80), lifting: ScoringVersion.v6.lifting)
        #expect(today.skipped.map(\.reason) == [IngestCopy.timedOrMeasuredNotScored.message,
                                                IngestCopy.noMuscleGroupMapping.message])
        let labelled = WorkoutAdapter.adapt(workout: workout, templates: templates,
                                            configuration: .init(bodyMassKilograms: 80), lifting: ScoringVersion.v6.lifting,
                                            activityExerciseIndices: [0, 1])
        #expect(labelled.skipped.map(\.reason) == [IngestCopy.scoredAsSeparateActivity.message,
                                                   IngestCopy.scoredAsSeparateActivity.message])
        #expect(labelled.exercises == today.exercises)
    }
}
