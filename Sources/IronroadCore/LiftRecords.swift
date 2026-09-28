import Foundation

/// Pure per-lift records and per-workout count lines, folded at read time
/// from the scored trace and the counting-only Hevy history. No I/O, no
/// clock reads: everything here is computed fresh from whatever
/// observations the caller hands in, so a scored workout and an imported
/// history workout are treated identically once they arrive as
/// `LiftObservation` rows. Plan 2026-09-27, decisions D3–D8.
public enum LiftRecords {
    public static func skillLifts(
        skill: Skill,
        templates: [LiftTemplate],
        observations: [LiftObservation],
        history: LiftHistoryStatusPayload,
        epleyRepetitionDivisor: Double = LiftingXP.Constants.default.epleyRepetitionDivisor
    ) -> SkillLiftsPayload {
        let aggregation = LiftAggregation(
            templates: templates,
            observations: observations,
            epleyRepetitionDivisor: epleyRepetitionDivisor
        )
        let lifts = aggregation.payloads(forSkill: skill)
        // Dictionary iteration order is stable within one process but not
        // between processes, so both buckets must be fully (re-)ordered
        // here rather than trusting whatever order `payloads(forSkill:)`
        // handed back — rule 7: tried lifts by sessions descending then
        // name, then never-tried lifts by name.
        let tried = lifts.filter { $0.sessions > 0 }.sorted { lhs, rhs in
            if lhs.sessions != rhs.sessions { return lhs.sessions > rhs.sessions }
            return lhs.name < rhs.name
        }
        let neverTried = lifts.filter { $0.sessions == 0 }.sorted { $0.name < $1.name }
        let ordered = tried + neverTried
        return SkillLiftsPayload(skill: skill, lifts: ordered, tried: tried.count, total: ordered.count, history: history)
    }

    /// One lift's sessions, newest first, each with its working sets in the
    /// order lifted. Nil when `skill` has no lift keyed `key`. Built from the
    /// same grouping as `skillLifts`, so the history always holds exactly
    /// the sessions the lift's count says it does.
    public static func liftSessions(
        skill: Skill,
        key: String,
        templates: [LiftTemplate],
        observations: [LiftObservation]
    ) -> LiftSessionsPayload? {
        let aggregation = LiftAggregation(
            templates: templates,
            observations: observations,
            epleyRepetitionDivisor: LiftingXP.Constants.default.epleyRepetitionDivisor
        )
        return aggregation.sessionsPayload(skill: skill, key: key)
    }

    /// Nil when `workoutID` has no observations at all.
    public static func workoutCounts(
        workoutID: String,
        templates: [LiftTemplate],
        observations: [LiftObservation]
    ) -> WorkoutLiftCountsPayload? {
        guard observations.contains(where: { $0.workoutID == workoutID }) else { return nil }
        let aggregation = LiftAggregation(
            templates: templates,
            observations: observations,
            epleyRepetitionDivisor: LiftingXP.Constants.default.epleyRepetitionDivisor
        )
        return WorkoutLiftCountsPayload(workoutID: workoutID, lines: aggregation.countLines(forWorkout: workoutID))
    }
}

/// A safe `Int` from a repetitions accumulator that cannot trap: a
/// negative or non-finite value clamps to zero, and anything absurdly
/// large clamps to a bound comfortably below what `LiftMilestones`' own
/// arithmetic (which multiplies by a step) can still represent without
/// overflowing (review fix ahead of merge, 27 Sep 2026). Defence in depth
/// alongside the import-time bounds `HistoricalWorkout.init(_:)` enforces —
/// nothing here can otherwise prove a stored total stays representable,
/// since this same accumulator also folds in the scored trace.
private func saturatingRepetitions(_ value: Double) -> Int {
    let bound = 1_000_000_000.0
    guard value.isFinite, value > 0 else { return 0 }
    return value >= bound ? Int(bound) : Int(value)
}

/// Groups valid observations into lifts (decisions D3/D4), walks each
/// lift's sessions in `(endedAt, workoutID)` order to stamp milestones
/// (rule 5) and answers both read paths from the same grouping, so a
/// workout's count line and the lift's lifetime total can never disagree.
private struct LiftAggregation {
    struct Variant {
        let templateID: String
        let title: String
        let mark: String?
    }

    struct Session {
        let workoutID: String
        let endedAt: Date
        let cumulativeSessions: Int
        let cumulativeRepetitions: Int
        let sets: [LiftSessionSetPayload]
        /// Milestones crossed exactly by this session, in no particular
        /// internal order (both callers only care about the set).
        let milestones: [LiftMilestonePayload]
    }

    struct Lift {
        let key: String
        let skill: Skill
        let name: String
        let variants: [Variant]
        var sessions: [Session] = []
        var workingSets = 0
        var bestEstimatedOneRepMaxKilograms: Double?
        var lifetimeVolumeKilograms: Double = 0
    }

    private var lifts: [String: Lift] = [:]
    /// Distinct workout IDs with a working set of that specific template,
    /// for each variant's own count (rule 7's "variants ordered by
    /// sessions descending").
    private let variantWorkingWorkouts: [String: Set<String>]
    /// The smallest exercise index any observation of that lift occupied
    /// in that workout, for ordering a workout's count lines.
    private let exerciseIndexByLiftWorkout: [String: [String: Int]]

    init(templates: [LiftTemplate], observations: [LiftObservation], epleyRepetitionDivisor: Double) {
        struct Mapped {
            let liftKey: String
            let skill: Skill
            let mark: String?
            let name: String
            let templateType: String?
        }

        struct OrderedSet {
            let exerciseIndex: Int
            let setIndex: Int
            let payload: LiftSessionSetPayload
        }

        var mapping: [String: Mapped] = [:]
        var templatesByLift: [String: [LiftTemplate]] = [:]

        for template in templates {
            guard let skill = template.skill, Skill.lifting.contains(skill) else { continue }
            let movement = LiftMovement.parse(title: template.title, templateType: template.type)
            let liftKey = "\(skill.rawValue)|\(movement.key)"
            mapping[template.id] = Mapped(
                liftKey: liftKey, skill: skill, mark: movement.mark, name: movement.name, templateType: template.type
            )
            templatesByLift[liftKey, default: []].append(template)
        }

        // Seed every lift with at least one template of the skill, so
        // never-tried lifts are still listed (rule 7).
        for (liftKey, liftTemplates) in templatesByLift {
            let orderedTemplates = liftTemplates.sorted { $0.id < $1.id }
            guard let first = orderedTemplates.first, let mapped = mapping[first.id] else { continue }
            let variants = orderedTemplates.compactMap { template -> Variant? in
                guard let templateMapping = mapping[template.id] else { return nil }
                return Variant(templateID: template.id, title: template.title, mark: templateMapping.mark)
            }
            lifts[liftKey] = Lift(key: mapped.name.lowercased(), skill: mapped.skill, name: mapped.name, variants: variants)
        }

        struct WorkoutAccumulator {
            var endedAt: Date
            var workingSetCount = 0
            var workingRepsSum: Double = 0
            var sets: [OrderedSet] = []
        }
        var perLiftWorkout: [String: [String: WorkoutAccumulator]] = [:]
        var variantWorkingWorkouts: [String: Set<String>] = [:]
        var exerciseIndexByLiftWorkout: [String: [String: Int]] = [:]

        for observation in observations {
            guard let templateID = observation.templateID, let mapped = mapping[templateID] else { continue }

            var indexMap = exerciseIndexByLiftWorkout[mapped.liftKey] ?? [:]
            indexMap[observation.workoutID] = min(indexMap[observation.workoutID] ?? Int.max, observation.exerciseIndex)
            exerciseIndexByLiftWorkout[mapped.liftKey] = indexMap

            guard observation.setType != "warmup" else { continue }

            var workoutMap = perLiftWorkout[mapped.liftKey] ?? [:]
            var accumulator = workoutMap[observation.workoutID] ?? WorkoutAccumulator(endedAt: observation.endedAt)
            accumulator.endedAt = observation.endedAt
            accumulator.workingSetCount += 1
            accumulator.workingRepsSum += max(0, observation.repetitions ?? 0)
            accumulator.sets.append(OrderedSet(
                exerciseIndex: observation.exerciseIndex,
                setIndex: observation.setIndex,
                payload: LiftSessionSetPayload(
                    mark: mapped.mark,
                    loadKind: LiftLoadKind(templateType: mapped.templateType),
                    weightKilograms: observation.weightKilograms,
                    repetitions: observation.repetitions
                )
            ))
            workoutMap[observation.workoutID] = accumulator
            perLiftWorkout[mapped.liftKey] = workoutMap

            variantWorkingWorkouts[templateID, default: []].insert(observation.workoutID)

            if mapped.templateType == "weight_reps",
               let weight = observation.weightKilograms, weight > 0,
               let reps = observation.repetitions, reps > 0 {
                // Epley estimates the load a single further rep implies;
                // at reps == 1 there is no such rep, so the true one-rep
                // max is simply the weight moved (review fix ahead of
                // merge, 27 Sep 2026) — Epley's own formula agrees only by
                // coincidence when the divisor happens to make the second
                // term vanish, which it generally does not.
                let e1rm = reps == 1 ? weight : weight * (1 + reps / epleyRepetitionDivisor)
                if e1rm.isFinite {
                    let current = lifts[mapped.liftKey]?.bestEstimatedOneRepMaxKilograms
                    if current == nil || e1rm > current! {
                        lifts[mapped.liftKey]?.bestEstimatedOneRepMaxKilograms = e1rm
                    }
                }
                let volume = weight * reps
                if volume.isFinite {
                    lifts[mapped.liftKey]?.lifetimeVolumeKilograms += volume
                }
            }
        }

        for (liftKey, workoutMap) in perLiftWorkout {
            let ordered = workoutMap
                .map { (workoutID: $0.key, accumulator: $0.value) }
                .sorted { lhs, rhs in
                    if lhs.accumulator.endedAt != rhs.accumulator.endedAt {
                        return lhs.accumulator.endedAt < rhs.accumulator.endedAt
                    }
                    return lhs.workoutID < rhs.workoutID
                }

            var cumulativeSessions = 0
            var cumulativeRepetitions = 0.0
            var sessions: [Session] = []
            var workingSetsTotal = 0

            for entry in ordered {
                let sessionsBefore = cumulativeSessions
                let repetitionsBefore = saturatingRepetitions(cumulativeRepetitions)
                cumulativeSessions += 1
                cumulativeRepetitions += entry.accumulator.workingRepsSum
                workingSetsTotal += entry.accumulator.workingSetCount
                let repetitionsAfter = saturatingRepetitions(cumulativeRepetitions)

                var milestones: [LiftMilestonePayload] = []
                for threshold in LiftMilestones.crossed(.sessions, from: sessionsBefore, to: cumulativeSessions) {
                    milestones.append(LiftMilestonePayload(
                        unit: .sessions, threshold: threshold, reachedAt: entry.accumulator.endedAt, workoutID: entry.workoutID
                    ))
                }
                for threshold in LiftMilestones.crossed(.repetitions, from: repetitionsBefore, to: repetitionsAfter) {
                    milestones.append(LiftMilestonePayload(
                        unit: .repetitions, threshold: threshold, reachedAt: entry.accumulator.endedAt, workoutID: entry.workoutID
                    ))
                }

                sessions.append(Session(
                    workoutID: entry.workoutID,
                    endedAt: entry.accumulator.endedAt,
                    cumulativeSessions: cumulativeSessions,
                    cumulativeRepetitions: repetitionsAfter,
                    sets: entry.accumulator.sets
                        .sorted { ($0.exerciseIndex, $0.setIndex) < ($1.exerciseIndex, $1.setIndex) }
                        .map(\.payload),
                    milestones: milestones
                ))
            }

            lifts[liftKey]?.sessions = sessions
            lifts[liftKey]?.workingSets = workingSetsTotal
        }

        self.variantWorkingWorkouts = variantWorkingWorkouts
        self.exerciseIndexByLiftWorkout = exerciseIndexByLiftWorkout
    }

    func payloads(forSkill skill: Skill) -> [LiftRecordPayload] {
        lifts.values.filter { $0.skill == skill }.map(payload(for:))
    }

    func sessionsPayload(skill: Skill, key: String) -> LiftSessionsPayload? {
        guard let lift = lifts.values.first(where: { $0.skill == skill && $0.key == key }) else { return nil }
        return LiftSessionsPayload(
            skill: skill,
            key: lift.key,
            name: lift.name,
            sessions: lift.sessions.reversed().map { session in
                LiftSessionPayload(workoutID: session.workoutID, endedAt: session.endedAt, sets: session.sets)
            }
        )
    }

    func countLines(forWorkout workoutID: String) -> [WorkoutLiftCountLinePayload] {
        var candidates: [(exerciseIndex: Int, line: WorkoutLiftCountLinePayload)] = []
        for (liftKey, lift) in lifts {
            guard let session = lift.sessions.first(where: { $0.workoutID == workoutID }) else { continue }
            let exerciseIndex = exerciseIndexByLiftWorkout[liftKey]?[workoutID] ?? Int.max
            candidates.append((exerciseIndex, WorkoutLiftCountLinePayload(
                key: lift.key,
                name: lift.name,
                sessions: session.cumulativeSessions,
                repetitions: session.cumulativeRepetitions,
                milestones: session.milestones
            )))
        }
        return candidates.sorted { $0.exerciseIndex < $1.exerciseIndex }.map(\.line)
    }

    private func payload(for lift: Lift) -> LiftRecordPayload {
        let variants = lift.variants
            .map { variant in
                LiftVariantPayload(
                    templateID: variant.templateID,
                    title: variant.title,
                    mark: variant.mark,
                    sessions: variantWorkingWorkouts[variant.templateID]?.count ?? 0
                )
            }
            .sorted { lhs, rhs in
                if lhs.sessions != rhs.sessions { return lhs.sessions > rhs.sessions }
                return lhs.title < rhs.title
            }

        let sessionsTotal = lift.sessions.last?.cumulativeSessions ?? 0
        let repetitionsTotal = lift.sessions.last?.cumulativeRepetitions ?? 0
        // Newest first: the timeline itself is built oldest-to-newest.
        let milestones = Array(lift.sessions.flatMap(\.milestones).reversed())
        let volume = lift.lifetimeVolumeKilograms.isFinite && lift.lifetimeVolumeKilograms >= 0
            ? lift.lifetimeVolumeKilograms : 0

        return LiftRecordPayload(
            key: lift.key,
            name: lift.name,
            skill: lift.skill,
            variants: variants,
            sessions: sessionsTotal,
            workingSets: lift.workingSets,
            repetitions: repetitionsTotal,
            bestEstimatedOneRepMaxKilograms: lift.bestEstimatedOneRepMaxKilograms,
            lifetimeVolumeKilograms: volume,
            firstLoggedAt: lift.sessions.first?.endedAt,
            milestones: milestones,
            nextMilestone: sessionsTotal > 0 ? nextMilestone(sessions: sessionsTotal, repetitions: repetitionsTotal) : nil
        )
    }

    private func nextMilestone(sessions: Int, repetitions: Int) -> LiftNextMilestonePayload {
        let sessionThreshold = LiftMilestones.next(.sessions, after: sessions)
        let repetitionThreshold = LiftMilestones.next(.repetitions, after: repetitions)
        let sessionProgress = Double(sessions) / Double(sessionThreshold)
        let repetitionProgress = Double(repetitions) / Double(repetitionThreshold)
        if repetitionProgress > sessionProgress {
            return LiftNextMilestonePayload(
                unit: .repetitions, threshold: repetitionThreshold,
                remaining: repetitionThreshold - repetitions, progress: repetitionProgress
            )
        }
        return LiftNextMilestonePayload(
            unit: .sessions, threshold: sessionThreshold,
            remaining: sessionThreshold - sessions, progress: sessionProgress
        )
    }
}
