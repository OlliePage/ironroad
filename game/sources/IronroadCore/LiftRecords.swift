import Foundation

/// Pure per-lift records and per-workout count lines, folded at read time
/// from the scored trace and the counting-only Hevy history. No I/O, no
/// clock reads: everything here is computed fresh from whatever
/// observations the caller hands in, so a scored workout and an imported
/// history workout are treated identically once they arrive as
/// `LiftObservation` rows. Plan 2026-09-27, decisions D3–D8.
public enum LiftRecords {
    /// `recordHistory` is the stricter word on the older history that new bests
    /// go by. The lifts have their four records only when it is complete.
    public static func skillLifts(
        skill: Skill,
        templates: [LiftTemplate],
        observations: [LiftObservation],
        history: LiftHistoryStatusPayload,
        recordHistory: LiftHistoryStatusPayload? = nil,
        bodyKilograms: Double? = nil,
        epleyRepetitionDivisor: Double = LiftingXP.Constants.default.epleyRepetitionDivisor
    ) -> SkillLiftsPayload {
        let aggregation = LiftAggregation(
            templates: templates,
            observations: observations,
            epleyRepetitionDivisor: epleyRepetitionDivisor,
            bodyKilograms: bodyKilograms
        )
        let lifts = aggregation.payloads(forSkill: skill, includeRecords: recordHistory?.state == .complete)
        // Dictionary iteration order is stable within one process but not
        // between processes, so both buckets must be fully (re-)ordered
        // here rather than trusting whatever order `payloads(forSkill:)`
        // handed back — rule 7: tried lifts by sessions descending then
        // name, then never-tried lifts by name.
        let tried = lifts.filter { $0.sessions > 0 }.sorted { lhs, rhs in
            if lhs.sessions != rhs.sessions { return lhs.sessions > rhs.sessions }
            return (lhs.name, lhs.key) < (rhs.name, rhs.key)
        }
        let neverTried = lifts.filter { $0.sessions == 0 }.sorted { ($0.name, $0.key) < ($1.name, $1.key) }
        let ordered = tried + neverTried
        return SkillLiftsPayload(skill: skill, lifts: ordered, tried: tried.count, total: ordered.count, history: history)
    }

    /// One lift's sessions, newest first, each with its working sets in the
    /// order lifted. Nil when `skill` has no lift keyed `key`. Built from the
    /// same grouping as `skillLifts` for fresh keys. A saved legacy key whose
    /// former group was split retains its original combined session history.
    /// An entry carries the best it set only when `history` is complete, and
    /// never under a split key, whose entries belong to several lifts' records.
    public static func liftSessions(
        skill: Skill,
        key: String,
        templates: [LiftTemplate],
        observations: [LiftObservation],
        history: LiftHistoryStatusPayload? = nil,
        epleyRepetitionDivisor: Double = LiftingXP.Constants.default.epleyRepetitionDivisor
    ) -> LiftSessionsPayload? {
        if CanonicalLiftMovements.isSplitLegacyKey(key) {
            // Reconstruct the previous projection before aggregation, using
            // captured titles so a later rename cannot erase a saved link.
            // The existing fold deduplicates shared workouts and retains set
            // order across variants; merging finished group payloads would not.
            let legacyTemplates = templates.map { template in
                let captured = template.isCustom ? nil : CanonicalLiftMovements.entry(for: template.id)
                return LiftTemplate(id: template.id, title: captured?.capturedTitle ?? template.title,
                                    type: template.type, skill: template.skill, isCustom: template.isCustom)
            }
            return LiftAggregation(templates: legacyTemplates, observations: observations,
                epleyRepetitionDivisor: LiftingXP.Constants.default.epleyRepetitionDivisor,
                useCanonicalMovements: false).sessionsPayload(skill: skill, key: key, includeNewBests: false)
        }
        let aggregation = LiftAggregation(
            templates: templates,
            observations: observations,
            epleyRepetitionDivisor: epleyRepetitionDivisor
        )
        return aggregation.sessionsPayload(skill: skill, key: key, includeNewBests: history?.state == .complete)
    }

    /// A current, complete observation history is required before claiming a best.
    public static func newBests(
        templates: [LiftTemplate], observations: [LiftObservation], history: LiftHistoryStatusPayload,
        epleyRepetitionDivisor: Double = LiftingXP.Constants.default.epleyRepetitionDivisor
    ) -> [String: [WorkoutNewBestPayload]] {
        guard history.state == .complete else { return [:] }
        return LiftAggregation(templates: templates, observations: observations,
            epleyRepetitionDivisor: epleyRepetitionDivisor).newBests()
    }

    /// What a set of each exercise has to beat, by template ID. Every version of
    /// a movement has the same marks, one never done included. Empty until the
    /// history is complete, and no marks for a movement never done. Without
    /// `bodyKilograms`, the player's weight now, a lift done with the body has none.
    public static func marks(
        templateIDs: Set<String>, templates: [LiftTemplate], observations: [LiftObservation], history: LiftHistoryStatusPayload,
        bodyKilograms: Double? = nil
    ) -> [String: LiftRecordMarks] {
        guard history.state == .complete, !templateIDs.isEmpty else { return [:] }
        return LiftAggregation(templates: templates, observations: observations,
            epleyRepetitionDivisor: LiftingXP.Constants.default.epleyRepetitionDivisor, bodyKilograms: bodyKilograms)
            .marks(templateIDs: templateIDs)
    }

    /// The records of all four kinds each workout set, by workout ID.
    /// `bodyKilograms` is the player's weight at the workout asked about.
    public static func workoutRecords(
        templates: [LiftTemplate], observations: [LiftObservation], history: LiftHistoryStatusPayload, bodyKilograms: Double? = nil
    ) -> [String: [WorkoutRecordPayload]] {
        guard history.state == .complete else { return [:] }
        return LiftAggregation(templates: templates, observations: observations,
            epleyRepetitionDivisor: LiftingXP.Constants.default.epleyRepetitionDivisor, bodyKilograms: bodyKilograms).workoutRecords()
    }

    /// Nil when `workoutID` has no observations at all.
    public static func workoutCounts(
        workoutID: String,
        templates: [LiftTemplate],
        observations: [LiftObservation],
        history: LiftHistoryStatusPayload? = nil,
        epleyRepetitionDivisor: Double = LiftingXP.Constants.default.epleyRepetitionDivisor
    ) -> WorkoutLiftCountsPayload? {
        guard observations.contains(where: { $0.workoutID == workoutID }) else { return nil }
        let aggregation = LiftAggregation(
            templates: templates,
            observations: observations,
            epleyRepetitionDivisor: epleyRepetitionDivisor
        )
        return WorkoutLiftCountsPayload(workoutID: workoutID, lines: aggregation.countLines(forWorkout: workoutID, includeNewBests: history?.state == .complete))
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
        let newBest: WorkoutNewBestPayload?
    }

    struct Lift {
        let key: String
        let skill: Skill
        let name: String
        let variants: [Variant]
        let legacyKeys: Set<String>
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
    /// Sets that can be measured against each other: every version of a movement,
    /// but those done with the body, weight added or helped, apart from the rest.
    struct RecordGroup: Hashable {
        let liftKey: String
        let isWithBody: Bool
    }
    /// The group of every exercise that can hold a record, and that group's sets.
    private let recordGroups: [String: RecordGroup]
    private let recordSets: [RecordGroup: [(observation: LiftObservation, set: LiftRecordSet)]]
    private let bodyKilograms: Double?

    init(templates: [LiftTemplate], observations: [LiftObservation], epleyRepetitionDivisor: Double,
         bodyKilograms: Double? = nil, useCanonicalMovements: Bool = true) {
        struct Mapped {
            let liftKey: String
            let skill: Skill
            let mark: String?
            let name: String
            let templateType: String?
            let publicKey: String
            let isCanonical: Bool
        }

        struct OrderedSet {
            let exerciseIndex: Int
            let setIndex: Int
            let payload: LiftSessionSetPayload
        }

        var mapping: [String: Mapped] = [:]
        var templatesByLift: [String: [LiftTemplate]] = [:]

        // Alias matching is only a compatibility bridge for the title-based
        // fallback. Captured built-ins always use their ID, even when renamed.
        // Keep custom same-title records with the group they counted beside
        // before this catalogue, provided that old title names only one group.
        var canonicalByAlias: [String: Set<String>] = [:]
        var canonicalMovements: [String: LiftMovement] = [:]
        for template in templates where useCanonicalMovements && !template.isCustom {
            guard let skill = template.skill, Skill.lifting.contains(skill),
                  let entry = CanonicalLiftMovements.entry(for: template.id) else { continue }
            let liftKey = "canonical|\(skill.rawValue)|\(entry.movement.key)"
            canonicalMovements[liftKey] = entry.movement
            canonicalByAlias["\(skill.rawValue)|\(entry.legacyKey)", default: []].insert(liftKey)
        }
        var aliasesByLift: [String: Set<String>] = [:]
        for template in templates {
            guard let skill = template.skill, Skill.lifting.contains(skill) else { continue }
            let fallback = LiftMovement.parse(title: template.title, templateType: template.type)
            let entry = !useCanonicalMovements || template.isCustom ? nil : CanonicalLiftMovements.entry(for: template.id)
            var movement = entry?.movement ?? fallback
            var isCanonical = entry != nil
            if entry == nil, let candidates = canonicalByAlias["\(skill.rawValue)|\(fallback.key)"],
               candidates.count == 1, let candidate = candidates.first,
               let canonical = canonicalMovements[candidate] {
                movement = LiftMovement(name: canonical.name, key: canonical.key, mark: fallback.mark)
                isCanonical = true
            }
            let identityKind = isCanonical ? "canonical" : "fallback"
            let liftKey = "\(identityKind)|\(skill.rawValue)|\(movement.key)"
            mapping[template.id] = Mapped(
                liftKey: liftKey, skill: skill, mark: movement.mark, name: movement.name,
                templateType: template.type,
                publicKey: isCanonical ? CanonicalLiftMovements.publicKey(forMovementID: movement.key) : movement.key,
                isCanonical: isCanonical
            )
            aliasesByLift[liftKey, default: []].insert(fallback.key)
            if let entry { aliasesByLift[liftKey, default: []].insert(entry.legacyKey) }
            templatesByLift[liftKey, default: []].append(template)
        }

        // Canonical and fallback identities are separate even when their
        // strings coincide. Allocate wire keys independently of template ID
        // order, preserving old title links where possible and never letting
        // a fresh fallback row enter the split-legacy projection by accident.
        var mappedByLift: [String: Mapped] = [:]
        for mapped in mapping.values { mappedByLift[mapped.liftKey] = mapped }
        var aliasOwners: [String: Set<String>] = [:]
        for (liftKey, aliases) in aliasesByLift {
            guard let mapped = mappedByLift[liftKey] else { continue }
            for alias in aliases {
                aliasOwners["\(mapped.skill.rawValue)|\(alias)", default: []].insert(liftKey)
            }
        }
        var publicKeysByLift: [String: String] = [:]
        var usedPublicKeys = Set<String>()
        for liftKey in mappedByLift.keys.sorted() where mappedByLift[liftKey]!.isCanonical {
            let mapped = mappedByLift[liftKey]!
            var key = mapped.publicKey
            // A custom title may itself equal a canonical slug or a reserved
            // prefix. Do not shadow its pre-existing saved title link either.
            while !(aliasOwners["\(mapped.skill.rawValue)|\(key)"] ?? []).subtracting([liftKey]).isEmpty
                    || usedPublicKeys.contains("\(mapped.skill.rawValue)|\(key)") {
                key = "movement:\(key)"
            }
            publicKeysByLift[liftKey] = key
            usedPublicKeys.insert("\(mapped.skill.rawValue)|\(key)")
        }
        for liftKey in mappedByLift.keys.sorted() where !mappedByLift[liftKey]!.isCanonical {
            let mapped = mappedByLift[liftKey]!
            var key = mapped.publicKey
            if useCanonicalMovements && (CanonicalLiftMovements.isSplitLegacyKey(key)
                    || usedPublicKeys.contains("\(mapped.skill.rawValue)|\(key)")) {
                repeat { key = "fallback:\(key)" }
                while usedPublicKeys.contains("\(mapped.skill.rawValue)|\(key)")
                    || aliasOwners["\(mapped.skill.rawValue)|\(key)"] != nil
                    || CanonicalLiftMovements.isSplitLegacyKey(key)
            }
            publicKeysByLift[liftKey] = key
            usedPublicKeys.insert("\(mapped.skill.rawValue)|\(key)")
        }

        // Seed never-tried lifts too; an explicit public key survives title
        // edits and does not depend on which equipment variant sorts first.
        for (liftKey, liftTemplates) in templatesByLift {
            let orderedTemplates = liftTemplates.sorted { $0.id < $1.id }
            guard let first = orderedTemplates.first, let mapped = mapping[first.id] else { continue }
            let variants = orderedTemplates.compactMap { template -> Variant? in
                guard let templateMapping = mapping[template.id] else { return nil }
                return Variant(templateID: template.id, title: template.title, mark: templateMapping.mark)
            }
            lifts[liftKey] = Lift(key: publicKeysByLift[liftKey] ?? mapped.publicKey, skill: mapped.skill, name: mapped.name,
                                  variants: variants, legacyKeys: aliasesByLift[liftKey] ?? [])
        }

        struct WorkoutAccumulator {
            var endedAt: Date
            var workingSetCount = 0
            var workingRepsSum: Double = 0
            var sets: [OrderedSet] = []
            var best: WorkoutNewBestPayload?
        }
        var perLiftWorkout: [String: [String: WorkoutAccumulator]] = [:]
        var variantWorkingWorkouts: [String: Set<String>] = [:]
        var exerciseIndexByLiftWorkout: [String: [String: Int]] = [:]
        var recordSets: [RecordGroup: [(observation: LiftObservation, set: LiftRecordSet)]] = [:]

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

            if let group = Self.recordGroup(mapped.liftKey, type: mapped.templateType) {
                recordSets[group, default: []].append((observation, LiftRecordSet(
                    type: observation.setType, weightKilograms: observation.weightKilograms, repetitions: observation.repetitions,
                    load: LiftLoadKind(templateType: mapped.templateType))))
            }
            if mapped.templateType == Self.recordType,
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
                    let rounded = (e1rm * 10).rounded() / 10
                    if rounded.isFinite, rounded > 0 {
                        let candidate = WorkoutNewBestPayload(key: lifts[mapped.liftKey]!.key,
                            name: mapped.name, skill: mapped.skill, templateID: templateID,
                            exerciseIndex: observation.exerciseIndex, setIndex: observation.setIndex,
                            weightKilograms: weight, repetitions: reps,
                            previousEstimatedOneRepMaxKilograms: 0, estimatedOneRepMaxKilograms: rounded,
                            exerciseTitle: observation.exerciseTitle)
                        let existing = perLiftWorkout[mapped.liftKey]?[observation.workoutID]?.best
                        if existing == nil || candidate.estimatedOneRepMaxKilograms > existing!.estimatedOneRepMaxKilograms
                            || (candidate.estimatedOneRepMaxKilograms == existing!.estimatedOneRepMaxKilograms
                                && (candidate.exerciseIndex, candidate.setIndex, candidate.templateID) < (existing!.exerciseIndex, existing!.setIndex, existing!.templateID)) {
                            perLiftWorkout[mapped.liftKey]?[observation.workoutID]?.best = candidate
                        }
                    }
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
            var previousMaximum: Double?
            var timestampMaximum: Double?
            var currentTimestamp: Date?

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

                if currentTimestamp != entry.accumulator.endedAt {
                    if let maximum = timestampMaximum { previousMaximum = max(previousMaximum ?? maximum, maximum) }
                    currentTimestamp = entry.accumulator.endedAt
                    timestampMaximum = nil
                }
                var newBest: WorkoutNewBestPayload?
                if var candidate = entry.accumulator.best {
                    let estimate = candidate.estimatedOneRepMaxKilograms
                    if let previousMaximum, estimate > previousMaximum {
                        candidate.previousEstimatedOneRepMaxKilograms = previousMaximum
                        newBest = candidate
                    }
                    timestampMaximum = max(timestampMaximum ?? estimate, estimate)
                }
                sessions.append(Session(
                    workoutID: entry.workoutID,
                    endedAt: entry.accumulator.endedAt,
                    cumulativeSessions: cumulativeSessions,
                    cumulativeRepetitions: repetitionsAfter,
                    sets: entry.accumulator.sets
                        .sorted { ($0.exerciseIndex, $0.setIndex) < ($1.exerciseIndex, $1.setIndex) }
                        .map(\.payload),
                    milestones: milestones, newBest: newBest
                ))
            }

            lifts[liftKey]?.sessions = sessions
            lifts[liftKey]?.workingSets = workingSetsTotal
        }

        self.variantWorkingWorkouts = variantWorkingWorkouts
        self.exerciseIndexByLiftWorkout = exerciseIndexByLiftWorkout
        self.recordSets = recordSets
        self.bodyKilograms = bodyKilograms
        recordGroups = mapping.compactMapValues { Self.recordGroup($0.liftKey, type: $0.templateType) }
    }

    /// The one Hevy type whose weight is all that is lifted.
    private static let recordType = "weight_reps"

    /// Nil for a type with no weight in it.
    private static func recordGroup(_ liftKey: String, type: String?) -> RecordGroup? {
        let isWithBody = LiftLoadKind(templateType: type) != .load
        return isWithBody || type == recordType ? RecordGroup(liftKey: liftKey, isWithBody: isWithBody) : nil
    }

    /// The body a group's sets are worked out with, which plain weights are
    /// without. Nil when it takes one and nobody knows it.
    private func body(of group: RecordGroup) -> Double?? {
        guard group.isWithBody else { return .some(nil) }
        guard let bodyKilograms else { return nil }
        return .some(bodyKilograms)
    }

    func marks(templateIDs: Set<String>) -> [String: LiftRecordMarks] {
        var marks: [String: LiftRecordMarks] = [:]
        for (group, ids) in Dictionary(grouping: templateIDs.filter { recordGroups[$0] != nil }, by: { recordGroups[$0]! }) {
            guard let lift = lifts[group.liftKey], let body = body(of: group),
                  let own = LiftRecordMarks(group: "\(lift.skill.rawValue)|\(lift.key)" + (group.isWithBody ? "|body" : ""),
                                            sets: (recordSets[group] ?? []).map(\.set), bodyKilograms: body) else { continue }
            for id in ids { marks[id] = own }
        }
        return marks
    }

    /// Each workout against all that ended before it, so two that ended together
    /// are not measured against each other. A kind once for each lift: its best
    /// set, and for the most repetitions the heaviest weight that beat its mark.
    func workoutRecords() -> [String: [WorkoutRecordPayload]] {
        var records: [String: [WorkoutRecordPayload]] = [:]
        for (group, sets) in recordSets {
            guard let lift = lifts[group.liftKey], let body = body(of: group) else { continue }
            var marks: LiftRecordMarks?
            for (_, together) in Dictionary(grouping: sets, by: \.observation.endedAt).sorted(by: { $0.key < $1.key }) {
                if var held = marks {
                    for (workoutID, own) in Dictionary(grouping: together, by: \.observation.workoutID) {
                        records[workoutID, default: []] += Self.records(of: own, against: held, in: lift)
                    }
                    for own in together { held.take(own.set) }
                    marks = held
                } else {
                    marks = LiftRecordMarks(group: group.liftKey, sets: together.map(\.set), bodyKilograms: body)
                }
            }
        }
        let order = Dictionary(uniqueKeysWithValues: LiftRecordKind.allCases.enumerated().map { ($0.element.rawValue, $0.offset) })
        return records.filter { !$0.value.isEmpty }.mapValues {
            $0.sorted { ($0.exerciseIndex, $0.key, order[$0.kind] ?? 0) < ($1.exerciseIndex, $1.key, order[$1.kind] ?? 0) }
        }
    }

    private static func records(of sets: [(observation: LiftObservation, set: LiftRecordSet)], against marks: LiftRecordMarks,
                                in lift: Lift) -> [WorkoutRecordPayload] {
        best(of: sets, against: marks).compactMap { observation, hit in
            guard let templateID = observation.templateID else { return nil }
            return WorkoutRecordPayload(
                kind: hit.kind.rawValue, key: lift.key, name: lift.name, skill: lift.skill, templateID: templateID,
                exerciseIndex: observation.exerciseIndex, setIndex: observation.setIndex, weightKilograms: abs(hit.weightKilograms),
                repetitions: hit.repetitions, figure: hit.figure, previousFigure: hit.previous, load: hit.load)
        }
    }

    private static func best(of sets: [(observation: LiftObservation, set: LiftRecordSet)], against marks: LiftRecordMarks)
        -> [(observation: LiftObservation, hit: LiftRecordHit)] {
        let hits = sets.sorted { ($0.observation.exerciseIndex, $0.observation.setIndex) < ($1.observation.exerciseIndex, $1.observation.setIndex) }
            .flatMap { own in LiftRecordRules.hits(own.set, against: marks).map { (observation: own.observation, hit: $0) } }
        return LiftRecordKind.allCases.compactMap { kind in
            var best: (observation: LiftObservation, hit: LiftRecordHit)?
            for next in hits where next.hit.kind == kind {
                // The first of equals stands.
                guard let held = best?.hit else { best = next; continue }
                let isBetter = kind == .mostReps ? (next.hit.weightKilograms, next.hit.figure) > (held.weightKilograms, held.figure)
                    : next.hit.figure > held.figure
                if isBetter { best = next }
            }
            return best
        }
    }

    /// The records a lift has now, each from the workout that first reached it.
    /// The most repetitions are the newest such record: every weight has its own.
    /// A lift done both ways shows those of its plain weights, once it has any.
    private func standingRecords(_ liftKey: String) -> [LiftStandingRecordPayload]? {
        let both = [false, true].compactMap { standingRecords(RecordGroup(liftKey: liftKey, isWithBody: $0)) }
        return both.first { !$0.isEmpty } ?? both.first
    }

    private func standingRecords(_ group: RecordGroup) -> [LiftStandingRecordPayload]? {
        guard let sets = recordSets[group], let body = body(of: group) else { return nil }
        var marks = LiftRecordMarks(beforeTheFirst: group.liftKey, bodyKilograms: body)
        var standing: [LiftRecordKind: LiftStandingRecordPayload] = [:], times = 0
        for (endedAt, together) in Dictionary(grouping: sets, by: \.observation.endedAt).sorted(by: { $0.key < $1.key }) {
            let before = marks
            for own in together { marks.take(own.set) }
            for (observation, hit) in Self.best(of: together, against: before) {
                standing[hit.kind] = LiftStandingRecordPayload(
                    kind: hit.kind.rawValue, figure: hit.figure, weightKilograms: abs(hit.weightKilograms), repetitions: hit.repetitions,
                    reachedAt: endedAt, workoutID: observation.workoutID, previousFigure: times == 0 ? nil : hit.previous, load: hit.load)
            }
            if together.contains(where: { $0.set.canHoldRecord(body: body) }) { times += 1 }
        }
        guard times > 0 else { return nil }
        return times == 1 ? [] : LiftRecordKind.allCases.compactMap { standing[$0] }
    }

    func payloads(forSkill skill: Skill, includeRecords: Bool) -> [LiftRecordPayload] {
        lifts.filter { $0.value.skill == skill }.map { payload(for: $0.value, records: includeRecords ? standingRecords($0.key) : nil) }
    }

    func sessionsPayload(skill: Skill, key: String, includeNewBests: Bool) -> LiftSessionsPayload? {
        let candidates = lifts.values.filter { $0.skill == skill }
        let exact = candidates.first { $0.key == key }
        let aliases = candidates.filter { $0.legacyKeys.contains(key) }
        guard let lift = exact ?? (aliases.count == 1 ? aliases.first : nil) else { return nil }
        return LiftSessionsPayload(
            skill: skill,
            // Installed clients validate the echoed key against their saved
            // record. Fresh lists advertise the canonical key above.
            key: key,
            name: lift.name,
            sessions: lift.sessions.reversed().map { session in
                LiftSessionPayload(workoutID: session.workoutID, endedAt: session.endedAt, sets: session.sets,
                                   newBest: includeNewBests ? session.newBest : nil)
            }
        )
    }

    func countLines(forWorkout workoutID: String, includeNewBests: Bool) -> [WorkoutLiftCountLinePayload] {
        var candidates: [(exerciseIndex: Int, line: WorkoutLiftCountLinePayload)] = []
        for (liftKey, lift) in lifts {
            guard let session = lift.sessions.first(where: { $0.workoutID == workoutID }) else { continue }
            let exerciseIndex = exerciseIndexByLiftWorkout[liftKey]?[workoutID] ?? Int.max
            candidates.append((exerciseIndex, WorkoutLiftCountLinePayload(
                key: lift.key,
                name: lift.name,
                sessions: session.cumulativeSessions,
                repetitions: session.cumulativeRepetitions,
                milestones: session.milestones, newBest: includeNewBests ? session.newBest : nil
            )))
        }
        return candidates.sorted {
            ($0.exerciseIndex, $0.line.key) < ($1.exerciseIndex, $1.line.key)
        }.map(\.line)
    }

    func newBests() -> [String: [WorkoutNewBestPayload]] {
        var result: [String: [WorkoutNewBestPayload]] = [:]
        for lift in lifts.values {
            for session in lift.sessions {
                if let best = session.newBest { result[session.workoutID, default: []].append(best) }
            }
        }
        return result.mapValues { $0.sorted { ($0.exerciseIndex, $0.key) < ($1.exerciseIndex, $1.key) } }
    }

    private func payload(for lift: Lift, records: [LiftStandingRecordPayload]?) -> LiftRecordPayload {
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
            nextMilestone: sessionsTotal > 0 ? nextMilestone(sessions: sessionsTotal, repetitions: repetitionsTotal) : nil,
            standingRecords: records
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
