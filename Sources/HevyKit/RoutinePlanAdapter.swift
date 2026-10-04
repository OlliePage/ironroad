import Foundation
import IronroadCore

/// A change to one planned set, kept on the plan and never written back to
/// the routine in Hevy. Nil fields keep the routine's own value. A `setIndex`
/// past the routine's last set adds a set (in index order), and needs its
/// repetitions; `kind` is a Hevy set type ("normal", "warmup", "dropset",
/// "failure").
public struct RoutinePlanOverride: Codable, Sendable, Equatable, Hashable {
    public let exerciseIndex: Int
    public let setIndex: Int
    public let weightKilograms: Double?
    public let repetitions: Double?
    public let kind: String?

    public init(exerciseIndex: Int, setIndex: Int, weightKilograms: Double? = nil, repetitions: Double? = nil,
                kind: String? = nil) {
        self.exerciseIndex = exerciseIndex
        self.setIndex = setIndex
        self.weightKilograms = weightKilograms
        self.repetitions = repetitions
        self.kind = kind
    }
}

/// Turns a saved routine into a planned session for `XPForecast`, through
/// the same adapters ingest uses: `WorkoutAdapter` for lifting (custom
/// templates, timed and cardio work, missing weights and unknown set types
/// are refused exactly as for a real workout) and `HevyActivityAdapter` with
/// `ActivityScoring.score` for cardio. What they refuse becomes "not
/// estimated" with ingest's own reason, so a partly estimated routine says so.
public enum RoutinePlanAdapter {

    public struct Context: Sendable {
        public let sessionID: String
        public let plannedAt: Date
        public let version: ScoringVersion
        public let bodyMassKilograms: Double
        public let energyMultiplier: Double
        /// `.energyAtTodaysTier` or `.energyUnknown`: how the multiplier was chosen.
        public let energyAssumption: XPForecast.Assumption
        public let equipmentBoosts: [EquipmentXPBoost]

        public init(sessionID: String, plannedAt: Date, version: ScoringVersion, bodyMassKilograms: Double,
                    energyMultiplier: Double, energyAssumption: XPForecast.Assumption,
                    equipmentBoosts: [EquipmentXPBoost] = []) {
            self.sessionID = sessionID
            self.plannedAt = plannedAt
            self.version = version
            self.bodyMassKilograms = bodyMassKilograms
            self.energyMultiplier = energyMultiplier
            self.energyAssumption = energyAssumption
            self.equipmentBoosts = equipmentBoosts
        }
    }

    public static func plannedSession(
        routine: HevyRoutine,
        templates: [String: HevyExerciseTemplate],
        overrides: [RoutinePlanOverride] = [],
        context: Context
    ) -> XPForecast.PlannedSession {
        let byPosition = Dictionary(overrides.map { (Position($0.exerciseIndex, $0.setIndex), $0) }) { _, last in last }
        var usedRange = false
        var hasFailureSet = false
        var notEstimated: [XPForecast.NotEstimated] = []
        let routineExercises = routine.exercises ?? []

        let exercises = routineExercises.enumerated().map { exerciseIndex, exercise in
            let planned = exercise.sets ?? []
            var sets = planned.enumerated().map { setIndex, set in
                let override = byPosition[Position(exerciseIndex, setIndex)]
                let type = override?.kind.map(HevySetType.init(rawValue:)) ?? set.type
                if override?.repetitions == nil, set.repetitionsFromRange { usedRange = true }
                if type == .failure { hasFailureSet = true }
                return HevySet(
                    index: set.index, type: type,
                    weightKg: override?.weightKilograms ?? set.weightKg,
                    reps: override?.repetitions ?? set.plannedRepetitions,
                    distanceMeters: set.distanceMeters, durationSeconds: set.durationSeconds,
                    rpe: set.rpe, customMetric: set.customMetric
                )
            }
            // Sets added for this plan only, after the routine's own.
            for added in overrides.filter({ $0.exerciseIndex == exerciseIndex && $0.setIndex >= planned.count })
                .sorted(by: { $0.setIndex < $1.setIndex }) {
                let type = HevySetType(rawValue: added.kind ?? "normal")
                if type == .failure { hasFailureSet = true }
                sets.append(HevySet(index: Double(sets.count), type: type, weightKg: added.weightKilograms,
                                    reps: added.repetitions))
            }
            return HevyExercise(
                index: exercise.index, title: exercise.title, notes: exercise.notes,
                exerciseTemplateID: exercise.exerciseTemplateID, supersetsID: exercise.supersetID,
                sets: sets
            )
        }
        let iso = ISO8601DateFormatter()
        let workout = HevyWorkout(
            id: context.sessionID, title: routine.title, routineID: routine.id,
            startTime: iso.string(from: context.plannedAt), endTime: iso.string(from: context.plannedAt),
            exercises: exercises
        )

        // Cardio first, as ingest founds activities before it adapts lifting.
        var activities: [XPForecast.PlannedActivity] = []
        var usesFlexibility = false
        var estimatedIndices: Set<Int> = []
        let rows = context.version.activity == nil ? [] : HevyActivityAdapter.rows(
            workout: workout, workoutID: context.sessionID, occurredAt: context.plannedAt, templates: templates)
        for row in rows {
            let title = exercises[row.sourceExerciseIndex].title ?? ActivityDisplayCopy.title(for: row.record.activity)
            // Flexibility is assumed to be the first of its day.
            let score = try? ActivityScoring.score(row.record.evidence(), version: context.version)
            if let score, score.baseXP > 0, !score.skillShares.isEmpty {
                activities.append(.init(key: "a\(row.sourceExerciseIndex)", title: title, baseXPBySkill: score.skillShares))
                if row.record.activity == .yoga || row.record.activity == .pilates { usesFlexibility = true }
                estimatedIndices.insert(row.sourceExerciseIndex)
            } else {
                notEstimated.append(.init(exerciseTitle: title,
                                          reason: score?.explanation.message ?? ActivityScoreCopy.noEvidenceRecorded.message,
                                          sourceExerciseIndex: row.sourceExerciseIndex))
            }
        }
        let activityIndices = Set(rows.map(\.sourceExerciseIndex))

        let adapted = WorkoutAdapter.adapt(
            workout: workout, templates: templates,
            configuration: BodyweightConfiguration(bodyMassKilograms: context.bodyMassKilograms),
            lifting: context.version.lifting, activityExerciseIndices: activityIndices
        )
        for skipped in adapted.skipped {
            // Its own activity row already accounts for this exercise.
            if let index = skipped.sourceExerciseIndex, activityIndices.contains(index) { continue }
            notEstimated.append(.init(exerciseTitle: skipped.exerciseTitle, reason: skipped.reason,
                                      sourceExerciseIndex: skipped.sourceExerciseIndex,
                                      sourceSetIndex: skipped.sourceSetIndex))
        }
        // An exercise with no sets planned has nothing to estimate; ingest
        // skips it silently, the planner says why.
        for (index, exercise) in exercises.enumerated() where (exercise.sets ?? []).isEmpty {
            notEstimated.append(.init(exerciseTitle: exercise.title ?? "Untitled exercise",
                                      reason: Self.noSetsPlanned, sourceExerciseIndex: index))
        }
        var usesBodyMass = false
        var bareBodyweight = false
        var bodyMassExerciseIDs: Set<String> = []
        for exercise in adapted.exercises {
            let sources = adapted.setSourcesByExerciseID[exercise.id] ?? []
            for (set, source) in zip(exercise.sets, sources) {
                if case .unrecognised(let raw) = set.kind {
                    notEstimated.append(.init(
                        exerciseTitle: exercises[source.sourceExerciseIndex].title ?? "Untitled exercise",
                        reason: IngestCopy.unrecognisedSetTypeMessage(raw: raw),
                        sourceExerciseIndex: source.sourceExerciseIndex, sourceSetIndex: source.sourceSetIndex))
                } else {
                    estimatedIndices.insert(source.sourceExerciseIndex)
                }
            }
            if let template = templates[exercise.id] {
                let type = HevyExerciseType(rawValue: template.type)
                switch type {
                case .bodyweightReps, .weightedBodyweight, .assistedBodyweight, .timed:
                    usesBodyMass = true
                    bodyMassExerciseIDs.insert(exercise.id)
                default: break
                }
                // Ingest reads a missing added or assisting weight as none.
                // For a plan that is an assumption, so it is labelled.
                if type == .weightedBodyweight || type == .assistedBodyweight {
                    bareBodyweight = bareBodyweight || sources.contains { source in
                        exercises[source.sourceExerciseIndex].sets?[source.sourceSetIndex].weightKg == nil
                    }
                }
            }
        }
        notEstimated.sort {
            ($0.sourceExerciseIndex ?? Int.max, $0.sourceSetIndex ?? -1) < ($1.sourceExerciseIndex ?? Int.max, $1.sourceSetIndex ?? -1)
        }

        var assumptions: [XPForecast.Assumption] = [context.energyAssumption]
        if usedRange { assumptions.append(.repRangeFromBottom) }
        if hasFailureSet { assumptions.append(.failureSetAtPlannedReps) }
        if usesBodyMass { assumptions.append(.latestBodyMass) }
        if bareBodyweight { assumptions.append(.noAddedWeightPlanned) }
        if usesFlexibility { assumptions.append(.flexibilityFirstOfDay) }
        if !overrides.isEmpty { assumptions.append(.plannedOverride) }

        var titles: [String: String] = [:]
        for exercise in adapted.exercises {
            titles[exercise.id] = templates[exercise.id]?.title
                ?? exercises.first { $0.exerciseTemplateID == exercise.id }?.title ?? exercise.id
        }
        return XPForecast.PlannedSession(
            id: context.sessionID,
            title: routine.title ?? "Routine",
            plannedAt: context.plannedAt,
            scoringVersion: context.version.id,
            exercises: adapted.exercises,
            bodyMassKilograms: context.bodyMassKilograms,
            modifiersByExerciseID: EquipmentXPModifier.modifiers(
                boosts: context.equipmentBoosts,
                taggedExerciseIDs: EquipmentExerciseTags.taggedExerciseIDs(templatesByID: templates)),
            activities: activities,
            energyMultiplier: context.energyMultiplier,
            coverage: .init(exerciseCount: routineExercises.count, estimatedExerciseCount: estimatedIndices.count,
                            notEstimated: notEstimated),
            assumptions: assumptions,
            exerciseTitles: titles,
            sourceCoordinatesByExerciseID: adapted.setSourcesByExerciseID.mapValues { sources in
                sources.map { WorkoutSetCoordinate(exerciseIndex: $0.sourceExerciseIndex, setIndex: $0.sourceSetIndex) }
            },
            bodyMassExerciseIDs: bodyMassExerciseIDs
        )
    }

    /// The reason an exercise with no planned sets is not estimated.
    public static let noSetsPlanned = "No sets planned."

    private struct Position: Hashable {
        let exercise: Int
        let set: Int
        init(_ exercise: Int, _ set: Int) { self.exercise = exercise; self.set = set }
    }
}
