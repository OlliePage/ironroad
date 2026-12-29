import Foundation

/// The first evidence that satisfied a task, frozen when stored.
public struct DiaryCompletion: Sendable, Equatable {
    public let occurredAt: Date
    /// The workout id or outing id that did it.
    public let evidenceRef: String
    /// What did it, in record-tier words ("Bench Press (Barbell), 100 kg × 5").
    public let summary: String
    /// Every recording this same tick is also true of: `evidenceRef`'s whole
    /// duplicate cluster, always including `evidenceRef` itself. A lift's is
    /// just `[evidenceRef]` (its own workout id); a raw outing's or a
    /// group's includes every copy `DiaryOutings.groups` folded together —
    /// evidence identity is the activity, not the recording (fix round 1,
    /// it-diaries, 2026-09-23). A strike naming any one of them holds once a
    /// duplicate copy arrives or is promoted to survivor, because
    /// `Context.strikingOut(_:)` re-expands the struck ref against today's
    /// groups on every judge pass. It survives the *named* copy itself later
    /// being deleted only because the store (Task 6) writes a strike row for
    /// every id in `linkedRefs` at strike time — this type alone cannot
    /// remember a duplicate once its own evidence is gone: a ref no current
    /// group folds expands to itself only (`Context.cluster(of:)`). A
    /// notice's own memory of the cluster, `DiaryBook.NoticeState
    /// .linkedRefs`, is what survives that deletion independently (fix round
    /// 2, it-diaries, 2026-09-23).
    public let linkedRefs: Set<String>

    public init(occurredAt: Date, evidenceRef: String, summary: String, linkedRefs: Set<String>) {
        self.occurredAt = occurredAt
        self.evidenceRef = evidenceRef
        self.summary = summary
        self.linkedRefs = linkedRefs
    }
}

/// How far an unfinished task has got, where there is a number to show.
public struct DiaryProgress: Sendable, Equatable {
    /// 0 to 1, for a progress bar.
    public let fraction: Double
    public let text: String
    /// For a requirement whose progress counts distinct things (different
    /// lifts, different activity kinds): the record-tier name of each thing
    /// counted so far, in the order it was first seen. A lift names its
    /// whole lift row (`LiftMovement.name`, e.g. "Squat"), not the specific
    /// equipment template that ticked it — owner decision, 28 Sep 2026: two
    /// equipment versions of one lift are one lift, not two. Nil for every
    /// other requirement kind (it-diaries-polish, task 2).
    public let counted: [String]?
    /// `counted`'s own identity keys — for a distinct-lifts count, each
    /// counted lift's `LiftMovement.key`; never serialised to the wire
    /// payload, read only by `DiaryAdvancement` to exclude every template
    /// of an already-counted lift from a counting task's advancing set.
    let countedIdentities: Set<String>?
    /// How much of a running total is done, in the requirement's own unit
    /// (kilograms, repetitions, metres or seconds), and each movement's best
    /// share of a combined total. Never serialised: `DiaryGuides` reads them
    /// to work out what is left, which `fraction` alone would round.
    let achieved: Double?
    let parts: [Double]?
    /// The best set or outing so far and what it lacks, for the task's sheet
    /// (`docs/product/2026-12-28-no-soft-landings.md`). Nil where nothing has
    /// been done, or where `DiaryGuides`' note says what is left.
    let shortfall: String?

    public init(fraction: Double, text: String, counted: [String]? = nil, countedIdentities: Set<String>? = nil,
                achieved: Double? = nil, parts: [Double]? = nil, shortfall: String? = nil) {
        self.shortfall = shortfall
        self.fraction = fraction.isFinite ? min(1, max(0, fraction)) : 0
        self.text = text
        self.counted = counted
        self.countedIdentities = countedIdentities
        self.achieved = achieved
        self.parts = parts
    }
}

public struct DiaryStanding: Sendable, Equatable {
    public let taskID: String
    public let completion: DiaryCompletion?
    public let progress: DiaryProgress?

    public init(taskID: String, completion: DiaryCompletion?, progress: DiaryProgress?) {
        self.taskID = taskID
        self.completion = completion
        self.progress = progress
    }
}

/// Pure and total: evidence in, one standing per task out, in task order.
/// Bad numbers (non-finite, negative) are skipped, never thrown, so one odd
/// set cannot hide every other tick.
public enum DiaryJudge {

    /// `strikes` maps a task id to the evidence refs it ignores: the
    /// workout id for a lift-kind task, the outing id for a single-activity
    /// task, the group id for a total, a window or a streak (each task's own
    /// `DiaryCompletion.evidenceRef`). The judge otherwise reads exactly the
    /// evidence it always has; a task named in `strikes` is the only thing
    /// that changes.
    public static func evaluate(
        _ evidence: DiaryEvidence,
        tasks: [DiaryTask] = DiaryCatalogue.builtIn.tasks,
        strikes: [String: Set<String>] = [:],
        rules: DiaryRules = .default
    ) -> [DiaryStanding] {
        let context = Context(evidence: evidence, rules: rules)
        guard !strikes.isEmpty else { return tasks.map { context.standing(for: $0) } }
        // One struck context per distinct ref set, not per task: several
        // tasks struck on the same evidence — or, commonly, every task with
        // no strike of its own — share one filtered rebuild.
        var struckContexts: [Set<String>: Context] = [:]
        return tasks.map { task in
            guard let refs = strikes[task.id], !refs.isEmpty else { return context.standing(for: task) }
            if let cached = struckContexts[refs] { return cached.standing(for: task) }
            let struckContext = context.strikingOut(refs)
            struckContexts[refs] = struckContext
            return struckContext.standing(for: task)
        }
    }

    /// The strength standards' rule: a configured mass always verifies; a
    /// measured one must be from on or before the lift and no older than
    /// `bodyMassStaleAfterDays`.
    public static func isVerified(_ reading: BodyMassReading, at date: Date, rules: DiaryRules = .default) -> Bool {
        guard reading.kilograms.isFinite, reading.kilograms > 0 else { return false }
        guard reading.source == .measured, let measuredAt = reading.measuredAt else { return true }
        guard measuredAt <= date else { return false }
        return date.timeIntervalSince(measuredAt) / 86_400 <= rules.bodyMassStaleAfterDays
    }
}

extension DiaryJudge {
    /// "Bench Press (Barbell), 100 kg × 5", "Pull Up, 12 repetitions",
    /// "Handstand Hold, 31 seconds".
    static func summary(of set: DiarySetEvidence) -> String {
        let weight = set.weightKilograms.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
        let reps = set.repetitions.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
        let seconds = set.durationSeconds.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
        if let weight, let reps { return "\(set.title), \(DiaryFormat.kilograms(weight)) × \(DiaryFormat.count(reps))" }
        if let reps { return "\(set.title), \(DiaryFormat.repetitions(reps))" }
        if let seconds { return "\(set.title), \(DiaryFormat.seconds(seconds))" }
        return set.title
    }

    /// "Run 5.02 km in 24:31", "Yoga for 45 minutes", "Yoga for under a minute".
    static func summary(of outing: DiaryOutingEvidence) -> String {
        let name = outing.kind.summaryName
        if let metres = outing.distanceMetres, metres.isFinite, metres > 0 {
            guard outing.durationSeconds > 0 else { return "\(name) \(DiaryFormat.distance(metres: metres))" }
            return "\(name) \(DiaryFormat.distance(metres: metres)) in \(DiaryFormat.clock(seconds: outing.durationSeconds))"
        }
        // A bike logged in Hevy by its distance alone leaves nothing to quote.
        guard outing.durationSeconds > 0 else { return name }
        guard outing.durationSeconds >= 60 else { return "\(name) for under a minute" }
        return "\(name) for \(DiaryFormat.minutesWord(seconds: outing.durationSeconds))"
    }
}

// MARK: - Evaluation

private struct Context {
    let rules: DiaryRules
    let sets: [DiarySetEvidence]
    /// Every recorded outing, raw — no de-duplication, sound, plausible and
    /// in time order (`endedAt`, then `id`: the spec's order). Presence and
    /// single-outing requirements read this: a second copy of one activity
    /// cannot make "one outing reached X" truer than the best single copy
    /// (R1 ruling, it-diaries, 2026-09-23); time order matters because each
    /// completes on the *first* qualifying outing found, and that date is
    /// stored permanently (S1 ruling, it-diaries, 2026-09-23).
    let rawOutings: [DiaryOutingEvidence]
    /// De-duplicated groups, for aggregate requirements only (running
    /// totals, windows, streaks), where a duplicate would double count.
    let groups: [DiaryOutingGroup]
    let pauses: [DateInterval]
    let bodyMass: @Sendable (Date) -> BodyMassReading?

    init(evidence: DiaryEvidence, rules: DiaryRules) {
        self.rules = rules
        let working = evidence.sets.filter { rules.isWorking($0) && rules.isSound($0) }
        self.sets = working.sorted {
            if $0.occurredAt != $1.occurredAt { return $0.occurredAt < $1.occurredAt }
            if $0.workoutID != $1.workoutID { return $0.workoutID < $1.workoutID }
            if $0.exerciseIndex != $1.exerciseIndex { return $0.exerciseIndex < $1.exerciseIndex }
            return $0.setIndex < $1.setIndex
        }
        let hevy = DiaryOutings.fromHevy(sets: evidence.sets, rules: rules)
        self.rawOutings = DiaryOutings.markingIndoorCopies(hevy + evidence.healthOutings, rules: rules)
            .filter(DiaryOutings.isUsable)
            .filter(rules.isPlausible)
            .sorted { $0.endedAt != $1.endedAt ? $0.endedAt < $1.endedAt : $0.id < $1.id }
        self.groups = DiaryOutings.groups(rawOutings, rules: rules)
        self.pauses = evidence.pauses
        self.bodyMass = evidence.bodyMass
    }

    private init(rules: DiaryRules, sets: [DiarySetEvidence], rawOutings: [DiaryOutingEvidence],
                groups: [DiaryOutingGroup], pauses: [DateInterval], bodyMass: @escaping @Sendable (Date) -> BodyMassReading?) {
        self.rules = rules
        self.sets = sets
        self.rawOutings = rawOutings
        self.groups = groups
        self.pauses = pauses
        self.bodyMass = bodyMass
    }

    /// The whole duplicate cluster `groups` currently folds `ref` into — a
    /// `DiaryOutingGroup.foldedIDs` — or just `ref` alone when no current
    /// group folds it (a lift's workout id; an outing linked into no group
    /// of its own).
    private func cluster(of ref: String) -> Set<String> {
        groups.first { $0.foldedIDs.contains(ref) }?.foldedIDs ?? [ref]
    }

    /// This context with every set, raw outing and group naming any of
    /// `refs`' current duplicate clusters dropped: sets by `workoutID`, raw
    /// outings by `id`, groups (already built from every raw outing, struck
    /// or not — striking never re-groups) by a folded id. Each ref is first
    /// expanded to its whole cluster via `cluster(of:)`, not matched
    /// literally, so a strike named against one recording of an activity
    /// still holds once a duplicate copy arrives, is promoted to survivor,
    /// or otherwise changes which id would have matched on its own (fix
    /// round 1, it-diaries, 2026-09-23). A task's evidence ref is always
    /// exactly one of the three evidence kinds, so filtering all three at
    /// once is safe for any task — its own requirement only ever reads the
    /// one that matters to it.
    func strikingOut(_ refs: Set<String>) -> Context {
        let expanded = refs.reduce(into: Set<String>()) { $0.formUnion(cluster(of: $1)) }
        return Context(rules: rules,
                sets: sets.filter { !expanded.contains($0.workoutID) },
                rawOutings: rawOutings.filter { !expanded.contains($0.id) },
                groups: groups.filter { $0.foldedIDs.isDisjoint(with: expanded) },
                pauses: pauses, bodyMass: bodyMass)
    }

    func standing(for task: DiaryTask) -> DiaryStanding {
        let (completion, progress) = judge(task.requirement)
        return DiaryStanding(taskID: task.id, completion: completion, progress: completion == nil ? progress : nil)
    }

    private func judge(_ requirement: DiaryRequirement) -> (DiaryCompletion?, DiaryProgress?) {
        switch requirement {
        case .logLift(let matcher): logLift(matcher)
        case .distinctLifts(let matcher, let count): distinctLifts(matcher, count: count)
        case .repetitionsInSet(let matcher, let repetitions): repetitionsInSet(matcher, repetitions)
        case .loadForRepetitions(let matcher, let ratio, let repetitions):
            loadForRepetitions(matcher, ratio: ratio, repetitions: repetitions, added: false)
        case .addedLoadForRepetitions(let matcher, let ratio, let repetitions):
            loadForRepetitions(matcher, ratio: ratio, repetitions: repetitions, added: true)
        case .estimatedMax(let matcher, let ratio): estimatedMax(matcher, ratio: ratio)
        case .estimatedMaxWithRepLimit(let matcher, let ratio, let maximumRepetitions):
            estimatedMax(matcher, ratio: ratio, maximumRepetitions: maximumRepetitions)
        case .estimatedTotal(let matchers, let ratio): estimatedTotal(matchers, ratio: ratio)
        case .holdSeconds(let matcher, let seconds): holdSeconds(matcher, seconds)
        case .volumeInSitting(let matcher, let kilograms): volumeInSitting(matcher, kilograms)
        case .lifetimeVolume(let matcher, let kilograms): lifetimeVolume(matcher, kilograms)
        case .lifetimeRepetitions(let matcher, let repetitions): lifetimeRepetitions(matcher, repetitions)
        case .logOuting(let kinds): logOuting(kinds)
        case .logEachOuting(let groups): logEachOuting(groups)
        case .outingDistance(let kinds, let metres): outingDistance(kinds, metres)
        case .outingPace(let kinds, let metres, let seconds): outingPace(kinds, metres: metres, seconds: seconds)
        case .outingDuration(let kinds, let seconds): outingDuration(kinds, seconds)
        case .outingAscent(let kinds, let metres): outingAscent(kinds, metres)
        case .totalDistance(let kinds, let metres): total(kinds, target: metres, kind: .distance)
        case .totalDuration(let kinds, let seconds): total(kinds, target: seconds, kind: .duration)
        case .totalAscent(let kinds, let metres): total(kinds, target: metres, kind: .ascent)
        case .ascentWithin(let kinds, let metres, let window): ascentWithin(kinds, metres: metres, window: window)
        case .weeksInARow(let kinds, let weeks, let minimum): weeksInARow(kinds, weeks: weeks, minimumSeconds: minimum)
        }
    }

    // MARK: Lifts

    private func value(_ number: Double?) -> Double? {
        guard let number, number.isFinite, number > 0 else { return nil }
        return number
    }

    private func verifiedMass(at date: Date) -> Double? {
        guard let reading = bodyMass(date), DiaryJudge.isVerified(reading, at: date, rules: rules) else { return nil }
        return reading.kilograms
    }

    private func completion(_ set: DiarySetEvidence, _ summary: String? = nil) -> DiaryCompletion {
        DiaryCompletion(occurredAt: set.occurredAt, evidenceRef: set.workoutID,
                        summary: summary ?? DiaryJudge.summary(of: set), linkedRefs: [set.workoutID])
    }

    private func logLift(_ matcher: DiaryLiftMatcher) -> (DiaryCompletion?, DiaryProgress?) {
        let first = sets.first { matcher.matches($0) && (value($0.repetitions) != nil || value($0.durationSeconds) != nil) }
        return (first.map { completion($0) }, nil)
    }

    private func distinctLifts(_ matcher: DiaryLiftMatcher, count: Int) -> (DiaryCompletion?, DiaryProgress?) {
        var seen = Set<String>()
        var countedNames: [String] = []
        for set in sets where matcher.matches(set) {
            // Owner decision, 28 Sep 2026: "different lifts" counts distinct
            // LIFTS as the Lifts list groups them (`LiftMovement.parse`, the
            // same key `LiftRecords`/`LiftAggregation` fold equipment
            // variants under) — "Squat (Barbell)" and "Squat (Dumbbell)" are
            // one lift, not two. `countedIdentities` below carries this same
            // key, read by `DiaryAdvancement` so a library template of an
            // already-counted lift never marks a Lifts-list row.
            let movement = LiftMovement.parse(title: set.title, templateType: set.templateType)
            if seen.insert(movement.key).inserted {
                countedNames.append(movement.name)
            }
            if seen.count >= count {
                return (completion(set, "\(count) different lifts"), nil)
            }
        }
        return (nil, DiaryProgress(fraction: Double(seen.count) / Double(max(1, count)),
                                   text: "\(seen.count) of \(count) lifts",
                                   counted: countedNames, countedIdentities: seen))
    }

    private func repetitionsInSet(_ matcher: DiaryLiftMatcher, _ target: Double) -> (DiaryCompletion?, DiaryProgress?) {
        var best = 0.0
        var nearest: DiarySetEvidence?
        for set in sets where matcher.matches(set) && value(set.weightKilograms) == nil {
            guard let reps = value(set.repetitions) else { continue }
            if reps > best { (best, nearest) = (reps, set) }
            if reps >= target { return (completion(set), nil) }
        }
        let shown = DiaryFormat.unmet(best, goal: target)
        return (nil, DiaryProgress(fraction: best / target,
                                   text: "best \(DiaryFormat.count(shown)) of \(DiaryFormat.repetitions(target))",
                                   shortfall: nearest.map { DiaryCopy.short($0, by: DiaryCopy.repetitions(target - shown)) }))
    }

    private func loadForRepetitions(_ matcher: DiaryLiftMatcher, ratio target: Double, repetitions: Double,
                                    added: Bool) -> (DiaryCompletion?, DiaryProgress?) {
        var best = 0.0
        var nearest: (set: DiarySetEvidence, short: Double)?
        var sawUnverified = false
        for set in sets where matcher.matches(set) {
            guard let reps = value(set.repetitions), reps >= repetitions,
                  let weight = value(set.weightKilograms) else { continue }
            guard let mass = verifiedMass(at: set.occurredAt) else { sawUnverified = true; continue }
            let ratio = weight / mass
            if ratio > best {
                best = ratio
                nearest = (set: set, short: target * mass - weight)
            }
            if ratio >= target { return (completion(set), nil) }
        }
        if best == 0, sawUnverified {
            return (nil, DiaryProgress(fraction: 0, text: DiaryCopy.addBodyWeight))
        }
        let noun = added ? "× your body weight added" : "× your body weight"
        return (nil, DiaryProgress(
            fraction: best / target,
            text: "Best so far: \(DiaryFormat.ratio(DiaryFormat.unmet(best, goal: target, step: 0.01))) \(noun) for \(DiaryFormat.count(repetitions)) reps"
                + " (goal \(DiaryFormat.ratio(target)) ×)",
            shortfall: nearest.map { DiaryCopy.short($0.set, by: kilogramsShort($0.short)) }))
    }

    /// Never "0 kg", for a set that is a hair under.
    private func kilogramsShort(_ kilograms: Double) -> String {
        DiaryFormat.kilograms(DiaryFormat.unmet(kilograms, goal: 0, step: 0.1))
    }

    private func estimatedRatio(_ set: DiarySetEvidence, maximumRepetitions: Double? = nil) -> Double?? {
        guard let reps = value(set.repetitions), reps >= rules.minimumRepetitionsForEstimate,
              reps <= min(rules.maximumRepetitionsForEstimate, maximumRepetitions ?? rules.maximumRepetitionsForEstimate),
              let weight = value(set.weightKilograms),
              let estimate = try? LiftingXP.estimatedOneRepMax(weightKilograms: weight, repetitions: reps)
        else { return nil }
        guard let mass = verifiedMass(at: set.occurredAt) else { return .some(nil) }
        return .some(estimate / mass)
    }

    private func estimatedMax(_ matcher: DiaryLiftMatcher, ratio target: Double, maximumRepetitions: Double? = nil) -> (DiaryCompletion?, DiaryProgress?) {
        var best = 0.0
        var nearest: DiarySetEvidence?
        var sawUnverified = false
        for set in sets where matcher.matches(set) {
            guard let outcome = estimatedRatio(set, maximumRepetitions: maximumRepetitions) else { continue }
            guard let ratio = outcome else { sawUnverified = true; continue }
            if ratio > best { (best, nearest) = (ratio, set) }
            if ratio >= target { return (completion(set), nil) }
        }
        if best == 0, sawUnverified {
            return (nil, DiaryProgress(fraction: 0, text: DiaryCopy.addBodyWeight
                + standardExclusions([matcher], maximumRepetitions: maximumRepetitions)))
        }
        return (nil, DiaryProgress(fraction: best / target,
                                   text: "Best so far: \(DiaryFormat.ratio(DiaryFormat.unmet(best, goal: target, step: 0.01))) × your body weight (goal \(DiaryFormat.ratio(target)) ×)"
                                    + standardExclusions([matcher], maximumRepetitions: maximumRepetitions),
                                   shortfall: nearest.flatMap { set in
                                       verifiedMass(at: set.occurredAt).map {
                                           DiaryCopy.estimateShort(set, by: kilogramsShort((target - best) * $0))
                                       }
                                   }))
    }

    private func standardExclusions(_ matchers: [DiaryLiftMatcher], maximumRepetitions: Double? = nil) -> String {
        let count = sets.filter { set in
            guard let reps = value(set.repetitions), reps >= rules.minimumRepetitionsForEstimate,
                  reps <= min(rules.maximumRepetitionsForEstimate, maximumRepetitions ?? rules.maximumRepetitionsForEstimate),
                  value(set.weightKilograms) != nil else { return false }
            return matchers.contains { $0.excludesStandardEquipment(set) }
        }.count
        guard count > 0 else { return "" }
        let sets = count == 1 ? "1 set on other equipment doesn't" : "\(DiaryFormat.count(Double(count))) sets on other equipment don't"
        return ". \(sets) count: this standard needs a barbell."
    }

    private func estimatedTotal(_ matchers: [DiaryLiftMatcher], ratio target: Double) -> (DiaryCompletion?, DiaryProgress?) {
        var bests = Array(repeating: 0.0, count: matchers.count)
        var sawUnverified = false
        for set in sets {
            guard let index = matchers.firstIndex(where: { $0.matches(set) }),
                  let outcome = estimatedRatio(set) else { continue }
            guard let ratio = outcome else { sawUnverified = true; continue }
            guard ratio > bests[index] else { continue }
            bests[index] = ratio
            let total = bests.reduce(0, +)
            if total >= target {
                let parts = zip(matchers, bests).map { matcher, best in
                    "\(DiaryCopy.totalLiftName(matcher.id)) \(DiaryFormat.ratio(best))"
                }
                let summary = parts.joined(separator: " + ") + " = \(DiaryFormat.ratio(total)) × your body weight"
                return (completion(set, summary.prefix(1).uppercased() + summary.dropFirst()), nil)
            }
        }
        let total = bests.reduce(0, +)
        if total == 0, sawUnverified {
            return (nil, DiaryProgress(fraction: 0, text: DiaryCopy.addBodyWeight + standardExclusions(matchers)))
        }
        return (nil, DiaryProgress(fraction: total / target,
                                   text: "Combined so far: \(DiaryFormat.ratio(DiaryFormat.unmet(total, goal: target, step: 0.01)))"
                                    + " × your body weight (goal \(DiaryFormat.ratio(target)) ×)"
                                    + standardExclusions(matchers), parts: bests,
                                   shortfall: total > 0 ? DiaryCopy.totalShort(DiaryFormat.ratio(
                                       DiaryFormat.unmet(target - total, goal: 0, step: 0.01))) : nil))
    }

    private func holdSeconds(_ matcher: DiaryLiftMatcher, _ target: Double) -> (DiaryCompletion?, DiaryProgress?) {
        var best = 0.0
        var nearest: DiarySetEvidence?
        for set in sets where matcher.matches(set) {
            guard let seconds = value(set.durationSeconds) else { continue }
            if seconds > best { (best, nearest) = (seconds, set) }
            if seconds >= target { return (completion(set), nil) }
        }
        let shown = DiaryFormat.unmet(best, goal: target)
        return (nil, DiaryProgress(fraction: best / target,
                                   text: "best \(DiaryFormat.count(shown)) of \(DiaryFormat.seconds(target))",
                                   shortfall: nearest.map {
                                       DiaryCopy.short("\($0.title), \(DiaryFormat.seconds(shown))", by: DiaryFormat.seconds(target - shown))
                                   }))
    }

    private func volumeInSitting(_ matcher: DiaryLiftMatcher, _ target: Double) -> (DiaryCompletion?, DiaryProgress?) {
        var best = 0.0
        var workout: String?
        var running = 0.0
        for set in sets where matcher.matches(set) {
            if set.workoutID != workout { workout = set.workoutID; running = 0 }
            guard let weight = value(set.weightKilograms), let reps = value(set.repetitions) else { continue }
            running += weight * reps
            best = max(best, running)
            if running >= target {
                return (completion(set, "\(DiaryFormat.kilograms(running)) in one sitting"), nil)
            }
        }
        let shown = DiaryFormat.unmet(best, goal: target)
        return (nil, DiaryProgress(
            fraction: best / target,
            text: "best \(DiaryFormat.count(shown)) of \(DiaryFormat.kilograms(target)) in one sitting",
            shortfall: best > 0 ? DiaryCopy.short("\(DiaryFormat.count(shown)) kg in one sitting", by: DiaryFormat.kilograms(target - shown)) : nil))
    }

    private func lifetimeVolume(_ matcher: DiaryLiftMatcher, _ target: Double) -> (DiaryCompletion?, DiaryProgress?) {
        var total = 0.0
        for set in sets where matcher.matches(set) {
            guard let weight = value(set.weightKilograms), let reps = value(set.repetitions) else { continue }
            total += weight * reps
            if total >= target { return (completion(set, "\(DiaryFormat.kilograms(total)) in all"), nil) }
        }
        return (nil, DiaryProgress(fraction: total / target,
                                   text: "\(DiaryFormat.count(DiaryFormat.unmet(total, goal: target))) of \(DiaryFormat.kilograms(target))", achieved: total))
    }

    private func lifetimeRepetitions(_ matcher: DiaryLiftMatcher, _ target: Double) -> (DiaryCompletion?, DiaryProgress?) {
        var total = 0.0
        for set in sets where matcher.matches(set) {
            guard let reps = value(set.repetitions) else { continue }
            total += reps
            if total >= target {
                return (completion(set, "\(DiaryFormat.repetitions(total)) in all"), nil)
            }
        }
        return (nil, DiaryProgress(fraction: total / target,
                                   text: "\(DiaryFormat.count(DiaryFormat.unmet(total, goal: target))) of \(DiaryFormat.repetitions(target))", achieved: total))
    }

    // MARK: Outings

    private func completion(_ outing: DiaryOutingEvidence, _ summary: String? = nil) -> DiaryCompletion {
        DiaryCompletion(occurredAt: outing.endedAt, evidenceRef: outing.id,
                        summary: summary ?? DiaryJudge.summary(of: outing), linkedRefs: cluster(of: outing.id))
    }

    private func completion(_ group: DiaryOutingGroup, _ summary: String) -> DiaryCompletion {
        DiaryCompletion(occurredAt: group.endedAt, evidenceRef: group.id, summary: summary, linkedRefs: group.foldedIDs)
    }

    private func outings(_ kinds: Set<DiaryOutingKind>) -> [DiaryOutingEvidence] {
        rawOutings.filter { kinds.contains($0.kind) }
    }

    private func logOuting(_ kinds: Set<DiaryOutingKind>) -> (DiaryCompletion?, DiaryProgress?) {
        (outings(kinds).first.map { completion($0) }, nil)
    }

    private func logEachOuting(_ groups: [Set<DiaryOutingKind>]) -> (DiaryCompletion?, DiaryProgress?) {
        var satisfied = Set<Int>()
        var countedNames: [String] = []
        for outing in rawOutings {
            for (index, group) in groups.enumerated() where group.contains(outing.kind) {
                if satisfied.insert(index).inserted {
                    countedNames.append(outing.kind.summaryName)
                }
            }
            if satisfied.count == groups.count {
                return (completion(outing, "Every kind logged, the last: \(DiaryJudge.summary(of: outing))"), nil)
            }
        }
        return (nil, DiaryProgress(fraction: Double(satisfied.count) / Double(max(1, groups.count)),
                                   text: "\(satisfied.count) of \(groups.count) logged", counted: countedNames))
    }

    private func reaches(_ outing: DiaryOutingEvidence, metres: Double) -> Bool {
        guard let distance = outing.distanceMetres, distance.isFinite else { return false }
        return distance >= metres * rules.distanceTolerance
    }

    private func outingDistance(_ kinds: Set<DiaryOutingKind>, _ target: Double) -> (DiaryCompletion?, DiaryProgress?) {
        var best = 0.0
        var nearest: DiaryOutingEvidence?
        for outing in outings(kinds) {
            let metres = outing.distanceMetres.flatMap { $0.isFinite ? $0 : nil } ?? 0
            if metres > best { (best, nearest) = (metres, outing) }
            if reaches(outing, metres: target) { return (completion(outing), nil) }
        }
        return (nil, DiaryProgress(
            fraction: best / target,
            text: "best \(DiaryFormat.distance(metres: best)) of \(DiaryFormat.distance(metres: target))",
            shortfall: nearest.map { DiaryCopy.short($0, by: metresShort(target - best)) }))
    }

    /// To the 10 m that the distances beside it are printed in.
    private func metresShort(_ metres: Double) -> String {
        DiaryFormat.distance(metres: DiaryFormat.unmet(metres, goal: 0, step: 10))
    }

    private func outingPace(_ kinds: Set<DiaryOutingKind>, metres target: Double, seconds limit: Double)
        -> (DiaryCompletion?, DiaryProgress?) {
        var bestTime: Double?
        var longest = 0.0
        var quickest: DiaryOutingEvidence?, furthest: DiaryOutingEvidence?
        for outing in outings(kinds) {
            let distance = outing.distanceMetres.flatMap { $0.isFinite && $0 > 0 ? $0 : nil } ?? 0
            if distance > longest { (longest, furthest) = (distance, outing) }
            guard reaches(outing, metres: target), outing.durationSeconds > 0 else { continue }
            let projected = outing.durationSeconds / distance * target
            if projected < bestTime ?? .infinity { (bestTime, quickest) = (projected, outing) }
            if projected <= limit { return (completion(outing), nil) }
        }
        if let bestTime {
            let shown = DiaryFormat.unmet(bestTime, goal: limit)
            return (nil, DiaryProgress(
                fraction: limit / bestTime,
                text: "best \(DiaryFormat.clock(seconds: shown)) of \(DiaryFormat.clock(seconds: limit))",
                shortfall: quickest.map { DiaryCopy.tooSlow($0, by: DiaryFormat.clock(seconds: shown - limit), over: target) }))
        }
        return (nil, DiaryProgress(
            fraction: longest / target,
            text: "longest \(DiaryFormat.distance(metres: longest)) of \(DiaryFormat.distance(metres: target))",
            shortfall: furthest.map { DiaryCopy.short($0, by: metresShort(target - longest)) }))
    }

    private func outingDuration(_ kinds: Set<DiaryOutingKind>, _ target: Double) -> (DiaryCompletion?, DiaryProgress?) {
        var best = 0.0
        var nearest: DiaryOutingEvidence?
        for outing in outings(kinds) {
            if outing.durationSeconds > best { (best, nearest) = (outing.durationSeconds, outing) }
            if outing.durationSeconds >= target { return (completion(outing), nil) }
        }
        return (nil, DiaryProgress(
            fraction: best / target,
            text: "best \(DiaryFormat.minutes(seconds: best)) of \(DiaryFormat.minutesWord(seconds: target))",
            shortfall: nearest.map { DiaryCopy.short($0, by: DiaryFormat.minutesWord(seconds: ((target - best) / 60).rounded(.up) * 60)) }))
    }

    private func outingAscent(_ kinds: Set<DiaryOutingKind>, _ target: Double) -> (DiaryCompletion?, DiaryProgress?) {
        var best = 0.0
        var nearest: DiaryOutingEvidence?
        for outing in outings(kinds) {
            guard let ascent = outing.ascentMetres, ascent.isFinite, ascent > 0 else { continue }
            if ascent > best { (best, nearest) = (ascent, outing) }
            if ascent >= target {
                return (completion(outing, "\(outing.kind.summaryName) with \(DiaryFormat.metres(ascent)) of ascent"), nil)
            }
        }
        let shown = DiaryFormat.unmet(best, goal: target)
        return (nil, DiaryProgress(fraction: best / target,
                                   text: "best \(DiaryFormat.metres(shown)) of \(DiaryFormat.metres(target))",
                                   shortfall: nearest.map {
                                       DiaryCopy.short("\($0.kind.summaryName) with \(DiaryFormat.metres(shown)) of ascent",
                                                       by: DiaryFormat.metres(target.rounded(.up) - shown))
                                   }))
    }

    private enum TotalKind { case distance, duration, ascent }

    /// The group's amount for `kind`, over members of a kind in `kinds`
    /// (`DiaryOutingGroup`'s own per-side, larger-wins rule).
    private func amount(_ group: DiaryOutingGroup, _ kinds: Set<DiaryOutingKind>, _ kind: TotalKind) -> Double? {
        switch kind {
        case .distance: group.distanceMetres(for: kinds)
        case .duration: group.durationSeconds(for: kinds)
        case .ascent: group.ascentMetres(for: kinds)
        }
    }

    private func total(_ kinds: Set<DiaryOutingKind>, target: Double, kind: TotalKind)
        -> (DiaryCompletion?, DiaryProgress?) {
        var sum = 0.0
        for group in groups {
            guard let value = amount(group, kinds, kind), value.isFinite, value > 0 else { continue }
            sum += value
            if sum >= target { return (completion(group, totalText(sum, kind: kind) + " in all"), nil) }
        }
        let progress: String
        switch kind {
        case .distance:
            let shown = DiaryFormat.unmet(sum, goal: target, step: sum < 1_000 ? 1 : 10)
            progress = "\(DiaryFormat.distance(metres: shown)) of \(DiaryFormat.distance(metres: target))"
        case .duration:
            // Down to a tenth of an hour, so that a goal still open never reads as
            // met, but not to nothing: a few minutes have counted too.
            let shown = sum > 0 ? max(360, (sum / 360).rounded(.down) * 360) : 0
            progress = "\(DiaryFormat.hours(seconds: shown)) of \(DiaryFormat.hoursWord(seconds: target))"
        case .ascent: progress = "\(DiaryFormat.metres(DiaryFormat.unmet(sum, goal: target))) of \(DiaryFormat.metres(target))"
        }
        return (nil, DiaryProgress(fraction: sum / target, text: progress, achieved: sum))
    }

    private func totalText(_ sum: Double, kind: TotalKind) -> String {
        switch kind {
        case .distance: DiaryFormat.distance(metres: sum)
        case .duration: DiaryFormat.hoursWord(seconds: sum)
        case .ascent: "\(DiaryFormat.metres(sum)) climbed"
        }
    }

    private func ascentWithin(_ kinds: Set<DiaryOutingKind>, metres target: Double, window: Double)
        -> (DiaryCompletion?, DiaryProgress?) {
        let climbs = groups
            .compactMap { group -> (group: DiaryOutingGroup, ascent: Double)? in
                guard let ascent = group.ascentMetres(for: kinds), ascent.isFinite, ascent > 0 else { return nil }
                return (group, ascent)
            }
            .sorted { $0.group.startedAt != $1.group.startedAt ? $0.group.startedAt < $1.group.startedAt : $0.group.id < $1.group.id }
        var best = 0.0
        var earliest: (group: DiaryOutingGroup, sum: Double)?
        for (index, first) in climbs.enumerated() {
            let closes = first.group.startedAt.addingTimeInterval(window)
            var sum = 0.0
            var latest = first.group
            // "Wholly inside" the window: sorted by start, so every member
            // from `first` onwards already starts at or after it; only the
            // end needs checking against the window's close.
            for (group, ascent) in climbs[index...] where group.endedAt <= closes {
                sum += ascent
                if group.endedAt > latest.endedAt { latest = group }
                best = max(best, sum)
                if sum >= target {
                    if let found = earliest, found.group.endedAt <= latest.endedAt { break }
                    earliest = (latest, sum)
                    break
                }
            }
        }
        let hours = DiaryFormat.hoursWord(seconds: window)
        if let found = earliest {
            return (completion(found.group, "\(DiaryFormat.metres(found.sum)) inside \(hours)"), nil)
        }
        let shown = DiaryFormat.unmet(best, goal: target)
        return (nil, DiaryProgress(
            fraction: best / target,
            text: "best \(DiaryFormat.metres(shown)) of \(DiaryFormat.metres(target)) inside \(hours)",
            shortfall: best > 0 ? DiaryCopy.short("\(DiaryFormat.metres(shown)) inside \(hours)", by: DiaryFormat.metres(target.rounded(.up) - shown)) : nil))
    }

    private func weeksInARow(_ kinds: Set<DiaryOutingKind>, weeks target: Int, minimumSeconds: Double)
        -> (DiaryCompletion?, DiaryProgress?) {
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = TimeZone(identifier: rules.weekTimeZoneIdentifier) ?? TimeZone(secondsFromGMT: 0)!
        var totals: [Date: Double] = [:]
        var groupsByWeek: [Date: [DiaryOutingGroup]] = [:]
        for group in groups {
            let duration = group.durationSeconds(for: kinds)
            guard duration > 0, let week = calendar.dateInterval(of: .weekOfYear, for: group.endedAt)?.start
            else { continue }
            totals[week, default: 0] += duration
            groupsByWeek[week, default: []].append(group)
        }
        guard let first = totals.keys.min(), let last = totals.keys.max() else {
            return (nil, DiaryProgress(fraction: 0, text: "best 0 of \(target) weeks in a row"))
        }
        var streak = 0
        var best = 0
        var week = first
        while week <= last {
            guard let next = calendar.date(byAdding: .weekOfYear, value: 1, to: week) else { break }
            let span = DateInterval(start: week, end: next)
            let paused = pauses.contains { (span.intersection(with: $0)?.duration ?? 0) > 0 }
            if !paused {
                if (totals[week] ?? 0) >= minimumSeconds {
                    streak += 1
                    best = max(best, streak)
                    if streak >= target,
                       let crossing = crossingGroup(groupsByWeek[week] ?? [], kinds: kinds, minimumSeconds: minimumSeconds) {
                        return (completion(crossing, "\(target) weeks in a row"), nil)
                    }
                } else {
                    streak = 0
                }
            }
            week = next
        }
        return (nil, DiaryProgress(fraction: Double(best) / Double(max(1, target)),
                                   text: "best \(best) of \(target) weeks in a row",
                                   shortfall: best > 0 ? DiaryCopy.short(DiaryCopy.weeksInARow(best), by: DiaryCopy.weeks(target - best)) : nil))
    }

    /// The group, among one week's groups taken in end-time order (ties by
    /// group id), whose running duration first reaches `minimumSeconds` —
    /// the session that actually crossed the week's own minimum, not merely
    /// the week's last session, which live judging could otherwise move
    /// every time a further session lands in an already-complete week (fix
    /// round 2, it-diaries, 2026-09-23). Which week completes the streak,
    /// pauses, `best`/progress and the summary wording are all unchanged by
    /// this — only which group of an already-qualifying week `completion`
    /// dates the tick to.
    private func crossingGroup(_ weekGroups: [DiaryOutingGroup], kinds: Set<DiaryOutingKind>, minimumSeconds: Double)
        -> DiaryOutingGroup? {
        var sum = 0.0
        for group in weekGroups.sorted(by: { $0.endedAt != $1.endedAt ? $0.endedAt < $1.endedAt : $0.id < $1.id }) {
            sum += group.durationSeconds(for: kinds)
            if sum >= minimumSeconds { return group }
        }
        return nil
    }
}
