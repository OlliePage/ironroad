import IronroadCore
import Foundation

/// An exercise that could not be scored, and why.
///
/// Surfaced rather than silently dropped: append-only XP means the session is
/// not revisited after an adapter mistake is discovered.
public struct SkippedExercise: Sendable, Equatable {
    public let exerciseTitle: String
    public let templateID: String?
    public let reason: String
    public let sourceExerciseIndex: Int?
    public let sourceSetIndex: Int?

    public init(
        exerciseTitle: String,
        templateID: String?,
        reason: String,
        sourceExerciseIndex: Int? = nil,
        sourceSetIndex: Int? = nil
    ) {
        self.exerciseTitle = exerciseTitle
        self.templateID = templateID
        self.reason = reason
        self.sourceExerciseIndex = sourceExerciseIndex
        self.sourceSetIndex = sourceSetIndex
    }
}

/// Trace from an adapted row back to the exact source occurrence. Repeated
/// uses of one template are merged for rolling-best maths, but must remain
/// separate in the Adventure Log.
public struct AdaptedSetSource: Sendable, Equatable {
    public let sourceExerciseIndex: Int
    public let sourceSetIndex: Int

    public init(sourceExerciseIndex: Int, sourceSetIndex: Int) {
        self.sourceExerciseIndex = sourceExerciseIndex
        self.sourceSetIndex = sourceSetIndex
    }
}

public struct AdaptedWorkout: Sendable, Equatable {
    public let exercises: [LiftingXP.Exercise]
    public let skipped: [SkippedExercise]
    public let unmappedMuscleGroups: [HevyMuscleGroup]
    public let setSourcesByExerciseID: [String: [AdaptedSetSource]]

    public init(
        exercises: [LiftingXP.Exercise],
        skipped: [SkippedExercise],
        unmappedMuscleGroups: [HevyMuscleGroup],
        setSourcesByExerciseID: [String: [AdaptedSetSource]] = [:]
    ) {
        self.exercises = exercises
        self.skipped = skipped
        self.unmappedMuscleGroups = unmappedMuscleGroups
        self.setSourcesByExerciseID = setSourcesByExerciseID
    }
}

extension HevyExerciseTemplate {
    /// Whether a version's lifting rules may score this template at all. A
    /// built-in one always; one the player made only from `ScoringVersion.v8`;
    /// one that does not say which it is, never.
    public func isScorable(under constants: LiftingXP.Constants) -> Bool {
        switch isCustom {
        case false?: true
        case true?: constants.scoresCustomTemplates
        case nil: false
        }
    }
}

/// Translates Hevy's vocabulary into the pure lifting engine's input.
///
/// This remains synchronous and side-effect free. Stored rolling-best state is
/// attached by the scoring processor after adaptation.
public enum WorkoutAdapter {
    /// The diagnostic raw label used when Hevy omitted the optional set type.
    /// It is deliberately not `.normal`: absence is not evidence of a normal
    /// working set, and guessing would write permanent XP.
    public static let missingSetTypeLabel = "<missing>"

    public static func adapt(
        workout: HevyWorkout,
        templates: [String: HevyExerciseTemplate],
        configuration: BodyweightConfiguration,
        attributionConstants: MuscleGroupAttribution.Constants = .default,
        lifting: LiftingXP.Constants = .default,
        activityExerciseIndices: Set<Int> = []
    ) -> AdaptedWorkout {
        var setsByTemplateID: [String: [LiftingXP.Set]] = [:]
        var templateOrder: [String] = []
        var attributionByTemplateID: [String: [LiftingXP.Attribution]] = [:]
        var sourcesByTemplateID: [String: [AdaptedSetSource]] = [:]
        var skipped: [SkippedExercise] = []
        var unmapped: [HevyMuscleGroup] = []

        for (sourceExerciseIndex, exercise) in (workout.exercises ?? []).enumerated() {
            let title = exercise.title ?? "Untitled exercise"

            guard let templateID = exercise.exerciseTemplateID,
                  let template = templates[templateID]
            else {
                skipped.append(SkippedExercise(
                    exerciseTitle: title,
                    templateID: exercise.exerciseTemplateID,
                    reason: IngestCopy.noExerciseTemplate.message,
                    sourceExerciseIndex: sourceExerciseIndex
                ))
                continue
            }

            // Custom templates score only under a version that says so.
            // Earlier versions skip them exactly as they always did, so their
            // stamped workouts replay unchanged (decision 5).
            guard template.isScorable(under: lifting) else {
                skipped.append(SkippedExercise(
                    exerciseTitle: title,
                    templateID: templateID,
                    reason: template.isCustom == true
                        ? IngestCopy.customExerciseNotScored.message
                        : IngestCopy.customTemplateFlagMissing.message,
                    sourceExerciseIndex: sourceExerciseIndex
                ))
                continue
            }

            let type = HevyExerciseType(rawValue: template.type)
            if type == .timeOrDistance {
                skipped.append(SkippedExercise(
                    exerciseTitle: title,
                    templateID: templateID,
                    reason: activityExerciseIndices.contains(sourceExerciseIndex)
                        ? IngestCopy.scoredAsSeparateActivity.message
                        : IngestCopy.timedOrMeasuredNotScored.message,
                    sourceExerciseIndex: sourceExerciseIndex
                ))
                continue
            }
            if case .unrecognised(let raw) = type {
                skipped.append(SkippedExercise(
                    exerciseTitle: title,
                    templateID: templateID,
                    reason: IngestCopy.unrecognisedExerciseTypeMessage(raw: raw),
                    sourceExerciseIndex: sourceExerciseIndex
                ))
                continue
            }

            // A timed hold scores only under a version that sets a tempo.
            // Earlier versions skip it exactly as they always did, so their
            // stamped workouts replay unchanged (decision 5).
            if type == .timed, lifting.holdSecondsPerRepetition == nil {
                skipped.append(SkippedExercise(
                    exerciseTitle: title,
                    templateID: templateID,
                    reason: activityExerciseIndices.contains(sourceExerciseIndex)
                        ? IngestCopy.scoredAsSeparateActivity.message
                        : IngestCopy.timedOrMeasuredNotScored.message,
                    sourceExerciseIndex: sourceExerciseIndex
                ))
                continue
            }

            let attributed = MuscleGroupAttribution.attribution(
                for: template,
                constants: attributionConstants
            )
            unmapped.append(contentsOf: attributed.unmapped)

            guard !attributed.isEmpty else {
                skipped.append(SkippedExercise(
                    exerciseTitle: title,
                    templateID: templateID,
                    reason: activityExerciseIndices.contains(sourceExerciseIndex)
                        ? IngestCopy.scoredAsSeparateActivity.message
                        : IngestCopy.noMuscleGroupMapping.message,
                    sourceExerciseIndex: sourceExerciseIndex
                ))
                continue
            }

            var adaptedSets: [LiftingXP.Set] = []
            for (sourceSetIndex, set) in (exercise.sets ?? []).enumerated() {
                let kind = set.type?.liftingSetKind
                    ?? .unrecognised(Self.missingSetTypeLabel)

                // Preserve unknown and missing set types as marked rows. The
                // core engine skips them before validating load or reps, so
                // placeholder zeroes cannot score or affect rolling e1RM.
                if case .unrecognised = kind {
                    adaptedSets.append(LiftingXP.Set(
                        weightKilograms: set.weightKg ?? 0,
                        repetitions: set.reps ?? 0,
                        kind: kind
                    ))
                    sourcesByTemplateID[templateID, default: []].append(
                        AdaptedSetSource(
                            sourceExerciseIndex: sourceExerciseIndex,
                            sourceSetIndex: sourceSetIndex
                        )
                    )
                    continue
                }

                let reps: Double
                if type == .timed, let tempo = lifting.holdSecondsPerRepetition {
                    guard let held = LiftingXP.holdRepetitions(
                        durationSeconds: set.durationSeconds,
                        secondsPerRepetition: tempo
                    ) else {
                        skipped.append(SkippedExercise(
                            exerciseTitle: title,
                            templateID: templateID,
                            reason: IngestCopy.missingOrInvalidHoldTime.message,
                            sourceExerciseIndex: sourceExerciseIndex,
                            sourceSetIndex: sourceSetIndex
                        ))
                        continue
                    }
                    reps = held
                } else {
                    guard let logged = set.reps, logged.isFinite, logged > 0 else {
                        skipped.append(SkippedExercise(
                            exerciseTitle: title,
                            templateID: templateID,
                            reason: IngestCopy.missingOrInvalidRepetitions.message,
                            sourceExerciseIndex: sourceExerciseIndex,
                            sourceSetIndex: sourceSetIndex
                        ))
                        continue
                    }
                    reps = logged
                }

                switch resolveLoad(
                    type: type,
                    setWeightKilograms: set.weightKg,
                    configuration: configuration
                ) {
                case .load(let load):
                    adaptedSets.append(LiftingXP.Set(
                        weightKilograms: load,
                        repetitions: reps,
                        kind: kind
                    ))
                    sourcesByTemplateID[templateID, default: []].append(
                        AdaptedSetSource(
                            sourceExerciseIndex: sourceExerciseIndex,
                            sourceSetIndex: sourceSetIndex
                        )
                    )
                case .notLifting:
                    continue
                case .unscorable(let reason):
                    skipped.append(SkippedExercise(
                        exerciseTitle: title,
                        templateID: templateID,
                        reason: reason,
                        sourceExerciseIndex: sourceExerciseIndex,
                        sourceSetIndex: sourceSetIndex
                    ))
                }
            }

            guard !adaptedSets.isEmpty else { continue }

            if setsByTemplateID[templateID] == nil {
                templateOrder.append(templateID)
                attributionByTemplateID[templateID] = attributed.shares.map {
                    LiftingXP.Attribution(skill: $0.skill, share: $0.share)
                }
            }
            setsByTemplateID[templateID, default: []].append(contentsOf: adaptedSets)
        }

        let exercises = templateOrder.map { templateID in
            LiftingXP.Exercise(
                id: templateID,
                sets: setsByTemplateID[templateID] ?? [],
                attribution: attributionByTemplateID[templateID] ?? []
            )
        }

        return AdaptedWorkout(
            exercises: exercises,
            skipped: skipped,
            unmappedMuscleGroups: unmapped,
            setSourcesByExerciseID: sourcesByTemplateID
        )
    }
}
