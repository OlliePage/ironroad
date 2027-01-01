import Foundation

/// What a set shows for its XP. `waiting` is "XP waiting": the server will say.
public enum SetXP: Codable, Sendable, Equatable {
    case xp(Double)
    case waiting
}

/// What a workout pays while it is still being done, by the rules the server
/// pays it by when it is saved. It keeps nothing and shows nothing: hand it the
/// workout and the time, and it answers. Make another when the figures change.
public struct LiveWorkoutScorer: Sendable {
    public struct Reading: Codable, Sendable, Equatable {
        /// The rows that have a figure, and `sums`.
        public let total: Double
        /// Adds up to `total`.
        public let xpBySkill: [Skill: Double]
        /// One for each logged row. Below zero when a slow lap costs the laps
        /// before it more than it brings, because the server pays them as one,
        /// or a warm-up takes the place of a bigger one among the three paid.
        public let rows: [UUID: SetXP]
        /// By block: what a lift never done before brought, once it is done.
        public let sums: [UUID: Double]
        /// The part of `total` that is not in the lifting award: runs, rows and
        /// rides are awards of their own.
        public let distanceXP: Double

        public init(total: Double, xpBySkill: [Skill: Double], rows: [UUID: SetXP], sums: [UUID: Double], distanceXP: Double) {
            self.total = total
            self.xpBySkill = xpBySkill
            self.rows = rows
            self.sums = sums
            self.distanceXP = distanceXP
        }
    }

    /// The whole workout, with what is still to do done as planned.
    public struct Road: Codable, Sendable, Equatable {
        /// Where the line ends, never short of last time or of the figure shown.
        /// Last time itself until the sum of a lift never done before is in,
        /// because until then what the workout pays is not known.
        public let end: Double
        public let total: Double
        public let xpBySkill: [Skill: Double]
        /// By block: what its sets still to do would add. None for a lift never
        /// done before, or for XP that cannot be known.
        public let blocks: [UUID: Double]
        /// The first two reached, those already passed included. Only those
        /// already passed while such a sum is still to come.
        public let levels: [Level]
    }

    public struct Level: Codable, Sendable, Equatable {
        public let skill: Skill
        public let level: Int
        /// The workout's XP when it is reached.
        public let at: Double
    }

    /// Each step of a hold's strip, in seconds.
    public static let holdStep = 5

    private let version: ScoringVersion
    private let player: TrainPlayerFigures
    private let exercises: [String: TrainExerciseFigures]
    private let totalsBefore: [Skill: SkillTotals]

    /// Nil when the server scores by a version this app is too old to know.
    /// Then every set is waiting, and logging goes on.
    public init?(_ figures: TrainFiguresPayload) {
        guard let version = ScoringVersion.supported(id: figures.player.scoringVersion) else { return nil }
        self.version = version
        player = figures.player
        exercises = Dictionary(figures.exercises.map { ($0.templateID, $0) }) { first, _ in first }
        totalsBefore = Dictionary(figures.player.totalsBefore.compactMap { row in
            Skill(rawValue: row.skill).map { skill in
                (skill, SkillTotals(skill: skill, earned: row.earned, granted: row.granted, decayed: row.decayed,
                                    muscleMemory: row.muscleMemory))
            }
        }) { first, _ in first }
    }

    // MARK: Asking

    public func read(_ workout: LiveWorkout, at instant: Date, isFinishing: Bool = false) throws -> Reading {
        try reading(gains(workout, at: instant, isFinishing: isFinishing))
    }

    typealias MatchSet = (templateID: String, set: LoggedSet)

    /// Credit the whole list together, with the same lifting rules and muscle
    /// memory for both sides. A missing price must never become a zero.
    func matchXP(_ sets: [MatchSet], at instant: Date) -> Int? {
        var lifts: [LiftSet] = []
        for (id, set) in sets {
            guard let exercise = exercises[id], exercise.entryKind == .weighted, exercise.activity == nil,
                  exercise.rollingBest != nil, let input = input(set, of: id) else { return nil }
            lifts.append(LiftSet(templateID: id, input: input, step: lifts.count))
        }
        guard let xp = try? credited(lifts, context(totalsBefore), at: instant).total else { return nil }
        return Int(exactly: xp.rounded(.toNearestOrEven))
    }

    /// What the row, not logged yet, would add with each count from one up:
    /// repetitions, or fives of seconds for a hold.
    public func strip(_ workout: LiveWorkout, row: LiveWorkout.RowReference, through: Int, at instant: Date) throws -> [SetXP] {
        guard through > 0, let set = workout.row(row)?.set else { return [] }
        let isHold = workout.block(row.block).flatMap { exercises[$0.templateID] }?.entryKind == .timed
        return try added(by: (1...through).map { count in
            set.with { if isHold { $0.durationSeconds = Double(count * Self.holdStep) } else { $0.repetitions = count } }
        }, to: workout, row: row, at: instant)
    }

    /// What a hold still going would add if it ended after so many seconds.
    public func hold(_ workout: LiveWorkout, row: LiveWorkout.RowReference, seconds: Int, at instant: Date) throws -> SetXP {
        guard let set = workout.row(row)?.set else { return .waiting }
        return try added(by: [set.with { $0.durationSeconds = Double(seconds) }], to: workout, row: row, at: instant).first ?? .waiting
    }

    private func added(by sets: [LoggedSet], to workout: LiveWorkout, row: LiveWorkout.RowReference, at instant: Date) throws -> [SetXP] {
        guard let block = workout.blocks.firstIndex(where: { $0.id == row.block }),
              let index = workout.blocks[block].rows.firstIndex(where: { $0.id == row.row }) else { return [] }
        var blocks = workout.blocks
        // Logging it puts its exercise in front, which can bring another's
        // first-time sum or take one away. That is not what this set pays.
        let front = blocks[block].rows[index].loggedAt == nil ? row.block : workout.front
        blocks[block].rows[index].loggedAt = instant
        let done = doneBlocks(blocks, front: front, isFinishing: false)
        blocks[block].rows[index].loggedAt = nil
        let before = try total(blocks, done: done, at: instant).xp
        blocks[block].rows[index].loggedAt = instant
        return try sets.map { set in
            blocks[block].rows[index].set = set
            let after = try total(blocks, done: done, at: instant)
            return after.waiting.contains(row.row) ? .waiting : .xp(max(0, after.xp - before))
        }
    }

    /// How many steps a row's strip has.
    public static func stripLength(_ workout: LiveWorkout, row: LiveWorkout.RowReference) -> Int {
        let id = workout.block(row.block)?.templateID
        switch workout.figures.exercises.first(where: { $0.templateID == id })?.entryKind {
        case .timed: return 600 / holdStep
        case .bodyweight: return 100
        case .weightedBodyweight where (workout.row(row)?.set.weightKilograms ?? 0) == 0: return 100
        default: return 30
        }
    }

    public func road(_ workout: LiveWorkout, at instant: Date) throws -> Road {
        let gains = try gains(finished(workout, at: instant), at: instant, isFinishing: true)
        let whole = reading(gains)
        let toDo = Set(workout.blocks.flatMap(\.rows).filter { $0.loggedAt == nil }.map(\.id))
        var blocks: [UUID: Double] = [:]
        for gain in gains.known where !gain.isSum && toDo.contains(gain.row) { blocks[gain.block, default: 0] += gain.xp }
        let isUnknown = workout.lastXP != nil && workout.blocks.contains { block in
            isFirstTime(block) && block.rows.contains { $0.loggedAt == nil }
        }
        let levels = levels(gains.known)
        return Road(end: max(isUnknown ? 0 : whole.total, workout.lastXP ?? 0, workout.shownXP), total: whole.total,
                    xpBySkill: whole.xpBySkill, blocks: blocks,
                    levels: isUnknown ? levels.filter { $0.at <= workout.shownXP } : levels)
    }

    private func isFirstTime(_ block: LiveWorkout.Block) -> Bool {
        guard let exercise = exercises[block.templateID] else { return false }
        return exercise.isFirstTime
    }

    // MARK: Each set in turn

    /// What the workout gained when one set was logged, or when one exercise
    /// done for the first time was done.
    private struct Gain {
        let block: UUID
        /// The last row of a sum.
        let row: UUID
        let isSum: Bool
        let isDistance: Bool
        let loggedAt: Date
        let xpBySkill: [Skill: Double]
        var xp: Double { xpBySkill.total }
    }

    private struct Gains {
        var known: [Gain] = []
        var waiting: Set<UUID> = []
    }

    private func reading(_ gains: Gains) -> Reading {
        var rows = Dictionary(uniqueKeysWithValues: gains.waiting.map { ($0, SetXP.waiting) })
        var sums: [UUID: Double] = [:], xpBySkill: [Skill: Double] = [:], distanceXP = 0.0
        for gain in gains.known {
            if gain.isSum { sums[gain.block] = gain.xp } else { rows[gain.row] = .xp(gain.xp) }
            if gain.isDistance { distanceXP += gain.xp }
            xpBySkill.merge(gain.xpBySkill, uniquingKeysWith: +)
        }
        return Reading(total: xpBySkill.total, xpBySkill: xpBySkill, rows: rows, sums: sums, distanceXP: distanceXP)
    }

    /// In the order they were logged. A set's gain is the total with the sets
    /// up to it, less the total without it, so the column adds up to the total,
    /// muscle memory and all.
    private func gains(_ workout: LiveWorkout, at instant: Date, isFinishing: Bool) throws -> Gains {
        let done = doneBlocks(workout.blocks, front: workout.front, isFinishing: isFinishing)
        var (gains, totals) = try distanceGains(workout.blocks, isFinishing: isFinishing)
        let lifts = lifts(workout.blocks, done: done)
        gains.waiting.formUnion(lifts.waiting)
        let context = context(totals)
        var before: [Skill: Double] = [:]
        for (index, step) in lifts.steps.enumerated() {
            let after = try credited(lifts.sets.filter { $0.step <= index }, context, at: instant)
            gains.known.append(Gain(block: step.block, row: step.row, isSum: step.isSum, isDistance: false, loggedAt: step.loggedAt,
                                    xpBySkill: after.less(before)))
            before = after
        }
        gains.known.sort { $0.loggedAt < $1.loggedAt }
        return gains
    }

    /// The same total without working out what each set brought to it, which is
    /// all the strip has time for.
    private func total(_ blocks: [LiveWorkout.Block], done: Set<UUID>, at instant: Date) throws -> (xp: Double, waiting: Set<UUID>) {
        let (gains, totals) = try distanceGains(blocks, isFinishing: false)
        let lifts = lifts(blocks, done: done)
        let lifted = try credited(lifts.sets, context(totals), at: instant).total
        return (gains.known.reduce(lifted) { $0 + $1.xp }, gains.waiting.union(lifts.waiting))
    }

    /// The exercises whose first-time sum is due: every set that was planned is
    /// logged, or the player has gone on to another exercise, or is finishing.
    private func doneBlocks(_ blocks: [LiveWorkout.Block], front: UUID?, isFinishing: Bool) -> Set<UUID> {
        let front = blocks.firstIndex { $0.id == front }
        return Set(blocks.enumerated().filter { index, block in
            if isFinishing { return true }
            let planned = block.rows.filter { $0.target != nil }
            if (planned.isEmpty ? block.rows : planned).allSatisfy({ $0.loggedAt != nil }) { return true }
            // The exercise in hand is the one in front and its superset, whose
            // sets come in turn (`LiveWorkout.current`).
            guard let front else { return true }
            return front != index && !blocks[min(front, index)...max(front, index)].allSatisfy {
                $0.supersetID != nil && $0.supersetID == block.supersetID
            }
        }.map(\.element.id))
    }

    // MARK: Lifts

    /// Sets that are paid together: one, or all of a first-time exercise.
    private struct Step {
        let block: UUID
        let row: UUID
        let isSum: Bool
        let loggedAt: Date
    }

    private struct LiftSet {
        let templateID: String
        let input: XPForecastScoringContextPayload.SetInput
        /// Where its step comes in the order they were logged.
        var step: Int
    }

    /// `sets` stay in the workout's order, because an exercise's first three
    /// warm-ups are the ones paid.
    private func lifts(_ blocks: [LiveWorkout.Block], done: Set<UUID>) -> (sets: [LiftSet], steps: [Step], waiting: Set<UUID>) {
        var sets: [LiftSet] = [], steps: [Step] = [], waiting: Set<UUID> = []
        for block in blocks where exercises[block.templateID]?.activity == nil {
            var scored: [(row: LiveWorkout.SetRow, loggedAt: Date, input: XPForecastScoringContextPayload.SetInput)] = []
            for row in block.rows {
                guard let loggedAt = row.loggedAt else { continue }
                if let input = input(row.set, of: block.templateID) { scored.append((row, loggedAt, input)) } else { waiting.insert(row.id) }
            }
            // A lift with no best yet is marked against the best of its own
            // sets, so until they are all in no one of them has a figure.
            let isFirstTime = exercises[block.templateID]?.rollingBest == nil
            if isFirstTime { waiting.formUnion(scored.map(\.row.id)) }
            guard !isFirstTime || done.contains(block.id) else { continue }
            for (index, set) in scored.enumerated() {
                sets.append(LiftSet(templateID: block.templateID, input: set.input, step: steps.count))
                if !isFirstTime || index == scored.count - 1 {
                    steps.append(Step(block: block.id, row: set.row.id, isSum: isFirstTime,
                                      loggedAt: isFirstTime ? scored.map(\.loggedAt).max()! : set.loggedAt))
                }
            }
        }
        let order = steps.indices.sorted { (steps[$0].loggedAt, $0) < (steps[$1].loggedAt, $1) }
        var place = order
        for (position, step) in order.enumerated() { place[step] = position }
        for index in sets.indices { sets[index].step = place[sets[index].step] }
        return (sets, order.map { steps[$0] }, waiting)
    }

    /// Nil when the set scores nothing that can be known.
    private func input(_ set: LoggedSet, of templateID: String) -> XPForecastScoringContextPayload.SetInput? {
        // Every lift is marked against the body's own weight, a barbell's too.
        guard let exercise = exercises[templateID], !exercise.shares.isEmpty, let bodyMass = player.bodyMassKilograms,
              !exercise.needsWeight || (set.weightKilograms ?? 0) > 0,
              let load = LiftLoad.kilograms(exercise.entryKind, entered: set.weightKilograms, bodyMass: bodyMass) else { return nil }
        let repetitions = exercise.entryKind == .timed
            ? version.lifting.holdSecondsPerRepetition.flatMap {
                LiftingXP.holdRepetitions(durationSeconds: set.durationSeconds, secondsPerRepetition: $0)
            }
            : set.repetitions.map(Double.init)
        return repetitions.map { .init(weightKilograms: load, repetitions: $0, kind: set.kind) }
    }

    private func context(_ totals: [Skill: SkillTotals]) -> XPForecastScoringContextPayload {
        XPForecastScoringContextPayload(
            // With no body mass no set gets as far as being scored.
            scoringVersion: version.id, occurredAt: player.instant, bodyMassKilograms: player.bodyMassKilograms ?? 0,
            energyMultiplier: player.energyMultiplier, trainingMultiplier: player.trainingMultiplier,
            comebackMultiplier: player.comebackMultiplier, drinkMultiplier: player.drinkMultiplier,
            totalsBefore: totals.values.map {
                .init(skill: $0.skill.rawValue, earned: $0.earned, granted: $0.granted, decayed: $0.decayed, muscleMemory: $0.muscleMemory)
            },
            rollingBests: exercises.values.compactMap(\.rollingBest), modifiers: exercises.values.flatMap(\.modifiers), exercises: [])
    }

    private func credited(_ sets: [LiftSet], _ context: XPForecastScoringContextPayload, at instant: Date) throws -> [Skill: Double] {
        guard !sets.isEmpty else { return [:] }
        // Never before the server's own figures were true: a phone's slow clock
        // can stand before an exercise's last time, which the engine refuses.
        let instant = max(instant, player.instant)
        // One entry for each exercise, however many places it has in the
        // workout: the engine refuses the same one twice.
        return try context.credited(exercises: Dictionary(grouping: sets, by: \.templateID).sorted { $0.key < $1.key }.map { id, sets in
            .init(id: id, attribution: exercises[id]?.shares ?? [], sets: sets.map(\.input))
        }, at: instant).xpBySkill
    }

    /// A profile roll is priced as one set at the same reference instant as a wager.
    public func rivalXP(_ scheduled: [(String, LoggedSet)]) throws -> Int {
        Int(try wagerXP(scheduled).rounded())
    }

    /// Price a locked, ordered list in one pass through the workout scoring engine.
    /// Both sides use the same reference instant, history, multipliers and rounding.
    public func wagerXP(_ scheduled: [(String, LoggedSet)]) throws -> Double {
        let lifts = try scheduled.map { id, set in
            guard set.kind == "normal", exercises[id]?.entryKind == .weighted,
                  exercises[id]?.rollingBest != nil, let value = input(set, of: id) else {
                throw LoggedWorkoutError.invalid("rookSlots")
            }
            return LiftSet(templateID: id, input: value, step: 0)
        }
        return try credited(lifts, context(totalsBefore), at: player.instant).total
    }

    // MARK: Runs, rows and rides

    /// An award of its own for each, which the server grades before the lifting
    /// and one after another, so what one brings can move a level for the next.
    /// `totals` are the player's once all of them are paid.
    private func distanceGains(_ blocks: [LiveWorkout.Block], isFinishing: Bool) throws -> (gains: Gains, totals: [Skill: SkillTotals]) {
        var gains = Gains(), totals = totalsBefore
        // The server sorts them by their place among the exercises it is sent,
        // read as text (`ActivityAwards.hevyRecordID`): "10" comes before "2".
        // Until the end, one not begun yet keeps its place, or beginning it
        // would change what the runs paid.
        let sent = blocks.filter { isFinishing ? $0.loggedCount > 0 : !$0.rows.isEmpty }.enumerated()
            .sorted { String($0.offset) < String($1.offset) }.map(\.element)
        for block in sent {
            guard let activity = exercises[block.templateID]?.activity else { continue }
            let logged = block.rows.compactMap { row in row.loggedAt.map { (row: row, loggedAt: $0) } }.sorted { $0.loggedAt < $1.loggedAt }
            // Warm-up laps are neither paid nor counted against the pace.
            let laps = logged.filter { !$0.row.set.isWarmUp }
            for lap in logged where lap.row.set.isWarmUp {
                gains.known.append(Gain(block: block.id, row: lap.row.id, isSum: false, isDistance: true, loggedAt: lap.loggedAt, xpBySkill: [:]))
            }
            guard !laps.isEmpty else { continue }
            guard let whole = try award(activity, for: laps.map(\.row.set), totals: totals) else {
                gains.waiting.formUnion(laps.map(\.row.id))
                continue
            }
            var before: [Skill: Double] = [:]
            for (index, lap) in laps.enumerated() {
                let after = index == laps.count - 1 ? whole.xpBySkill
                    : try award(activity, for: laps[...index].map(\.row.set), totals: totals)?.xpBySkill ?? [:]
                gains.known.append(Gain(block: block.id, row: lap.row.id, isSum: false, isDistance: true, loggedAt: lap.loggedAt,
                                        xpBySkill: after.less(before)))
                before = after
            }
            for skill in whole.xpBySkill.keys {
                let old = totals[skill] ?? SkillTotals(skill: skill, earned: 0, granted: 0), memory = whole.memory[skill] ?? 0
                totals[skill] = SkillTotals(skill: skill, earned: old.earned + whole.xpBySkill[skill]! - memory, granted: old.granted,
                                            decayed: old.decayed, muscleMemory: old.muscleMemory + memory)
            }
        }
        return (gains, totals)
    }

    /// The rows of one exercise added together, as the server adds them
    /// (`HevyActivityAdapter.rows`). Nil when it would refuse them: one has no
    /// time, or the pace is not a person's.
    private func award(_ activity: TrainExerciseFigures.Activity, for sets: [LoggedSet], totals: [Skill: SkillTotals]) throws
        -> (xpBySkill: [Skill: Double], memory: [Skill: Double])? {
        /// Nil if any of them has none.
        func sum(_ values: [Double?]) -> Double? { values.reduce(0) { total, value in total.flatMap { total in value.map { total + $0 } } } }
        guard let seconds = sum(sets.map(\.durationSeconds)) else { return nil }
        let base = try ActivityScoring.score(
            ActivityEvidence(activity: activity.type, source: .hevy, activeSeconds: seconds,
                             distanceMetres: activity.countsDistance ? sum(sets.map(\.distanceMetres)) : nil,
                             flexibilityMinutesEarlierToday: player.flexibilityMinutesEarlierToday), version: version).skillShares
        guard !base.isEmpty else { return nil }
        // No drink: that is for lifting, and is spent on it.
        let factor = (player.trainingMultiplier ?? 1) * (player.comebackMultiplier ?? 1) * player.energyMultiplier
        let graded = try WorkoutScoring.grade(baseXPBySkill: base, version: version, totalsBefore: totals, creditedMultiplier: factor,
                                              gear: player.skillGear?.multipliers(in: activity.type) ?? [:])
        let memory = graded.rawMuscleMemoryBonus.mapValues { $0 * factor }
        return (graded.progressionBeforeEnergy.mapValues { $0 * factor }.merging(memory, uniquingKeysWith: +), memory)
    }

    // MARK: The road

    /// The workout with every set still to do done as planned, in the order it
    /// would be asked for. One whose plan says too little to be done is taken out.
    func finished(_ workout: LiveWorkout, at instant: Date) -> LiveWorkout {
        var workout = workout
        // Never before a set already logged: the phone's clock may have moved.
        var loggedAt = workout.blocks.flatMap(\.rows).compactMap(\.loggedAt).reduce(instant, max)
        while let row = workout.current {
            loggedAt += 1
            if let entry = plannedEntry(row, in: workout), (try? workout.log(entry, at: loggedAt)) != nil { continue }
            workout.removeSet(row)
        }
        return workout
    }

    private func plannedEntry(_ reference: LiveWorkout.RowReference, in workout: LiveWorkout) -> LiveWorkout.Entry? {
        guard let block = workout.block(reference.block), let index = block.rows.firstIndex(where: { $0.id == reference.row }) else { return nil }
        let row = block.rows[index], exercise = exercises[block.templateID]
        let lastSets = exercise?.lastSets ?? []
        let last = LastTime.set(index, of: block.rows.map(\.set), in: lastSets) ?? lastSets.last
        switch exercise?.entryKind {
        case .distance:
            let metres = row.set.distanceMetres
            var seconds = row.set.durationSeconds ?? last?.durationSeconds ?? row.target?.durationSeconds
            // Last time's time is for last time's distance.
            if row.set.durationSeconds == nil, let time = last?.durationSeconds, let metres, let before = last?.distanceMetres, before > 0 {
                seconds = time * metres / before
            }
            return seconds.map { .distance(metres: metres, seconds: $0) }
        case .timed:
            return (row.set.durationSeconds ?? last?.durationSeconds).map { .hold(seconds: $0) }
        default:
            return row.set.repetitions.map { .repetitions($0) }
        }
    }

    /// The first two levels the gains reach, each placed inside the set that
    /// reaches it in proportion. A lap can take XP back, a slow one or one that
    /// makes the run long enough to train another skill, and with it a level.
    private func levels(_ gains: [Gain]) -> [Level] {
        var levels: [Level] = [], xp = 0.0, bySkill = totalsBefore.mapValues(\.total), reached = totalsBefore.mapValues(\.level)
        for gain in gains {
            for (skill, amount) in gain.xpBySkill {
                let before = bySkill[skill] ?? 0, after = before + amount
                bySkill[skill] = after
                while true {
                    let next = (reached[skill] ?? LevelCurve.minimumLevel) + 1, needed = Double(LevelCurve.xp(forLevel: next))
                    guard next <= LevelCurve.maximumLevel, after >= needed else { break }
                    levels.append(Level(skill: skill, level: next, at: xp + gain.xp * (needed - before) / amount))
                    reached[skill] = next
                }
                let lost = levels.filter { $0.skill == skill && Double(LevelCurve.xp(forLevel: $0.level)) > after }
                guard !lost.isEmpty else { continue }
                levels.removeAll { $0.skill == skill && Double(LevelCurve.xp(forLevel: $0.level)) > after }
                reached[skill]! -= lost.count
            }
            xp += gain.xp
            // Held at a smaller total now, so that is where it stands.
            levels = levels.map { Level(skill: $0.skill, level: $0.level, at: min($0.at, xp)) }
        }
        return Array(levels.sorted { ($0.at, $0.skill.rawValue, $0.level) < ($1.at, $1.skill.rawValue, $1.level) }.prefix(2))
    }
}

private extension [Skill: Double] {
    func less(_ other: Self) -> Self { merging(other.mapValues(-)) { $0 + $1 } }
}

extension [Skill: Double] {
    /// Always added in the same order. A dictionary has none, and the same figures
    /// added in another can differ in the last place, as if something had been earned.
    public var total: Double { Skill.allCases.reduce(0) { $0 + (self[$1] ?? 0) } }
}
