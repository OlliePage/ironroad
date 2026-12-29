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
/// templates the version does not score, timed and cardio work, missing weights
/// and unknown set types are refused exactly as for a real workout) and
/// `HevyActivityAdapter` with `ActivityScoring.score` for cardio. What they
/// refuse becomes "not estimated" with ingest's own reason, so a partly
/// estimated routine says so.
public enum RoutinePlanAdapter {

    public struct Context: Sendable {
        public let sessionID: String
        public let plannedAt: Date
        /// `XPForecast.PlannedSession.startsAt`: nil when it is `plannedAt`.
        public let startsAt: Date?
        /// `XPForecast.PlannedSession.turn`: nil for one not in the plan yet.
        public let turn: XPForecast.PlannedSession.Turn?
        public let version: ScoringVersion
        /// Nil for a player who has given no weight. Every lift is scored
        /// against it, so none can then be estimated.
        public let bodyMassKilograms: Double?
        public let bonusWeekend: BonusWeekend?
        public let energyMultiplier: Double
        /// `.energyAtTodaysTier` or `.energyUnknown`: how the multiplier was chosen.
        public let energyAssumption: XPForecast.Assumption
        public let equipmentBoosts: [EquipmentXPBoost]
        public let outfit: [WornOutfitPiece]
        /// Everything worn from the bag, for the gear a run or a swim counts.
        public let worn: [WornSlot: ItemID]

        public init(sessionID: String, plannedAt: Date, version: ScoringVersion, bodyMassKilograms: Double?,
                    energyMultiplier: Double, energyAssumption: XPForecast.Assumption,
                    equipmentBoosts: [EquipmentXPBoost] = [], outfit: [WornOutfitPiece] = [], bonusWeekend: BonusWeekend? = nil,
                    startsAt: Date? = nil, worn: [WornSlot: ItemID] = [:], turn: XPForecast.PlannedSession.Turn? = nil) {
            self.sessionID = sessionID
            self.plannedAt = plannedAt
            self.startsAt = startsAt
            self.turn = turn
            self.version = version
            self.bodyMassKilograms = bodyMassKilograms
            self.bonusWeekend = bonusWeekend
            self.energyMultiplier = energyMultiplier
            self.energyAssumption = energyAssumption
            self.equipmentBoosts = equipmentBoosts
            self.outfit = outfit
            self.worn = worn
        }
    }

    /// A plan's changes on a newer copy of its routine. Each is kept under the
    /// place of its exercise, so it follows the exercise to a new one. If the
    /// exercise is gone, or its sets are no longer the same in number and type,
    /// its changes go: they would land on sets they were not made for.
    public static func overrides(_ overrides: [RoutinePlanOverride], movedFrom old: HevyRoutine,
                                 to new: HevyRoutine) -> [RoutinePlanOverride] {
        /// Where a routine has each exercise, and the types of its sets there.
        func places(in routine: HevyRoutine) -> [String: [(index: Int, sets: [HevySetType?])]] {
            Dictionary(grouping: (routine.exercises ?? []).enumerated()) { $1.exerciseTemplateID ?? $1.title ?? "" }
                .mapValues { $0.map { ($0.offset, ($0.element.sets ?? []).map(\.type)) } }
        }
        let after = places(in: new)
        var moved: [Int: Int] = [:]
        for (exercise, before) in places(in: old) {
            guard let now = after[exercise], now.map(\.sets) == before.map(\.sets) else { continue }
            for (from, to) in zip(before, now) { moved[from.index] = to.index }
        }
        return overrides.compactMap { change in
            moved[change.exerciseIndex].map {
                RoutinePlanOverride(exerciseIndex: $0, setIndex: change.setIndex, weightKilograms: change.weightKilograms,
                                    repetitions: change.repetitions, kind: change.kind)
            }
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

        // The number each set has in the plan. A set added for this plan keeps
        // the one its change was saved with, where the next change looks for it.
        var setNumbers: [[Int]] = []
        let exercises = routineExercises.enumerated().map { exerciseIndex, exercise in
            let planned = exercise.sets ?? []
            // A hold is scored by its seconds; a plan changes its repetitions.
            let isTimed = HevyExerciseType(rawValue: exercise.exerciseTemplateID.flatMap { templates[$0]?.type }) == .timed
            func holdSeconds(_ repetitions: Double?) -> Double? {
                guard isTimed, let repetitions, let tempo = context.version.lifting.holdSecondsPerRepetition else { return nil }
                return repetitions * tempo
            }
            var sets = planned.enumerated().map { setIndex, set in
                let override = byPosition[Position(exerciseIndex, setIndex)]
                let type = override?.kind.map(HevySetType.init(rawValue:)) ?? set.type
                if override?.repetitions == nil, set.repetitionsFromRange { usedRange = true }
                if type == .failure { hasFailureSet = true }
                return HevySet(
                    index: set.index, type: type,
                    weightKg: override?.weightKilograms ?? set.weightKg,
                    reps: override?.repetitions ?? set.plannedRepetitions,
                    distanceMeters: set.distanceMeters,
                    durationSeconds: holdSeconds(override?.repetitions) ?? set.durationSeconds,
                    rpe: set.rpe, customMetric: set.customMetric
                )
            }
            // Sets added for this plan only, after the routine's own. One sent
            // without a weight has the last set's: the added or assisting
            // weight of a bodyweight exercise is not the plan's to change.
            let extra = overrides.filter { $0.exerciseIndex == exerciseIndex && $0.setIndex >= planned.count }
                .sorted { $0.setIndex < $1.setIndex }
            for added in extra {
                let type = HevySetType(rawValue: added.kind ?? "normal")
                if type == .failure { hasFailureSet = true }
                sets.append(HevySet(index: Double(sets.count), type: type,
                                    weightKg: added.weightKilograms ?? planned.last?.weightKg, reps: added.repetitions,
                                    durationSeconds: holdSeconds(added.repetitions)))
            }
            setNumbers.append(Array(planned.indices) + extra.map(\.setIndex))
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
                activities.append(.init(key: "a\(row.sourceExerciseIndex)", title: title, baseXPBySkill: score.skillShares,
                                        activity: row.record.activity))
                if row.record.activity.isFlexibility { usesFlexibility = true }
                estimatedIndices.insert(row.sourceExerciseIndex)
            } else {
                notEstimated.append(.init(exerciseTitle: title,
                                          reason: score?.explanation.message ?? ActivityScoreCopy.noEvidenceRecorded.message,
                                          sourceExerciseIndex: row.sourceExerciseIndex))
            }
        }
        let activityIndices = Set(rows.map(\.sourceExerciseIndex))

        let adapted = if let bodyMass = context.bodyMassKilograms {
            WorkoutAdapter.adapt(
                workout: workout, templates: templates,
                configuration: BodyweightConfiguration(bodyMassKilograms: bodyMass),
                lifting: context.version.lifting, activityExerciseIndices: activityIndices
            )
        } else {
            AdaptedWorkout(exercises: [], skipped: exercises.enumerated().filter { $1.sets?.isEmpty == false }.map {
                SkippedExercise(exerciseTitle: $1.title ?? "Untitled exercise", templateID: $1.exerciseTemplateID,
                                reason: Self.noBodyMass, sourceExerciseIndex: $0)
            }, unmappedMuscleGroups: [])
        }
        var unweighted: [String: [XPForecast.UnweightedSet]] = [:]
        var unweightedOrder: [String] = []
        for skipped in adapted.skipped {
            // Its own activity row already accounts for this exercise.
            if let index = skipped.sourceExerciseIndex, activityIndices.contains(index) { continue }
            let kind: XPForecast.NotEstimated.Kind? = switch skipped.reason {
            case IngestCopy.noPositiveWeightLogged.message: .noWeight
            // Typing a weight would answer this one, but the planner shows a
            // body-mass exercise with nowhere to type it.
            case IngestCopy.customExerciseNeedsWeight.message:
                skipped.templateID.flatMap { templates[$0]?.type } == "weight_reps" ? .noWeight : .customExercise
            case IngestCopy.customExerciseNotScored.message, IngestCopy.customExerciseNotReviewed.message: .customExercise
            default: nil
            }
            notEstimated.append(.init(exerciseTitle: skipped.exerciseTitle, reason: skipped.reason,
                                      sourceExerciseIndex: skipped.sourceExerciseIndex,
                                      sourceSetIndex: skipped.sourceSetIndex, kind: kind))
            if kind == .noWeight, let templateID = skipped.templateID, let index = skipped.sourceExerciseIndex,
               let setIndex = skipped.sourceSetIndex, let set = exercises[index].sets?[setIndex] {
                if unweighted[templateID] == nil { unweightedOrder.append(templateID) }
                unweighted[templateID, default: []].append(.init(
                    coordinate: .init(exerciseIndex: index, setIndex: setNumbers[index][setIndex]), repetitions: set.reps ?? 0,
                    kind: set.type?.liftingSetKind ?? .normal))
            }
        }
        // An exercise with no sets planned has nothing to estimate; ingest
        // skips it silently, the planner says why.
        for (index, exercise) in exercises.enumerated() where (exercise.sets ?? []).isEmpty {
            notEstimated.append(.init(exerciseTitle: exercise.title ?? "Untitled exercise",
                                      reason: Self.noSetsPlanned, sourceExerciseIndex: index, kind: .noSetsPlanned))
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
                        sourceExerciseIndex: source.sourceExerciseIndex, sourceSetIndex: source.sourceSetIndex,
                        kind: .unrecognisedSetType))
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
        notEstimated = grouped(notEstimated, plannedSetCounts: exercises.map { ($0.sets ?? []).count })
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
        let unweightedExercises = unweightedOrder.compactMap { id -> XPForecast.UnweightedExercise? in
            guard let template = templates[id], let sets = unweighted[id] else { return nil }
            titles[id] = titles[id] ?? template.title
            return .init(
                id: id,
                attribution: MuscleGroupAttribution.attribution(for: template).shares.map {
                    LiftingXP.Attribution(skill: $0.skill, share: $0.share)
                },
                sets: sets.sorted { ($0.coordinate.exerciseIndex, $0.coordinate.setIndex) < ($1.coordinate.exerciseIndex, $1.coordinate.setIndex) })
        }
        let coordinates: [String: [WorkoutSetCoordinate]] = adapted.setSourcesByExerciseID.mapValues { sources in
            sources.map { source in
                let setNumber = setNumbers[source.sourceExerciseIndex][source.sourceSetIndex]
                return WorkoutSetCoordinate(exerciseIndex: source.sourceExerciseIndex, setIndex: setNumber)
            }
        }
        return XPForecast.PlannedSession(
            id: context.sessionID,
            title: routine.title ?? "Routine",
            plannedAt: context.plannedAt,
            scoringVersion: context.version.id,
            exercises: adapted.exercises,
            bodyMassKilograms: context.bodyMassKilograms ?? Self.unusedBodyMass,
            modifiersByExerciseID: OutfitAtIngest.modifiers(
                worn: context.outfit,
                exercises: adapted.exercises + unweightedExercises.map { .init(id: $0.id, sets: [], attribution: $0.attribution) },
                over: EquipmentXPModifier.modifiers(
                    boosts: context.equipmentBoosts,
                    taggedExerciseIDs: EquipmentExerciseTags.taggedExerciseIDs(templatesByID: templates)),
                version: context.version),
            activities: activities,
            energyMultiplier: context.energyMultiplier,
            coverage: .init(exerciseCount: routineExercises.count, estimatedExerciseCount: estimatedIndices.count,
                            notEstimated: notEstimated),
            assumptions: assumptions,
            exerciseTitles: titles,
            sourceCoordinatesByExerciseID: coordinates,
            bodyMassExerciseIDs: bodyMassExerciseIDs,
            unweightedExercises: unweightedExercises, bonusWeekend: context.bonusWeekend, startsAt: context.startsAt, worn: context.worn,
            turn: context.turn
        )
    }

    /// A Health activity already done, planned again with the same
    /// evidence: priced by `ActivityScoring.score` at the plan day's version,
    /// exactly as a recorded one would be. A heart-rate score can only reuse
    /// its own recorded figure (the samples never leave the phone), so it
    /// carries `.heartRateEffortRepeated`. Evidence the scorer refuses, or a
    /// version with no activity rules, is "not estimated" with its reason; one
    /// planned with neither a distance nor a time says that.
    public static func plannedSession(activity evidence: ActivityEvidence, title: String,
                                      context: Context) -> XPForecast.PlannedSession {
        var assumptions: [XPForecast.Assumption] = [context.energyAssumption]
        var activities: [XPForecast.PlannedActivity] = []
        var notEstimated: [XPForecast.NotEstimated] = []
        let score = context.version.activity == nil ? nil : try? ActivityScoring.score(evidence, version: context.version)
        if let score, score.baseXP > 0, !score.skillShares.isEmpty {
            activities.append(.init(key: "a0", title: title, baseXPBySkill: score.skillShares, activity: evidence.activity))
            if score.method == .heartRateFallback { assumptions.append(.heartRateEffortRepeated) }
            if evidence.activity.isFlexibility { assumptions.append(.flexibilityFirstOfDay) }
        } else {
            let explanation = score?.explanation
            let reason = explanation == .noEvidenceRecorded ? noTarget : (explanation ?? .noEvidenceRecorded).message
            notEstimated.append(.init(exerciseTitle: title, reason: reason, sourceExerciseIndex: 0))
        }
        return XPForecast.PlannedSession(
            id: context.sessionID, title: title, plannedAt: context.plannedAt, scoringVersion: context.version.id,
            exercises: [], bodyMassKilograms: context.bodyMassKilograms ?? unusedBodyMass, activities: activities,
            energyMultiplier: context.energyMultiplier,
            coverage: .init(exerciseCount: 1, estimatedExerciseCount: activities.isEmpty ? 0 : 1, notEstimated: notEstimated),
            assumptions: assumptions, bonusWeekend: context.bonusWeekend, startsAt: context.startsAt, worn: context.worn, turn: context.turn)
    }

    /// One entry per exercise and reason instead of one per set, so a
    /// four-set lift with no weight is a single line. An entry that covers
    /// every set of its exercise counts as the whole exercise (no set index).
    private static func grouped(_ entries: [XPForecast.NotEstimated], plannedSetCounts: [Int]) -> [XPForecast.NotEstimated] {
        struct Key: Hashable { let exercise: Int; let reason: String }
        var order: [Key] = []
        var firstEntry: [Key: XPForecast.NotEstimated] = [:]
        var setsByKey: [Key: [Int]] = [:]
        var result: [XPForecast.NotEstimated] = []
        for entry in entries {
            guard let exercise = entry.sourceExerciseIndex, let set = entry.sourceSetIndex else {
                result.append(.init(exerciseTitle: entry.exerciseTitle, reason: entry.kind?.shortLine ?? entry.reason,
                                    sourceExerciseIndex: entry.sourceExerciseIndex, kind: entry.kind))
                continue
            }
            let key = Key(exercise: exercise, reason: entry.reason)
            if firstEntry[key] == nil {
                order.append(key)
                firstEntry[key] = entry
            }
            setsByKey[key, default: []].append(set)
        }
        for key in order {
            guard let first = firstEntry[key] else { continue }
            let sets = Set(setsByKey[key] ?? []).sorted()
            let whole = plannedSetCounts.indices.contains(key.exercise) && sets.count >= plannedSetCounts[key.exercise]
            result.append(.init(exerciseTitle: first.exerciseTitle, reason: first.kind?.shortLine ?? first.reason,
                                sourceExerciseIndex: key.exercise, sourceSetIndex: whole ? nil : sets.first,
                                kind: first.kind, setIndices: sets))
        }
        return result
    }

    /// The reason a lift is not estimated for a player without a weight.
    public static let noBodyMass = "Needs your body weight first"
    /// A session must carry a weight. This one weighs nothing up: a session
    /// planned without the player's own has no lifts in it.
    private static let unusedBodyMass = 1.0

    /// The reason an exercise with no planned sets is not estimated.
    public static let noSetsPlanned = XPForecast.NotEstimated.Kind.noSetsPlanned.shortLine

    /// The reason a run or a swim with no target is not estimated.
    public static let noTarget = "No distance or time set"

    private struct Position: Hashable {
        let exercise: Int
        let set: Int
        init(_ exercise: Int, _ set: Int) { self.exercise = exercise; self.set = set }
    }
}
