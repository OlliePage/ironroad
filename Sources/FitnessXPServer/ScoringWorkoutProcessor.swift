import FitnessXPCore
import Foundation
import HevyKit
import Logging

/// The persistence operation a scored workout requires.
///
/// XP and rolling-best state describe the same calculation and must be
/// committed atomically in production. Keeping that operation in one protocol
/// prevents a successful XP append followed by a failed best update from
/// stranding the workout in a permanently unretryable half-state.
public protocol WorkoutScoreStore: Sendable {
    func bests(
        forExerciseIDs ids: [String]
    ) async throws -> [String: LiftingXP.RollingBest]

    func commit(
        workoutID: String,
        xpBySkill: [Skill: Double],
        kind: XPKind,
        occurredAt: Date,
        rollingBests: [String: LiftingXP.RollingBest]
    ) async throws

    /// Commits the immutable drill-down in the same transaction as its XP
    /// award where the concrete store supports it.
    func commit(
        workoutID: String,
        xpBySkill: [Skill: Double],
        kind: XPKind,
        occurredAt: Date,
        rollingBests: [String: LiftingXP.RollingBest],
        workout: WorkoutDetailPayload
    ) async throws
}

public extension WorkoutScoreStore {
    /// Source-compatible fallback for test and legacy split stores. Production
    /// SQLite provides its own witness and persists all rows atomically.
    func commit(
        workoutID: String,
        xpBySkill: [Skill: Double],
        kind: XPKind,
        occurredAt: Date,
        rollingBests: [String: LiftingXP.RollingBest],
        workout _: WorkoutDetailPayload
    ) async throws {
        try await commit(
            workoutID: workoutID,
            xpBySkill: xpBySkill,
            kind: kind,
            occurredAt: occurredAt,
            rollingBests: rollingBests
        )
    }
}

/// A fetched response that is unsafe to turn into append-only XP.
public enum ScoringWorkoutProcessorError: Error, Sendable, Equatable {
    case missingWorkoutID
    case workoutIDMismatch(expected: String, actual: String)
    case missingExercises(workoutID: String)
    case missingOrInvalidTimestamp(workoutID: String)
    case inconsistentSetTrace(exerciseID: String, setIndex: Int)
    case workoutHistoryDoesNotReconcile(skill: Skill)
}

/// Fetches a Hevy workout, adapts it, scores it and commits the result.
public struct ScoringWorkoutProcessor: WorkoutProcessor {
    private let fetchWorkout: @Sendable (String) async throws -> HevyWorkout
    private let templates: any ExerciseTemplateProviding
    private let scoreStore: any WorkoutScoreStore
    private let configuration: BodyweightConfiguration
    private let liftingConstants: LiftingXP.Constants
    private let logger: Logger
    private let serialization = ScoringSerializationGate()

    /// Production initializer. Its store commits XP and rolling bests together.
    public init(
        fetchWorkout: @escaping @Sendable (String) async throws -> HevyWorkout,
        templates: any ExerciseTemplateProviding,
        scoreStore: any WorkoutScoreStore,
        configuration: BodyweightConfiguration,
        liftingConstants: LiftingXP.Constants = .default,
        logger: Logger = Logger(label: "fitness-xp.scoring")
    ) {
        self.fetchWorkout = fetchWorkout
        self.templates = templates
        self.scoreStore = scoreStore
        self.configuration = configuration
        self.liftingConstants = liftingConstants
        self.logger = logger
    }

    /// Compatibility initializer for independent in-memory stores and tests.
    /// Production wiring should use `scoreStore:` so both writes are atomic.
    public init(
        fetchWorkout: @escaping @Sendable (String) async throws -> HevyWorkout,
        templates: any ExerciseTemplateProviding,
        rollingBests: any RollingBestStore,
        xpStore: any SkillXPStore,
        configuration: BodyweightConfiguration,
        liftingConstants: LiftingXP.Constants = .default,
        logger: Logger = Logger(label: "fitness-xp.scoring")
    ) {
        self.init(
            fetchWorkout: fetchWorkout,
            templates: templates,
            scoreStore: SplitWorkoutScoreStore(
                rollingBests: rollingBests,
                xpStore: xpStore
            ),
            configuration: configuration,
            liftingConstants: liftingConstants,
            logger: logger
        )
    }

    public func process(workoutID: String) async throws {
        try await serialization.withLock {
            try await processSerially(workoutID: workoutID)
        }
    }

    /// A rolling-best read and its score commit form one logical operation.
    /// Serializing that operation prevents concurrent webhook jobs from both
    /// scoring against the same stale best or committing an older best last.
    private func processSerially(workoutID: String) async throws {
        let workout = try await fetchWorkout(workoutID)
        guard let fetchedID = workout.id,
              !fetchedID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ScoringWorkoutProcessorError.missingWorkoutID
        }
        guard fetchedID == workoutID else {
            throw ScoringWorkoutProcessorError.workoutIDMismatch(
                expected: workoutID,
                actual: fetchedID
            )
        }
        guard let fetchedExercises = workout.exercises else {
            throw ScoringWorkoutProcessorError.missingExercises(workoutID: workoutID)
        }
        guard let occurredAt = workout.endDate ?? workout.startDate else {
            throw ScoringWorkoutProcessorError.missingOrInvalidTimestamp(
                workoutID: workoutID
            )
        }

        let templateIDs = Array(Set(
            fetchedExercises.compactMap(\.exerciseTemplateID)
        ))
        let templatesByID = try await templates.templates(forIDs: templateIDs)

        let adapted = WorkoutAdapter.adapt(
            workout: workout,
            templates: templatesByID,
            configuration: configuration
        )

        for skipped in adapted.skipped {
            logger.warning("Exercise not scored", metadata: [
                "workoutID": .string(workoutID),
                "exercise": .string(skipped.exerciseTitle),
                "reason": .string(skipped.reason)
            ])
        }

        if !adapted.unmappedMuscleGroups.isEmpty {
            logger.info("Muscle groups with no skill", metadata: [
                "workoutID": .string(workoutID),
                "groups": .string(
                    adapted.unmappedMuscleGroups
                        .map(\.rawValue)
                        .joined(separator: ", ")
                )
            ])
        }

        let exerciseIDs = adapted.exercises.map(\.id)
        let storedBests = try await scoreStore.bests(forExerciseIDs: exerciseIDs)
        let exercises = adapted.exercises.map { exercise in
            LiftingXP.Exercise(
                id: exercise.id,
                sets: exercise.sets,
                attribution: exercise.attribution,
                rollingBest: storedBests[exercise.id]
            )
        }

        let result = try LiftingXP.calculate(
            exercises: exercises,
            at: occurredAt,
            constants: liftingConstants
        )

        let workoutHistory = try makeWorkoutHistory(
            workout: workout,
            occurredAt: occurredAt,
            adapted: adapted,
            result: result
        )

        for unrecognised in result.unrecognisedSets {
            logger.warning("Unrecognised set type", metadata: [
                "workoutID": .string(workoutID),
                "exercise": .string(unrecognised.exerciseID),
                "setIndex": .stringConvertible(unrecognised.setIndex),
                "type": .string(unrecognised.rawType)
            ])
        }

        // Empty results are committed too. This records that the workout was
        // handled and gives direct callers the same duplicate protection as a
        // workout that happened to award XP.
        try await scoreStore.commit(
            workoutID: workoutID,
            xpBySkill: result.xpBySkill,
            kind: .earned,
            occurredAt: occurredAt,
            rollingBests: result.rollingBestsByExerciseID,
            workout: workoutHistory
        )

        if result.xpBySkill.isEmpty {
            logger.info("Workout scored nothing", metadata: [
                "workoutID": .string(workoutID)
            ])
        } else {
            logger.info("Workout scored", metadata: [
                "workoutID": .string(workoutID),
                "skills": .stringConvertible(result.xpBySkill.count),
                "totalXP": .stringConvertible(
                    result.xpBySkill.values.reduce(0, +)
                )
            ])
        }
    }

    private func makeWorkoutHistory(
        workout: HevyWorkout,
        occurredAt: Date,
        adapted: AdaptedWorkout,
        result: LiftingXP.Result
    ) throws -> WorkoutDetailPayload {
        struct SourceKey: Hashable {
            let exerciseIndex: Int
            let setIndex: Int
        }

        var resultsBySource: [SourceKey: LiftingXP.SetResult] = [:]
        for setResult in result.setResults {
            guard let sources = adapted.setSourcesByExerciseID[setResult.exerciseID],
                  sources.indices.contains(setResult.setIndex)
            else {
                throw ScoringWorkoutProcessorError.inconsistentSetTrace(
                    exerciseID: setResult.exerciseID,
                    setIndex: setResult.setIndex
                )
            }
            let source = sources[setResult.setIndex]
            let key = SourceKey(
                exerciseIndex: source.sourceExerciseIndex,
                setIndex: source.sourceSetIndex
            )
            guard resultsBySource.updateValue(setResult, forKey: key) == nil else {
                throw ScoringWorkoutProcessorError.inconsistentSetTrace(
                    exerciseID: setResult.exerciseID,
                    setIndex: setResult.setIndex
                )
            }
        }

        var exerciseReasons: [Int: String] = [:]
        var setReasons: [SourceKey: String] = [:]
        for skipped in adapted.skipped {
            guard let exerciseIndex = skipped.sourceExerciseIndex else { continue }
            if let setIndex = skipped.sourceSetIndex {
                setReasons[SourceKey(
                    exerciseIndex: exerciseIndex,
                    setIndex: setIndex
                )] = skipped.reason
            } else {
                exerciseReasons[exerciseIndex] = skipped.reason
            }
        }

        let exercises = (workout.exercises ?? []).enumerated().map {
            sourceExerciseIndex, exercise in
            let sets = (exercise.sets ?? []).enumerated().map { sourceSetIndex, set in
                let key = SourceKey(
                    exerciseIndex: sourceExerciseIndex,
                    setIndex: sourceSetIndex
                )
                let setResult = resultsBySource[key]
                let attributions = Skill.allCases.compactMap { skill in
                    setResult?.xpBySkill[skill].map {
                        WorkoutXPAttributionPayload(skill: skill, xp: $0)
                    }
                }
                let message = setResult?.message
                    ?? setReasons[key]
                    ?? exerciseReasons[sourceExerciseIndex]
                    ?? "This set hasn’t been scored."

                return WorkoutSetPayload(
                    index: sourceSetIndex,
                    type: set.type?.rawValue ?? WorkoutAdapter.missingSetTypeLabel,
                    weightKilograms: set.weightKg,
                    repetitions: set.reps,
                    distanceMetres: set.distanceMeters,
                    durationSeconds: set.durationSeconds,
                    rpe: set.rpe,
                    attributions: attributions,
                    isScored: setResult?.isScored ?? false,
                    message: setResult?.isScored == true ? nil : message
                )
            }

            let title = exercise.title?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return WorkoutExercisePayload(
                index: sourceExerciseIndex,
                title: title?.isEmpty == false ? title! : "Untitled exercise",
                templateID: exercise.exerciseTemplateID,
                sets: sets
            )
        }

        let constants = WorkoutHistoryConstants.default
        let exerciseTotals = exercises
            .flatMap(\.attributions)
            .reduce(into: [Skill: Double]()) { totals, attribution in
                if let skill = Skill(rawValue: attribution.skill) {
                    totals[skill, default: 0] += attribution.xp
                }
            }
        for skill in Skill.allCases {
            guard constants.reconciles(
                exerciseTotals[skill] ?? 0,
                result.xpBySkill[skill] ?? 0
            ) else {
                throw ScoringWorkoutProcessorError.workoutHistoryDoesNotReconcile(
                    skill: skill
                )
            }
        }

        let title = workout.title?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let attributions = Skill.allCases.compactMap { skill in
            result.xpBySkill[skill].map {
                WorkoutXPAttributionPayload(skill: skill, xp: $0)
            }
        }
        return WorkoutDetailPayload(
            id: workout.id ?? "",
            title: title?.isEmpty == false ? title! : "Workout",
            startedAt: workout.startDate,
            endedAt: occurredAt,
            attributions: attributions,
            exercises: exercises,
            detailsAvailable: true,
            detailMessage: nil
        )
    }
}

/// A small FIFO async mutex. Actor methods are otherwise re-entrant at each
/// suspension point, so an actor-based processor alone would not protect the
/// read-calculate-commit sequence above.
private actor ScoringSerializationGate {
    private var isLocked = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func withLock<T: Sendable>(
        _ operation: @Sendable () async throws -> T
    ) async rethrows -> T {
        await acquire()
        do {
            let result = try await operation()
            release()
            return result
        } catch {
            release()
            throw error
        }
    }

    private func acquire() async {
        guard isLocked else {
            isLocked = true
            return
        }

        await withCheckedContinuation { continuation in
            waiters.append(continuation)
        }
    }

    private func release() {
        guard !waiters.isEmpty else {
            isLocked = false
            return
        }

        waiters.removeFirst().resume()
    }
}

/// Adapts the original two-store seam. It is intentionally not used by the
/// SQLite production path, where the two writes share one transaction.
private struct SplitWorkoutScoreStore: WorkoutScoreStore {
    let rollingBests: any RollingBestStore
    let xpStore: any SkillXPStore

    func bests(
        forExerciseIDs ids: [String]
    ) async throws -> [String: LiftingXP.RollingBest] {
        try await rollingBests.bests(forExerciseIDs: ids)
    }

    func commit(
        workoutID: String,
        xpBySkill: [Skill: Double],
        kind: XPKind,
        occurredAt: Date,
        rollingBests bests: [String: LiftingXP.RollingBest]
    ) async throws {
        try await xpStore.append(
            workoutID: workoutID,
            xpBySkill: xpBySkill,
            kind: kind,
            occurredAt: occurredAt
        )
        try await rollingBests.save(bests)
    }
}
