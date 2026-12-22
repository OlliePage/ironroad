import IronroadCore
import Foundation
import HevyKit
import Testing

@testable import IronroadServer

private let scoringConfiguration = BodyweightConfiguration(bodyMassKilograms: 80)

private struct StubTemplates: ExerciseTemplateProviding {
    let values: [String: HevyExerciseTemplate]

    func templates(forIDs ids: [String]) async throws -> [String: HevyExerciseTemplate] {
        values.filter { ids.contains($0.key) }
    }
}

/// Scripts a fixed sequence of `dropRoll()` values so a test can assert
/// exactly which roll each draw received. `@unchecked Sendable` because the
/// processor's serialization gate means these calls never actually overlap;
/// see the other scripted-clock/fixture test doubles in this codebase for
/// the same pattern.
private final class SequencedRolls: @unchecked Sendable {
    private var values: [Double]

    init(_ values: [Double]) {
        self.values = values
    }

    func next() -> Double {
        guard !values.isEmpty else { return 0.999 }
        return values.removeFirst()
    }
}

/// Records every call the `diaryMaterialise` hook (`nt-diary-notices`)
/// receives, so a test can assert on the count without a real diary store.
private actor CallRecorder {
    private(set) var dates: [Date] = []
    func record(_ date: Date) { dates.append(date) }
}


private func benchTemplate() -> HevyExerciseTemplate {
    HevyExerciseTemplate(
        id: "t1",
        title: "Bench Press",
        type: "weight_reps",
        primaryMuscleGroup: .chest,
        secondaryMuscleGroups: [.triceps],
        isCustom: false
    )
}

private func benchWorkout(id: String = "w1") -> HevyWorkout {
    HevyWorkout(
        id: id,
        startTime: "2026-09-01T10:00:00Z",
        exercises: [
            HevyExercise(
                title: "Bench Press",
                exerciseTemplateID: "t1",
                sets: [HevySet(type: .normal, weightKg: 100, reps: 5)]
            )
        ]
    )
}

private func makeProcessor(
    workout: HevyWorkout = benchWorkout(),
    store: RecordingWorkoutScoreStore,
    diaryMaterialise: (@Sendable (Date) async throws -> Void)? = nil
) -> ScoringWorkoutProcessor {
    ScoringWorkoutProcessor(
        fetchWorkout: { _ in workout },
        templates: StubTemplates(values: ["t1": benchTemplate()]),
        scoreStore: store,
        configuration: scoringConfiguration,
        diaryMaterialise: diaryMaterialise
    )
}

private func plankTemplate() -> HevyExerciseTemplate {
    HevyExerciseTemplate(
        id: "t2",
        title: "Plank",
        type: "duration",
        primaryMuscleGroup: .abdominals,
        secondaryMuscleGroups: [],
        isCustom: false
    )
}

private func plankWorkout(id: String = "w2") -> HevyWorkout {
    HevyWorkout(
        id: id,
        startTime: "2026-09-14T10:00:00Z",
        exercises: [
            HevyExercise(
                title: "Plank",
                exerciseTemplateID: "t2",
                sets: [
                    HevySet(type: .normal, durationSeconds: 51),
                    HevySet(type: .normal, durationSeconds: 30),
                    HevySet(type: .normal, durationSeconds: 31)
                ]
            )
        ]
    )
}

private func makePlankProcessor(
    store: RecordingWorkoutScoreStore,
    version: ScoringVersion = .current
) -> ScoringWorkoutProcessor {
    ScoringWorkoutProcessor(
        fetchWorkout: { _ in plankWorkout() },
        templates: StubTemplates(values: ["t2": plankTemplate()]),
        scoreStore: store,
        configuration: scoringConfiguration,
        scoringVersion: version
    )
}

@Suite("Scoring workout processor")
struct ScoringWorkoutProcessorTests {
    @Test("A workout awards the attributed skills")
    func scoresWorkout() async throws {
        let store = RecordingWorkoutScoreStore()
        try await makeProcessor(store: store).process(workoutID: "w1")

        let commit = try #require(await store.commits.first)
        let chest = try #require(commit.xpBySkill[.chest])
        let triceps = try #require(commit.xpBySkill[.triceps])
        #expect(chest > 0)
        #expect(abs(triceps / chest - 0.33) < 0.001)
        #expect(commit.kind == .earned)
    }

    @Test("The diary hook fires once after the score commit has returned, and a failure never fails the workout")
    func diaryHookFiresAfterCommit() async throws {
        let calls = CallRecorder()
        let store = RecordingWorkoutScoreStore()
        try await makeProcessor(store: store, diaryMaterialise: { date in await calls.record(date) })
            .process(workoutID: "w1")

        #expect(await store.commits.count == 1)
        #expect(await calls.dates.count == 1)

        // A throwing hook is logged and swallowed (`nt-diary-notices`): the
        // workout still scores, and `process` does not throw.
        let failingStore = RecordingWorkoutScoreStore()
        try await makeProcessor(store: failingStore, diaryMaterialise: { _ in throw CancellationError() })
            .process(workoutID: "w1")
        #expect(await failingStore.commits.count == 1)
    }

    @Test("The diary hook also fires on a Hevy edit's reingest, not only the initial score")
    func diaryHookFiresOnReingest() async throws {
        let calls = CallRecorder()
        let store = RecordingWorkoutScoreStore()
        await store.setReingestion(WorkoutReingestionContext(
            version: .current,
            originalInput: WorkoutScoringInput(
                bodyMassAtIngestKilograms: 80,
                exercises: [.init(sourceExerciseIndex: 0, exerciseType: "weight_reps",
                    sets: [.init(sourceSetIndex: 0, effectiveLoadAtIngest: 100)], modifiersBySkill: [:])]
            ),
            modifiersByTemplateID: [:],
            sourceRevision: 1
        ))
        let processor = makeProcessor(store: store, diaryMaterialise: { date in await calls.record(date) })

        let receipt = try await processor.reingest(workoutID: "w1", causeKey: "hevy-edit:w1", at: Date())
        #expect(receipt == nil)
        #expect(await store.replacements.count == 1)
        #expect(await calls.dates.count == 1)
    }

    @Test("A workout scores at the stamped version's base, P and dated strength term")
    func scoresAtTheStampedVersionsBase() async throws {
        // S1-projection ruling B (2026-09-06): the processor takes its
        // lifting constants from the version it stamps
        // (`ScoringVersion.current`, `.v5` since 2026-09-15: v2's base, P and
        // S plus timed holds, cardio bands on reserve, and the prayer
        // half-rate curve — none of which touch lifting), not from an
        // independent default, so a workout stamped `v5` is genuinely scored
        // under `v5`'s constants rather than silently staying at `v1`'s base
        // while claiming to be `v5`. A fresh account (level 1) has
        // P(1) = 1 + 9(1/99)^2 under v5; v1 has no P.
        let defaultStore = RecordingWorkoutScoreStore()
        try await makeProcessor(store: defaultStore).process(workoutID: "w1")
        let defaultChest = try #require(await defaultStore.commits.first?.xpBySkill[.chest])

        let v1Store = RecordingWorkoutScoreStore()
        try await ScoringWorkoutProcessor(
            fetchWorkout: { _ in benchWorkout() },
            templates: StubTemplates(values: ["t1": benchTemplate()]),
            scoreStore: v1Store,
            configuration: scoringConfiguration,
            scoringVersion: .v1
        ).process(workoutID: "w1")
        let v1Chest = try #require(await v1Store.commits.first?.xpBySkill[.chest])

        // v7 since `pr-presession-best`; a fresh account has no bench
        // history, so v7 scores this exactly as v5 and v6 did.
        #expect(ScoringVersion.current == .v7)
        #expect(v1Chest > 0)
        let strength = sqrt((100 * (1 + 5.0 / 30)) / 80)
        #expect(abs(defaultChest - v1Chest * 2.5 * strength * (1 + 9 / pow(99.0, 2))) < 1e-9)
    }

    @Test("A timed hold scores core XP under the current version, with its duration in the drill-down")
    func timedHoldScoresCore() async throws {
        let store = RecordingWorkoutScoreStore()
        try await makePlankProcessor(store: store).process(workoutID: "w2")

        let commit = try #require(await store.commits.first)
        #expect(Set(commit.xpBySkill.keys) == [.core])
        let core = try #require(commit.xpBySkill[.core])

        // The spec's worked example: 80 kg, first session, core at level 1.
        let reps = [51.0, 30.0, 31.0].map { $0 / 3 }
        let best = 80 * (1 + reps[0] / 30)
        let p: Double = 1 + 9 / pow(99.0, 2)
        let expected = reps.reduce(0.0) { total, r in
            let strength = sqrt((80 * (1 + r / 30)) / 80)
            return total + r * 250 * pow(80 / best, 2.5) * strength * p
        }
        #expect(abs(core - expected) < 1e-6)
        #expect(abs((commit.rollingBests["t2"]?.peak ?? 0) - best) < 1e-9)

        let sets = try #require(commit.workout?.exercises.first?.sets)
        #expect(sets.map(\.durationSeconds) == [51, 30, 31])
        #expect(sets.map(\.weightKilograms) == [nil, nil, nil])
        #expect(sets.map(\.repetitions) == [nil, nil, nil])
        #expect(sets.allSatisfy { $0.isScored })
        #expect(sets.allSatisfy { $0.message == nil })
        #expect(sets[0].totalXP > sets[1].totalXP)
    }

    @Test("A timed hold scores nothing under version 2 and the set says why")
    func timedHoldUnscoredUnderV2() async throws {
        let store = RecordingWorkoutScoreStore()
        try await makePlankProcessor(store: store, version: .v2).process(workoutID: "w2")

        let commit = try #require(await store.commits.first)
        #expect(commit.xpBySkill.isEmpty)
        #expect(commit.rollingBests["t2"] == nil)
        let sets = try #require(commit.workout?.exercises.first?.sets)
        #expect(sets.count == 3)
        #expect(sets.allSatisfy { !$0.isScored })
        #expect(sets.allSatisfy { $0.message == IngestCopy.timedOrMeasuredNotScored.message })
        #expect(sets.map(\.durationSeconds) == [51, 30, 31])
    }

    @Test("The immutable workout drill-down comes from the scored set result")
    func recordsWorkoutDrillDown() async throws {
        let store = RecordingWorkoutScoreStore()
        try await makeProcessor(store: store).process(workoutID: "w1")

        let commit = try #require(await store.commits.first)
        let workout = try #require(commit.workout)
        #expect(workout.id == "w1")
        #expect(workout.title == "Workout")
        #expect(workout.detailsAvailable)
        #expect(workout.exercises.map(\.title) == ["Bench Press"])
        let set = try #require(workout.exercises.first?.sets.first)
        #expect(set.isScored)
        #expect(set.attributions.map(\.skill) == ["chest", "triceps"])
        #expect(abs(set.totalXP - commit.xpBySkill.values.reduce(0, +)) < 1e-10)
        let debit = try #require(commit.recoveryEnergyDebit)
        #expect(debit == workout.recoveryEnergyDebit)
        #expect(debit.workoutID == "w1")
        #expect(debit.title == "Workout")
        #expect(debit.cost == 15)
        #expect(debit.formulaVersion == 1)
    }

    // MARK: - `primarySkill` / `isWeightAndReps` (PR #168 review, 2026-09-24)

    @Test("The processor's own history payload tags the exercise's primary skill even though two skills score XP")
    func workoutHistoryTagsPrimarySkillDespiteTwoScoredSkills() async throws {
        // Bench Press is chest-primary with triceps secondary, so the set
        // scores XP for both. Nothing but the template's own tag can say
        // which one is "primary" once two skills are on the set — the
        // judge's own sole-skill fallback (`RandomEventSession.Effort`)
        // cannot recover this once the payload carries more than one skill,
        // so a regression that stopped threading this field through would
        // pass every test that uses a single-muscle template (like
        // `ChestTemplate` in `SQLiteLiftingVisitorTests`) while breaking on
        // any real compound lift.
        let store = RecordingWorkoutScoreStore()
        try await makeProcessor(store: store).process(workoutID: "w1")

        let exercise = try #require(await store.commits.first?.workout?.exercises.first)
        #expect(Set(exercise.sets.first?.attributions.map(\.skill) ?? []) == ["chest", "triceps"])
        #expect(exercise.primarySkill == .chest)
        #expect(exercise.isWeightAndReps)
    }

    @Test("A custom template's exercise carries no primary skill and no trusted logged weight")
    func customTemplateExerciseHasNoPrimarySkillOrTrustedWeight() async throws {
        let customTemplate = HevyExerciseTemplate(
            id: "custom1", title: "My Own Curl", type: "weight_reps",
            primaryMuscleGroup: .biceps, secondaryMuscleGroups: [], isCustom: true
        )
        let workout = HevyWorkout(
            id: "w-custom", startTime: "2026-09-01T10:00:00Z",
            exercises: [HevyExercise(
                title: "My Own Curl", exerciseTemplateID: "custom1",
                sets: [HevySet(type: .normal, weightKg: 20, reps: 10)]
            )]
        )
        let store = RecordingWorkoutScoreStore()
        try await ScoringWorkoutProcessor(
            fetchWorkout: { _ in workout },
            templates: StubTemplates(values: ["custom1": customTemplate]),
            scoreStore: store,
            configuration: scoringConfiguration
        ).process(workoutID: "w-custom")

        let exercise = try #require(await store.commits.first?.workout?.exercises.first)
        #expect(exercise.primarySkill == nil)
        #expect(exercise.isWeightAndReps == false)
    }

    /// One set of a curl under `version`, through the whole processor.
    /// `isCustom` is the only thing that differs between the calls below.
    private func curl(
        isCustom: Bool?, under version: ScoringVersion, title: String = "My Own Curl",
        type: String = "weight_reps", primary: HevyMuscleGroup = .biceps, equipment: EquipmentStatePayload = .empty
    ) async throws -> RecordedWorkoutScore {
        let store = RecordingWorkoutScoreStore(equipment: equipment)
        try await ScoringWorkoutProcessor(
            fetchWorkout: { _ in HevyWorkout(
                id: "w-custom", startTime: "2026-09-01T10:00:00Z",
                exercises: [HevyExercise(
                    title: title, exerciseTemplateID: "custom1",
                    sets: [HevySet(type: .normal, weightKg: 20, reps: 10)]
                )]
            ) },
            templates: StubTemplates(values: ["custom1": HevyExerciseTemplate(
                id: "custom1", title: title, type: type,
                primaryMuscleGroup: primary, secondaryMuscleGroups: [.forearms], isCustom: isCustom
            )]),
            scoreStore: store,
            configuration: scoringConfiguration,
            scoringVersion: version,
            dropRoll: { 0.999 }, gearRoll: { _ in 0.999 }
        ).process(workoutID: "w-custom")
        return try #require(await store.commits.first)
    }

    @Test("Under v8 a custom template scores, and is tagged, exactly as the same built-in would be")
    func customTemplateScoresUnderV8() async throws {
        let custom = try await curl(isCustom: true, under: .v8)
        let main = try #require(custom.xpBySkill[.biceps])
        let supporting = try #require(custom.xpBySkill[.forearms])
        #expect(main > 0)
        #expect(abs(supporting / main - 0.33) < 1e-9)
        #expect(custom.xpBySkill.count == 2)
        #expect(custom.rollingBests["custom1"] != nil)

        let exercise = try #require(custom.workout?.exercises.first)
        #expect(exercise.primarySkill == .biceps)
        #expect(exercise.isWeightAndReps)
        #expect(exercise.sets.map(\.isScored) == [true])
        #expect(exercise.sets.map(\.message) == [nil])

        let builtIn = try await curl(isCustom: false, under: .v8)
        #expect(custom.xpBySkill == builtIn.xpBySkill)
        #expect(custom.workout == builtIn.workout)
        #expect(custom.recoveryEnergyDebit == builtIn.recoveryEnergyDebit)
    }

    @Test("Under v1 to v7 a custom template earns nothing and its set says why",
          arguments: [ScoringVersion.v1, .v2, .v3, .v4, .v5, .v6, .v7])
    func customTemplateEarnsNothingBeforeV8(_ version: ScoringVersion) async throws {
        let commit = try await curl(isCustom: true, under: version)
        #expect(commit.xpBySkill.isEmpty)
        #expect(commit.rollingBests.isEmpty)
        let exercise = try #require(commit.workout?.exercises.first)
        #expect(exercise.sets.map(\.isScored) == [false])
        #expect(exercise.sets.map(\.message) == [IngestCopy.customExerciseNotScored.message])
        #expect(exercise.primarySkill == nil)
        #expect(!exercise.isWeightAndReps)
    }

    @Test("Under v8 a custom template nobody has reviewed is left out of the scoring and of the session's record of loaded work")
    func unreviewedCustomTemplateIsLeftOut() async throws {
        // Reps only, and then a weight on an exercise whose main muscle has no skill.
        for (type, primary) in [("reps_only", HevyMuscleGroup.biceps), ("weight_reps", .fullBody)] {
            let commit = try await curl(isCustom: true, under: .v8, type: type, primary: primary)
            #expect(commit.xpBySkill.isEmpty, "\(type)")
            #expect(commit.rollingBests.isEmpty, "\(type)")
            let exercise = try #require(commit.workout?.exercises.first)
            #expect(exercise.sets.map(\.isScored) == [false], "\(type)")
            #expect(exercise.sets.map(\.message) == [IngestCopy.customExerciseNotReviewed.message], "\(type)")
            #expect(exercise.primarySkill == nil, "\(type)")
            #expect(!exercise.isWeightAndReps, "\(type)")
        }
    }

    @Test("A template that does not say whether it is custom earns nothing, even under v8")
    func missingCustomFlagEarnsNothing() async throws {
        let commit = try await curl(isCustom: nil, under: .v8)
        #expect(commit.xpBySkill.isEmpty)
        let exercise = try #require(commit.workout?.exercises.first)
        #expect(exercise.sets.map(\.isScored) == [false])
        #expect(exercise.sets.map(\.message) == [IngestCopy.customTemplateFlagMissing.message])
        #expect(exercise.primarySkill == nil)
        #expect(!exercise.isWeightAndReps)
    }

    @Test("The equipped weapon never boosts a custom template that scores, even one named like a barbell lift")
    func ironboundBarbellNeverBoostsCustoms() async throws {
        let equipped = EquipmentStatePayload(items: [
            OwnedEquipmentItemPayload(
                item: EquipmentCatalog.ironboundBarbell,
                sourceWorkoutID: "drop-workout",
                acquiredAt: Date(timeIntervalSince1970: 1),
                isEquipped: true
            )
        ])
        func chest(isCustom: Bool, _ equipment: EquipmentStatePayload) async throws -> Double {
            try #require(try await curl(isCustom: isCustom, under: .v8, title: "Bench Press (Barbell)",
                                        primary: .chest, equipment: equipment).xpBySkill[.chest])
        }
        // The built-in is the control: the same lift is boosted when it is Hevy's own.
        let builtIn = try await chest(isCustom: false, .empty)
        #expect(abs(try await chest(isCustom: false, equipped) / builtIn - 1.05) < 1e-10)
        #expect(try await chest(isCustom: true, .empty) == builtIn)
        #expect(try await chest(isCustom: true, equipped) == builtIn)
    }

    @Test("An assisted-bodyweight template's exercise is tagged with its primary skill but never a trusted logged weight")
    func assistedBodyweightExerciseIsNeverWeightAndReps() async throws {
        let assistedTemplate = HevyExerciseTemplate(
            id: "assist1", title: "Assisted Pull Up", type: "bodyweight_assisted",
            primaryMuscleGroup: .lats, secondaryMuscleGroups: [.biceps], isCustom: false
        )
        let workout = HevyWorkout(
            id: "w-assist", startTime: "2026-09-01T10:00:00Z",
            exercises: [HevyExercise(
                title: "Assisted Pull Up", exerciseTemplateID: "assist1",
                sets: [HevySet(type: .normal, weightKg: 20, reps: 10)]
            )]
        )
        let store = RecordingWorkoutScoreStore()
        try await ScoringWorkoutProcessor(
            fetchWorkout: { _ in workout },
            templates: StubTemplates(values: ["assist1": assistedTemplate]),
            scoreStore: store,
            configuration: scoringConfiguration
        ).process(workoutID: "w-assist")

        let exercise = try #require(await store.commits.first?.workout?.exercises.first)
        // `lats` collapses onto `back` (`MuscleGroupAttribution.skill(for:)`).
        #expect(exercise.primarySkill == .back)
        #expect(exercise.isWeightAndReps == false)
    }

    @Test("Repeated templates stay separate in history while sharing scoring state")
    func repeatedTemplateOccurrences() async throws {
        let workout = HevyWorkout(
            id: "w1",
            title: "Bench Twice",
            startTime: "2026-09-01T10:00:00Z",
            exercises: [
                HevyExercise(
                    title: "Bench Press — first block",
                    exerciseTemplateID: "t1",
                    sets: [HevySet(type: .normal, weightKg: 100, reps: 5)]
                ),
                HevyExercise(
                    title: "Bench Press — second block",
                    exerciseTemplateID: "t1",
                    sets: [HevySet(type: .failure, weightKg: 90, reps: 8)]
                )
            ]
        )
        let store = RecordingWorkoutScoreStore()
        try await makeProcessor(workout: workout, store: store).process(workoutID: "w1")

        let commit = try #require(await store.commits.first)
        let detail = try #require(commit.workout)
        #expect(detail.exercises.map(\.title) == [
            "Bench Press — first block",
            "Bench Press — second block"
        ])
        #expect(detail.exercises.map { $0.sets.count } == [1, 1])
        // Both sums are named with their type so the solver is not left to
        // infer two generic `reduce` results, a subtraction and a comparison
        // inside one `#expect` expansion.
        let exerciseXP: Double = detail.exercises.reduce(0) { $0 + $1.totalXP }
        let committedXP: Double = commit.xpBySkill.values.reduce(0, +)
        #expect(abs(exerciseXP - committedXP) < 1e-10)
    }

    @Test("Unknown sets remain visible with zero XP and their reason")
    func unknownSetHistory() async throws {
        let workout = HevyWorkout(
            id: "w1",
            startTime: "2026-09-01T10:00:00Z",
            exercises: [HevyExercise(
                title: "Bench Press",
                exerciseTemplateID: "t1",
                sets: [
                    HevySet(type: .normal, weightKg: 100, reps: 5),
                    HevySet(type: .unknown("cluster"), weightKg: 110, reps: 3)
                ]
            )]
        )
        let store = RecordingWorkoutScoreStore()
        try await makeProcessor(workout: workout, store: store).process(workoutID: "w1")

        let commit = try #require(await store.commits.first)
        let sets = try #require(commit.workout?.exercises.first?.sets)
        #expect(sets.count == 2)
        #expect(sets[0].isScored)
        #expect(sets[1].isScored == false)
        #expect(sets[1].totalXP == 0)
        #expect(sets[1].message?.contains("cluster") == true)
        #expect(abs(sets[0].totalXP - commit.xpBySkill.values.reduce(0, +)) < 1e-10)
    }

    @Test("The updated rolling best is part of the same commit")
    func commitsRollingBest() async throws {
        let store = RecordingWorkoutScoreStore()
        try await makeProcessor(store: store).process(workoutID: "w1")

        let best = try #require(await store.commits.first?.rollingBests["t1"])
        #expect(abs(best.peak - 116.666) < 0.01)
    }

    @Test("The equipped weapon boosts Chest only on standard barbell templates")
    func ironboundBarbellIsScoped() async throws {
        let templates = StubTemplates(values: [
            "barbell": HevyExerciseTemplate(
                id: "barbell",
                title: "Bench Press (Barbell)",
                type: "weight_reps",
                primaryMuscleGroup: .chest,
                secondaryMuscleGroups: [.triceps],
                isCustom: false
            ),
            "dumbbell": HevyExerciseTemplate(
                id: "dumbbell",
                title: "Bench Press (Dumbbell)",
                type: "weight_reps",
                primaryMuscleGroup: .chest,
                secondaryMuscleGroups: [.triceps],
                isCustom: false
            )
        ])
        let workout = HevyWorkout(
            id: "equipment-workout",
            startTime: "2026-09-01T10:00:00Z",
            exercises: [
                HevyExercise(
                    title: "Bench Press (Barbell)",
                    exerciseTemplateID: "barbell",
                    sets: [HevySet(type: .normal, weightKg: 100, reps: 5)]
                ),
                HevyExercise(
                    title: "Bench Press (Dumbbell)",
                    exerciseTemplateID: "dumbbell",
                    sets: [HevySet(type: .normal, weightKg: 50, reps: 5)]
                )
            ]
        )
        let equippedState = EquipmentStatePayload(items: [
            OwnedEquipmentItemPayload(
                item: EquipmentCatalog.ironboundBarbell,
                sourceWorkoutID: "drop-workout",
                acquiredAt: Date(timeIntervalSince1970: 1),
                isEquipped: true
            )
        ])
        let equipped = RecordingWorkoutScoreStore(equipment: equippedState)
        let base = RecordingWorkoutScoreStore()

        for store in [equipped, base] {
            try await ScoringWorkoutProcessor(
                fetchWorkout: { _ in workout },
                templates: templates,
                scoreStore: store,
                configuration: scoringConfiguration,
                dropRoll: { 0.999 }, gearRoll: { _ in 0.999 }
            ).process(workoutID: "equipment-workout")
        }

        let equippedExercises = try #require(await equipped.commits.first?.workout?.exercises)
        let baseExercises = try #require(await base.commits.first?.workout?.exercises)
        let equippedBarbell = try #require(equippedExercises[0].sets[0].attributions
            .first { $0.skill == Skill.chest.rawValue }?.xp)
        let baseBarbell = try #require(baseExercises[0].sets[0].attributions
            .first { $0.skill == Skill.chest.rawValue }?.xp)
        let equippedDumbbell = try #require(equippedExercises[1].sets[0].attributions
            .first { $0.skill == Skill.chest.rawValue }?.xp)
        let baseDumbbell = try #require(baseExercises[1].sets[0].attributions
            .first { $0.skill == Skill.chest.rawValue }?.xp)
        let equippedTriceps = equippedExercises.flatMap(\.attributions)
            .filter { $0.skill == Skill.triceps.rawValue }.reduce(0) { $0 + $1.xp }
        let baseTriceps = baseExercises.flatMap(\.attributions)
            .filter { $0.skill == Skill.triceps.rawValue }.reduce(0) { $0 + $1.xp }

        #expect(abs(equippedBarbell / baseBarbell - 1.05) < 1e-10)
        #expect(abs(equippedDumbbell - baseDumbbell) < 1e-10)
        #expect(abs(equippedTriceps - baseTriceps) < 1e-10)
    }

    @Test("Equipment cannot improve session drop odds: chance is keyed to unmodified XP, not the boosted sum")
    func sessionDropOddsIgnoreEquipmentBoost() async throws {
        // Same fixture as "The equipped weapon boosts Chest only on standard
        // barbell templates": a barbell exercise (boosted) and a dumbbell
        // exercise (not), both Chest primary with Triceps secondary.
        let templates = StubTemplates(values: [
            "barbell": HevyExerciseTemplate(
                id: "barbell",
                title: "Bench Press (Barbell)",
                type: "weight_reps",
                primaryMuscleGroup: .chest,
                secondaryMuscleGroups: [.triceps],
                isCustom: false
            ),
            "dumbbell": HevyExerciseTemplate(
                id: "dumbbell",
                title: "Bench Press (Dumbbell)",
                type: "weight_reps",
                primaryMuscleGroup: .chest,
                secondaryMuscleGroups: [.triceps],
                isCustom: false
            )
        ])
        let workout = HevyWorkout(
            id: "equipment-drop-workout",
            startTime: "2026-09-01T10:00:00Z",
            exercises: [
                HevyExercise(
                    title: "Bench Press (Barbell)",
                    exerciseTemplateID: "barbell",
                    sets: [HevySet(type: .normal, weightKg: 100, reps: 5)]
                ),
                HevyExercise(
                    title: "Bench Press (Dumbbell)",
                    exerciseTemplateID: "dumbbell",
                    sets: [HevySet(type: .normal, weightKg: 50, reps: 5)]
                )
            ]
        )
        let equippedState = EquipmentStatePayload(items: [
            OwnedEquipmentItemPayload(
                item: EquipmentCatalog.ironboundBarbell,
                sourceWorkoutID: "drop-workout",
                acquiredAt: Date(timeIntervalSince1970: 1),
                isEquipped: true
            )
        ])
        let equipped = RecordingWorkoutScoreStore(equipment: equippedState)
        let base = RecordingWorkoutScoreStore()

        // 1: Barbell roll (moot; already owned). 2-3: chest, then triceps pet
        // rolls (both lose). 4-11: the eight session drop unit rolls in
        // `SessionDropTable.default.entries` order (fragment first) plus the
        // fragment-set pick; 0 wins the fragment entry outright and picks
        // `FragmentSets.all[0]` regardless of what chance it is scored at.
        // 12: `it-quests`'s extra roll (loses; not asserted on here).
        let scriptedRolls = [0.9, 0.9, 0.9, 0, 0.9, 0.9, 0.9, 0.9, 0.9, 0.9, 0, 0.9]
        for store in [equipped, base] {
            try await ScoringWorkoutProcessor(
                fetchWorkout: { _ in workout },
                templates: templates,
                scoreStore: store,
                configuration: scoringConfiguration,
                // Pinned to v1's base explicitly: this fixture's whole point
                // is comparing unmodified against equipment-boosted XP well
                // clear of `SessionDropTable`'s odds cap, a property of the
                // *fixture's numbers*, not of whichever scoring version
                // happens to be current — v2's base is 2.5× v1's, which on
                // its own would push this fixture's unmodified XP straight
                // to the cap and silently defeat the comparison
                // (S1-projection ruling B, 2026-09-06).
                scoringVersion: .v1,
                dropRoll: SequencedRolls(scriptedRolls).next, gearRoll: { _ in 0.999 }
            ).process(workoutID: "equipment-drop-workout")
        }

        let equippedCommit = try #require(await equipped.commits.first)
        let baseCommit = try #require(await base.commits.first)
        let equippedDrop = try #require(equippedCommit.sessionDrops.first)
        let baseDrop = try #require(baseCommit.sessionDrops.first)
        #expect(equippedDrop.itemID == FragmentSets.ironFrame.itemID)
        #expect(baseDrop.itemID == FragmentSets.ironFrame.itemID)

        // `base` never equips the Barbell, so its committed `xpBySkill` sum
        // is the unmodified `baseWorkoutXP` both the equipped and base runs
        // should have rolled the table against. `equipped`'s committed sum
        // is that same session boosted by the weapon's +5% Chest XP — the
        // figure the table must NOT be read against.
        let unmodifiedXP = baseCommit.xpBySkill.values.reduce(0, +)
        let boostedXP = equippedCommit.xpBySkill.values.reduce(0, +)
        #expect(boostedXP > unmodifiedXP, "the fixture must actually boost XP for this test to prove anything")

        let fragmentEntry = SessionDropTable.default.entries[0]
        let expectedChance = SessionDropTable.chance(entry: fragmentEntry, baseWorkoutXP: unmodifiedXP)
        let boostedChance = SessionDropTable.chance(entry: fragmentEntry, baseWorkoutXP: boostedXP)

        #expect(abs(equippedDrop.chance - expectedChance) < 1e-10)
        #expect(equippedDrop.chance < boostedChance)
    }

    @Test("Equipment cannot improve clue-scroll odds either: a roll between chance(unmodified) and chance(boosted) never issues a scroll")
    func clueScrollOddsIgnoreEquipmentBoost() async throws {
        // Same barbell/dumbbell fixture as the session-drop odds test above.
        let templates = StubTemplates(values: [
            "barbell": HevyExerciseTemplate(
                id: "barbell",
                title: "Bench Press (Barbell)",
                type: "weight_reps",
                primaryMuscleGroup: .chest,
                secondaryMuscleGroups: [.triceps],
                isCustom: false
            ),
            "dumbbell": HevyExerciseTemplate(
                id: "dumbbell",
                title: "Bench Press (Dumbbell)",
                type: "weight_reps",
                primaryMuscleGroup: .chest,
                secondaryMuscleGroups: [.triceps],
                isCustom: false
            )
        ])
        let workout = HevyWorkout(
            id: "clue-equipment-workout",
            startTime: "2026-09-01T10:00:00Z",
            exercises: [
                HevyExercise(
                    title: "Bench Press (Barbell)",
                    exerciseTemplateID: "barbell",
                    sets: [HevySet(type: .normal, weightKg: 100, reps: 5)]
                ),
                HevyExercise(
                    title: "Bench Press (Dumbbell)",
                    exerciseTemplateID: "dumbbell",
                    sets: [HevySet(type: .normal, weightKg: 50, reps: 5)]
                )
            ]
        )
        let equippedState = EquipmentStatePayload(items: [
            OwnedEquipmentItemPayload(
                item: EquipmentCatalog.ironboundBarbell,
                sourceWorkoutID: "drop-workout",
                acquiredAt: Date(timeIntervalSince1970: 1),
                isEquipped: true
            )
        ])

        // Losing rolls for the Barbell, both pets and all eight session-drop
        // draws (11 rolls); only the trailing clue-scroll roll varies below.
        func losingRolls(clueScrollRoll: Double) -> [Double] {
            Array(repeating: 0.9, count: 11) + [clueScrollRoll]
        }

        // Pinned to v1's base explicitly, for the same reason
        // `sessionDropOddsIgnoreEquipmentBoost` is above: this fixture's
        // point is comparing unmodified against boosted XP well clear of
        // `ClueScrollRules`'s odds cap, and v2's 2.5× base would otherwise
        // push both straight to the cap and defeat the comparison
        // (S1-projection ruling B, 2026-09-06).
        let base = RecordingWorkoutScoreStore()
        try await ScoringWorkoutProcessor(
            fetchWorkout: { _ in workout }, templates: templates, scoreStore: base,
            configuration: scoringConfiguration,
            scoringVersion: .v1,
            dropRoll: SequencedRolls(losingRolls(clueScrollRoll: 0.999)).next, gearRoll: { _ in 0.999 }
        ).process(workoutID: "clue-equipment-workout")
        let unmodifiedXP = try #require(await base.commits.first?.xpBySkill.values.reduce(0, +))

        let equippedForXP = RecordingWorkoutScoreStore(equipment: equippedState)
        try await ScoringWorkoutProcessor(
            fetchWorkout: { _ in workout }, templates: templates, scoreStore: equippedForXP,
            configuration: scoringConfiguration,
            scoringVersion: .v1,
            dropRoll: SequencedRolls(losingRolls(clueScrollRoll: 0.999)).next, gearRoll: { _ in 0.999 }
        ).process(workoutID: "clue-equipment-workout")
        let boostedXP = try #require(await equippedForXP.commits.first?.xpBySkill.values.reduce(0, +))

        let chanceUnmodified = ClueScrollRules.default.chance(baseWorkoutXP: unmodifiedXP)
        let chanceBoosted = ClueScrollRules.default.chance(baseWorkoutXP: boostedXP)
        #expect(
            chanceUnmodified < chanceBoosted,
            "the fixture must actually boost XP for this test to prove anything"
        )

        // Strictly between the two chances: would have won against the
        // boosted (wrong) figure, must lose against the real, unmodified one.
        let midRoll = (chanceUnmodified + chanceBoosted) / 2
        let equipped = RecordingWorkoutScoreStore(equipment: equippedState)
        try await ScoringWorkoutProcessor(
            fetchWorkout: { _ in workout }, templates: templates, scoreStore: equipped,
            configuration: scoringConfiguration,
            scoringVersion: .v1,
            dropRoll: SequencedRolls(losingRolls(clueScrollRoll: midRoll)).next, gearRoll: { _ in 0.999 }
        ).process(workoutID: "clue-equipment-workout")

        #expect(await equipped.commits.first?.clueScrollRoll == nil)
    }

    @Test("A winning workout roll is carried into the atomic score commit")
    func dropIsCommitted() async throws {
        let store = RecordingWorkoutScoreStore()
        let processor = ScoringWorkoutProcessor(
            fetchWorkout: { _ in benchWorkout() },
            templates: StubTemplates(values: ["t1": benchTemplate()]),
            scoreStore: store,
            configuration: scoringConfiguration,
            dropRoll: { 0 }, gearRoll: { _ in 0.999 }
        )

        try await processor.process(workoutID: "w1")

        let commit = try #require(await store.commits.first)
        let drop = try #require(commit.equipmentDrops.first)
        #expect(commit.equipmentDrops.count == 1)
        #expect(drop.itemID == .ironboundBarbell)
        #expect(drop.roll == 0)
        #expect(abs(drop.baseWorkoutXP * (1 + 9 / pow(99.0, 2)) - commit.xpBySkill.values.reduce(0, +)) < 1e-9)
    }

    @Test("One pet roll is drawn per skill with XP, after the Barbell roll, in Skill.allCases order")
    func petRollsDrawnInOrderAfterBarbell() async throws {
        // benchTemplate() attributes to chest (primary) and triceps
        // (secondary), which sit in that order in Skill.allCases, so this one
        // exercise exercises the ordering claim without a bespoke workout.
        let store = RecordingWorkoutScoreStore()
        let rolls = SequencedRolls([0.9, 0.11, 0.22])
        let processor = ScoringWorkoutProcessor(
            fetchWorkout: { _ in benchWorkout() },
            templates: StubTemplates(values: ["t1": benchTemplate()]),
            scoreStore: store,
            configuration: scoringConfiguration,
            dropRoll: rolls.next, gearRoll: { _ in 0.999 }
        )

        try await processor.process(workoutID: "w1")

        let commit = try #require(await store.commits.first)
        // The first roll drawn (0.9) was the Barbell's own.
        #expect(commit.equipmentDrops.isEmpty)
        #expect(commit.petRolls == [.chest: 0.11, .triceps: 0.22])
    }

    @Test("A skill with no XP in the session draws no pet roll")
    func noRollForUnearnedSkill() async throws {
        let store = RecordingWorkoutScoreStore()
        let rolls = SequencedRolls(Array(repeating: 0.9, count: 3))
        let processor = ScoringWorkoutProcessor(
            fetchWorkout: { _ in benchWorkout() },
            templates: StubTemplates(values: ["t1": benchTemplate()]),
            scoreStore: store,
            configuration: scoringConfiguration,
            dropRoll: rolls.next, gearRoll: { _ in 0.999 }
        )

        try await processor.process(workoutID: "w1")

        let commit = try #require(await store.commits.first)
        #expect(commit.petRolls.keys.sorted(by: { $0.rawValue < $1.rawValue })
            == [.chest, .triceps].sorted(by: { $0.rawValue < $1.rawValue }))
        #expect(commit.petRolls[.back] == nil)
        #expect(commit.petRolls[.endurance] == nil)
    }

    @Test("Scripted session drop rolls are drawn after the pet rolls and produce the expected drops")
    func sessionDropsDrawnAfterPetRolls() async throws {
        let store = RecordingWorkoutScoreStore()
        // 1: Barbell (loses). 2-3: chest, then triceps pet rolls (both lose).
        // 4-11: the eight session drop unit rolls, in `SessionDropTable
        // .default.entries` order (fragment, preservation, bonus XP, lesser,
        // standard, greater, radiant lamp), plus the trailing fragment-set
        // pick: only the fragment entry wins, and the pick (0) resolves to
        // `FragmentSets.all[0]`. 12: `it-quests`'s extra roll, drawn last of
        // all — 0 wins it too, against the same unmodified `baseWorkoutXP`.
        let rolls = SequencedRolls([
            0.9, 0.9, 0.9,
            0, 0.9, 0.9, 0.9, 0.9, 0.9, 0.9,
            0,
            0
        ])
        let processor = ScoringWorkoutProcessor(
            fetchWorkout: { _ in benchWorkout() },
            templates: StubTemplates(values: ["t1": benchTemplate()]),
            scoreStore: store,
            configuration: scoringConfiguration,
            dropRoll: rolls.next, gearRoll: { _ in 0.999 }
        )

        try await processor.process(workoutID: "w1")

        let commit = try #require(await store.commits.first)
        #expect(commit.sessionDrops.count == 1)
        let drop = try #require(commit.sessionDrops.first)
        #expect(drop.itemID == FragmentSets.ironFrame.itemID)
        #expect(drop.roll == 0)
        #expect(drop.quantity == 1)
        #expect(commit.clueScrollRoll == 0)
    }

    @Test("The clue scroll roll is drawn last of all, and nil when it loses")
    func clueScrollRollDrawnLastAndNilOnLoss() async throws {
        let store = RecordingWorkoutScoreStore()
        // The same eleven rolls as the session-drop test above, but the
        // twelfth (the clue scroll roll) loses this time.
        let rolls = SequencedRolls([
            0.9, 0.9, 0.9,
            0, 0.9, 0.9, 0.9, 0.9, 0.9, 0.9,
            0,
            0.999
        ])
        let processor = ScoringWorkoutProcessor(
            fetchWorkout: { _ in benchWorkout() },
            templates: StubTemplates(values: ["t1": benchTemplate()]),
            scoreStore: store,
            configuration: scoringConfiguration,
            dropRoll: rolls.next, gearRoll: { _ in 0.999 }
        )

        try await processor.process(workoutID: "w1")

        let commit = try #require(await store.commits.first)
        #expect(commit.clueScrollRoll == nil)
    }

    @Test("A retried ingest draws rolls again but the store's duplicate guard writes nothing twice")
    func retriedIngestReRollsNothing() async throws {
        let store = RecordingWorkoutScoreStore()
        // Twelve rolls per attempt (Barbell, two pets, eight session-table
        // rolls, `it-quests`'s extra roll) times two full attempts.
        let rolls = SequencedRolls(Array(repeating: 0, count: 24))
        let processor = ScoringWorkoutProcessor(
            fetchWorkout: { _ in benchWorkout() },
            templates: StubTemplates(values: ["t1": benchTemplate()]),
            scoreStore: store,
            configuration: scoringConfiguration,
            dropRoll: rolls.next, gearRoll: { _ in 0.999 }
        )

        try await processor.process(workoutID: "w1")
        #expect(await store.commits.count == 1)
        // The first attempt did roll and commit real drops (all-zero rolls
        // win every entry with a nonzero chance) — proving the table
        // actually engaged, not merely that nothing crashed.
        #expect(await store.commits.first?.sessionDrops.isEmpty == false)
        #expect(await store.commits.first?.clueScrollRoll == 0)

        await #expect(throws: DuplicateXPAppend.self) {
            try await processor.process(workoutID: "w1")
        }
        // The processor drew a fresh set of rolls for the retry — the
        // sequence above has enough values for two full attempts, and
        // nothing here skips drawing or rolling them — but `claimAward`
        // throwing `DuplicateXPAppend` earlier in the same transaction than
        // `session_drop` is written is what actually stops a second roll
        // from ever being committed; the store's own duplicate-award guard
        // is that mechanism here. So: still exactly one commit, and that one
        // commit's drops are unchanged — no second commit ever carried a
        // second set of drops.
        #expect(await store.commits.count == 1)
        #expect(await store.commits.first?.sessionDrops.isEmpty == false)
    }

    @Test("Previous bests set the intensity denominator")
    func previousBestSetsIntensity() async throws {
        let oldDate = try #require(
            ISO8601DateFormatter().date(from: "2026-08-01T10:00:00Z")
        )
        let withHistory = RecordingWorkoutScoreStore(bests: [
            "t1": .init(peak: 200, referenceValue: 200, lastObservation: oldDate)
        ])
        try await makeProcessor(store: withHistory).process(workoutID: "w1")

        let fresh = RecordingWorkoutScoreStore()
        try await makeProcessor(store: fresh).process(workoutID: "w1")

        let historyXP = try #require(await withHistory.commits.first?.xpBySkill[.chest])
        let freshXP = try #require(await fresh.commits.first?.xpBySkill[.chest])
        #expect(historyXP < freshXP)
    }

    @Test("A workout scoring nothing still records a completed award")
    func emptyWorkoutIsRecorded() async throws {
        let store = RecordingWorkoutScoreStore()
        let processor = ScoringWorkoutProcessor(
            fetchWorkout: { _ in
                HevyWorkout(
                    id: "w1",
                    startTime: "2026-09-01T10:00:00Z",
                    exercises: []
                )
            },
            templates: StubTemplates(values: [:]),
            scoreStore: store,
            configuration: scoringConfiguration
        )

        try await processor.process(workoutID: "w1")
        let commit = try #require(await store.commits.first)
        #expect(commit.xpBySkill.isEmpty)
        #expect(commit.rollingBests.isEmpty)
        #expect(commit.recoveryEnergyDebit?.cost == 15)
    }

    @Test("A fetched workout must carry a nonempty matching ID")
    func validatesFetchedWorkoutID() async {
        for (workout, expectedError) in [
            (
                HevyWorkout(
                    id: nil,
                    startTime: "2026-09-01T10:00:00Z",
                    exercises: []
                ),
                ScoringWorkoutProcessorError.missingWorkoutID
            ),
            (
                HevyWorkout(
                    id: "  ",
                    startTime: "2026-09-01T10:00:00Z",
                    exercises: []
                ),
                ScoringWorkoutProcessorError.missingWorkoutID
            ),
            (
                HevyWorkout(
                    id: "w2",
                    startTime: "2026-09-01T10:00:00Z",
                    exercises: []
                ),
                ScoringWorkoutProcessorError.workoutIDMismatch(
                    expected: "w1",
                    actual: "w2"
                )
            )
        ] {
            let store = RecordingWorkoutScoreStore()
            let processor = makeProcessor(workout: workout, store: store)

            await #expect(throws: expectedError) {
                try await processor.process(workoutID: "w1")
            }
            #expect(await store.commits.isEmpty)
        }
    }

    @Test("The exercises field must be present, but may be empty")
    func requiresExercisesField() async {
        let store = RecordingWorkoutScoreStore()
        let processor = makeProcessor(
            workout: HevyWorkout(
                id: "w1",
                startTime: "2026-09-01T10:00:00Z",
                exercises: nil
            ),
            store: store
        )

        await #expect(
            throws: ScoringWorkoutProcessorError.missingExercises(workoutID: "w1")
        ) {
            try await processor.process(workoutID: "w1")
        }
        #expect(await store.commits.isEmpty)
    }

    @Test("A workout needs a valid start or end timestamp")
    func requiresValidTimestamp() async {
        for workout in [
            HevyWorkout(id: "w1", exercises: []),
            HevyWorkout(
                id: "w1",
                startTime: "not-a-date",
                endTime: "also-not-a-date",
                exercises: []
            )
        ] {
            let store = RecordingWorkoutScoreStore()
            let processor = makeProcessor(workout: workout, store: store)

            await #expect(
                throws: ScoringWorkoutProcessorError.missingOrInvalidTimestamp(
                    workoutID: "w1"
                )
            ) {
                try await processor.process(workoutID: "w1")
            }
            #expect(await store.commits.isEmpty)
        }
    }

    @Test("The end timestamp is preferred, with a valid start as fallback")
    func choosesWorkoutTimestamp() async throws {
        let endStore = RecordingWorkoutScoreStore()
        let endWorkout = HevyWorkout(
            id: "w1",
            startTime: "2026-09-01T10:00:00Z",
            endTime: "2026-09-01T11:00:00Z",
            exercises: []
        )
        try await makeProcessor(workout: endWorkout, store: endStore)
            .process(workoutID: "w1")
        #expect(await endStore.commits.first?.occurredAt == endWorkout.endDate)
        #expect(
            await endStore.commits.first?.recoveryEnergyDebit?.occurredAt
                == endWorkout.endDate
        )
        #expect(await endStore.commits.first?.recoveryEnergyDebit?.cost == 20)

        let startStore = RecordingWorkoutScoreStore()
        let startWorkout = HevyWorkout(
            id: "w1",
            startTime: "2026-09-01T10:00:00Z",
            endTime: "not-a-date",
            exercises: []
        )
        try await makeProcessor(workout: startWorkout, store: startStore)
            .process(workoutID: "w1")
        #expect(await startStore.commits.first?.occurredAt == startWorkout.startDate)
        #expect(
            await startStore.commits.first?.recoveryEnergyDebit?.occurredAt
                == startWorkout.startDate
        )
        #expect(await startStore.commits.first?.recoveryEnergyDebit?.cost == 15)
    }

    @Test("Fetch failures propagate to the ingest ledger")
    func fetchFailurePropagates() async {
        struct FetchFailure: Error {}
        let processor = ScoringWorkoutProcessor(
            fetchWorkout: { _ in throw FetchFailure() },
            templates: StubTemplates(values: [:]),
            scoreStore: RecordingWorkoutScoreStore(),
            configuration: scoringConfiguration
        )

        await #expect(throws: FetchFailure.self) {
            try await processor.process(workoutID: "w1")
        }
    }

    @Test("Processing the same workout twice is rejected")
    func duplicateRejected() async throws {
        let store = RecordingWorkoutScoreStore()
        let processor = makeProcessor(store: store)
        try await processor.process(workoutID: "w1")

        await #expect(throws: DuplicateXPAppend.self) {
            try await processor.process(workoutID: "w1")
        }
    }

    @Test("Concurrent workouts serialize rolling-best reads and commits")
    func concurrentWorkoutsAreSerialized() async throws {
        let store = ConcurrencyTrackingScoreStore()
        let processor = ScoringWorkoutProcessor(
            fetchWorkout: { benchWorkout(id: $0) },
            templates: StubTemplates(values: ["t1": benchTemplate()]),
            scoreStore: store,
            configuration: scoringConfiguration
        )

        async let first: Void = processor.process(workoutID: "w1")
        async let second: Void = processor.process(workoutID: "w2")
        _ = try await (first, second)

        #expect(await store.maximumConcurrentBestReads == 1)
        let committedWorkoutIDs = await store.committedWorkoutIDs
        #expect(committedWorkoutIDs == ["w1", "w2"]
            || committedWorkoutIDs == ["w2", "w1"])
    }

    @Test("A store that cannot record activities refuses them instead of dropping them")
    func storeWithoutActivitySupportRefuses() async throws {
        let rowing = HevyExerciseTemplate(id: "0222DB42", title: "Rowing Machine", type: "distance_duration",
                                          primaryMuscleGroup: .cardio, secondaryMuscleGroups: [], isCustom: false)
        let workout = HevyWorkout(id: "w9", startTime: "2026-09-19T09:30:00Z", exercises: [
            HevyExercise(title: "Rowing Machine", exerciseTemplateID: "0222DB42",
                         sets: [HevySet(type: .normal, distanceMeters: 1000, durationSeconds: 300)])])
        let processor = ScoringWorkoutProcessor(
            fetchWorkout: { _ in workout }, templates: StubTemplates(values: ["0222DB42": rowing]),
            scoreStore: RecordingWorkoutScoreStore(), configuration: scoringConfiguration, scoringVersion: .v6)
        await #expect(throws: ActivityAwardStoreError.storeCannotRecordActivities) {
            try await processor.process(workoutID: "w9")
        }
    }
}

private struct RecordedWorkoutScore: Sendable {
    let workoutID: String
    let xpBySkill: [Skill: Double]
    let kind: XPKind
    let occurredAt: Date
    let rollingBests: [String: LiftingXP.RollingBest]
    let workout: WorkoutDetailPayload?
    let recoveryEnergyDebit: RecoveryEnergyWorkoutDebit?
    let equipmentDrops: [WorkoutEquipmentDrop]
    let petRolls: [Skill: Double]
    let sessionDrops: [SessionDropRoll]
    let clueScrollRoll: Double?
}

private actor RecordingWorkoutScoreStore: WorkoutScoreStore {
    private var bestValues: [String: LiftingXP.RollingBest]
    private var awarded: Set<String> = []
    private var equipment: EquipmentStatePayload
    private(set) var commits: [RecordedWorkoutScore] = []
    /// Set by a test that wants `reingest` to proceed past
    /// `reingestionContext` (the default extension throws `.unavailable`);
    /// every `replaceWorkout` call while set is recorded in `replacements`.
    private var reingestion: WorkoutReingestionContext?
    private(set) var replacements: [WorkoutDetailPayload] = []

    func setReingestion(_ context: WorkoutReingestionContext) { reingestion = context }

    init(
        bests: [String: LiftingXP.RollingBest] = [:],
        equipment: EquipmentStatePayload = .empty
    ) {
        bestValues = bests
        self.equipment = equipment
    }

    func equipmentState() -> EquipmentStatePayload { equipment }

    func reingestionContext(workoutID: String, causeKey: String, at: Date) throws -> WorkoutReingestionContext? {
        reingestion
    }

    func replaceWorkout(_ workout: WorkoutDetailPayload, scoringVersion: Int, attribution: [Int: [Skill: Double]],
                        scoringInput: WorkoutScoringInput, expectedSourceRevision: Int, causeKey: String,
                        at: Date) throws -> ProjectionRunReceipt? {
        replacements.append(workout)
        return nil
    }

    func bests(
        forExerciseIDs ids: [String]
    ) -> [String: LiftingXP.RollingBest] {
        bestValues.filter { ids.contains($0.key) }
    }

    func commit(
        workoutID: String,
        xpBySkill: [Skill: Double],
        kind: XPKind,
        occurredAt: Date,
        rollingBests: [String: LiftingXP.RollingBest]
    ) throws {
        try record(
            workoutID: workoutID,
            xpBySkill: xpBySkill,
            kind: kind,
            occurredAt: occurredAt,
            rollingBests: rollingBests,
            workout: nil,
            recoveryEnergyDebit: nil
        )
    }

    func commit(
        workoutID: String,
        xpBySkill: [Skill: Double],
        kind: XPKind,
        occurredAt: Date,
        rollingBests: [String: LiftingXP.RollingBest],
        workout: WorkoutDetailPayload
    ) throws {
        try record(
            workoutID: workoutID,
            xpBySkill: xpBySkill,
            kind: kind,
            occurredAt: occurredAt,
            rollingBests: rollingBests,
            workout: workout,
            recoveryEnergyDebit: nil
        )
    }

    func commit(
        workoutID: String,
        xpBySkill: [Skill: Double],
        kind: XPKind,
        occurredAt: Date,
        rollingBests: [String: LiftingXP.RollingBest],
        workout: WorkoutDetailPayload,
        recoveryEnergyDebit: RecoveryEnergyWorkoutDebit
    ) throws {
        try record(
            workoutID: workoutID,
            xpBySkill: xpBySkill,
            kind: kind,
            occurredAt: occurredAt,
            rollingBests: rollingBests,
            workout: workout,
            recoveryEnergyDebit: recoveryEnergyDebit
        )
    }

    func commit(
        workoutID: String,
        xpBySkill: [Skill: Double],
        kind: XPKind,
        occurredAt: Date,
        rollingBests: [String: LiftingXP.RollingBest],
        workout: WorkoutDetailPayload,
        recoveryEnergyDebit: RecoveryEnergyWorkoutDebit,
        equipmentDrops: [WorkoutEquipmentDrop]
    ) throws {
        try record(
            workoutID: workoutID,
            xpBySkill: xpBySkill,
            kind: kind,
            occurredAt: occurredAt,
            rollingBests: rollingBests,
            workout: workout,
            recoveryEnergyDebit: recoveryEnergyDebit,
            equipmentDrops: equipmentDrops
        )
    }

    /// Records the pet rolls the processor drew, but never decides a winner
    /// itself — that judgement needs the persisted peak-XP history, which
    /// only the real SQLite store has. Always returns no wins, matching the
    /// protocol-extension fallback other tests already rely on.
    func commit(
        workoutID: String,
        xpBySkill: [Skill: Double],
        kind: XPKind,
        occurredAt: Date,
        rollingBests: [String: LiftingXP.RollingBest],
        workout: WorkoutDetailPayload,
        recoveryEnergyDebit: RecoveryEnergyWorkoutDebit,
        equipmentDrops: [WorkoutEquipmentDrop],
        petRolls: [Skill: Double]
    ) throws -> [Skill] {
        try record(
            workoutID: workoutID,
            xpBySkill: xpBySkill,
            kind: kind,
            occurredAt: occurredAt,
            rollingBests: rollingBests,
            workout: workout,
            recoveryEnergyDebit: recoveryEnergyDebit,
            equipmentDrops: equipmentDrops,
            petRolls: petRolls
        )
        return []
    }

    /// Records the session drop table's roll the processor drew, after the
    /// pet rolls; like the pet overload above, this never decides a real
    /// pet winner (always `[]`), and pet wins are unaffected by drops.
    func commit(
        workoutID: String,
        xpBySkill: [Skill: Double],
        kind: XPKind,
        occurredAt: Date,
        rollingBests: [String: LiftingXP.RollingBest],
        workout: WorkoutDetailPayload,
        recoveryEnergyDebit: RecoveryEnergyWorkoutDebit,
        equipmentDrops: [WorkoutEquipmentDrop],
        petRolls: [Skill: Double],
        sessionDrops: [SessionDropRoll]
    ) throws -> [Skill] {
        try record(
            workoutID: workoutID,
            xpBySkill: xpBySkill,
            kind: kind,
            occurredAt: occurredAt,
            rollingBests: rollingBests,
            workout: workout,
            recoveryEnergyDebit: recoveryEnergyDebit,
            equipmentDrops: equipmentDrops,
            petRolls: petRolls,
            sessionDrops: sessionDrops
        )
        return []
    }

    /// Records the extra unit roll the processor drew for `it-quests`, after
    /// the session drop rolls; like every overload above, this never decides
    /// a real pet winner (always `[]`), unaffected by clue scrolls.
    func commit(
        workoutID: String,
        xpBySkill: [Skill: Double],
        kind: XPKind,
        occurredAt: Date,
        rollingBests: [String: LiftingXP.RollingBest],
        workout: WorkoutDetailPayload,
        recoveryEnergyDebit: RecoveryEnergyWorkoutDebit,
        equipmentDrops: [WorkoutEquipmentDrop],
        petRolls: [Skill: Double],
        sessionDrops: [SessionDropRoll],
        clueScrollRoll: Double?
    ) throws -> [Skill] {
        try record(
            workoutID: workoutID,
            xpBySkill: xpBySkill,
            kind: kind,
            occurredAt: occurredAt,
            rollingBests: rollingBests,
            workout: workout,
            recoveryEnergyDebit: recoveryEnergyDebit,
            equipmentDrops: equipmentDrops,
            petRolls: petRolls,
            sessionDrops: sessionDrops,
            clueScrollRoll: clueScrollRoll
        )
        return []
    }

    private func record(
        workoutID: String,
        xpBySkill: [Skill: Double],
        kind: XPKind,
        occurredAt: Date,
        rollingBests: [String: LiftingXP.RollingBest],
        workout: WorkoutDetailPayload?,
        recoveryEnergyDebit: RecoveryEnergyWorkoutDebit?,
        equipmentDrops: [WorkoutEquipmentDrop] = [],
        petRolls: [Skill: Double] = [:],
        sessionDrops: [SessionDropRoll] = [],
        clueScrollRoll: Double? = nil
    ) throws {
        let awardKey = "\(workoutID)|\(kind.rawValue)"
        guard awarded.insert(awardKey).inserted else {
            throw DuplicateXPAppend(workoutID: workoutID, kind: kind)
        }
        for (id, best) in rollingBests { bestValues[id] = best }
        commits.append(RecordedWorkoutScore(
            workoutID: workoutID,
            xpBySkill: xpBySkill,
            kind: kind,
            occurredAt: occurredAt,
            rollingBests: rollingBests,
            workout: workout,
            recoveryEnergyDebit: recoveryEnergyDebit,
            equipmentDrops: equipmentDrops,
            petRolls: petRolls,
            sessionDrops: sessionDrops,
            clueScrollRoll: clueScrollRoll
        ))
    }
}

private actor ConcurrencyTrackingScoreStore: WorkoutScoreStore {
    private var activeBestReads = 0
    private(set) var maximumConcurrentBestReads = 0
    private(set) var committedWorkoutIDs: [String] = []

    func bests(
        forExerciseIDs _: [String]
    ) async -> [String: LiftingXP.RollingBest] {
        activeBestReads += 1
        maximumConcurrentBestReads = max(
            maximumConcurrentBestReads,
            activeBestReads
        )
        try? await Task.sleep(for: .milliseconds(50))
        activeBestReads -= 1
        return [:]
    }

    func commit(
        workoutID: String,
        xpBySkill _: [Skill: Double],
        kind _: XPKind,
        occurredAt _: Date,
        rollingBests _: [String: LiftingXP.RollingBest]
    ) {
        committedWorkoutIDs.append(workoutID)
    }
}
