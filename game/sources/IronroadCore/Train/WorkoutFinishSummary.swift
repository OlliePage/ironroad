import Foundation

/// What only this device knows about the workout just saved, taken before the
/// draft is removed.
public struct WorkoutFinishSummary: Codable, Equatable, Sendable {
    public let workoutID: String
    public let title: String
    public let minutes: Int
    public let sets: Int
    /// What the same routine paid last time. Nil when there was none.
    public let lastXP: Double?
    public let setsBeaten: Int
    /// Those that fell short of last time's. Nil in one kept by an older build.
    public let setsShort: Int?
    /// The rows of the finish, from the top down.
    public let skills: [Skill]
    /// A run, row or ride inside it, which is paid as an award of its own.
    public let hasDistance: Bool
    public let rook: RookResult?
    public let rivalBody: OwnBody?
    public let rookStory: RookStory?
    public let rookWagerID: String?
    public let rookTerms: RookWager.Terms?
    public var hasRookMatch: Bool { rook != nil || rookWagerID != nil }

    /// Only the original account's accepted wager and workout can complete this summary.
    public func settled(with wager: RookWager) -> WorkoutFinishSummary? {
        guard let rookWagerID, wager.id == rookWagerID, workoutID == LoggedWorkouts.workoutID(for: wager.workoutID),
              rookTerms == wager.terms, let result = wager.rookResult(), rook == nil || rook == result else { return nil }
        return WorkoutFinishSummary(workoutID: workoutID, title: title, minutes: minutes, sets: sets, lastXP: lastXP,
            setsBeaten: setsBeaten, setsShort: setsShort, skills: skills, hasDistance: hasDistance,
            rook: result, rookStory: rookStory, rookWagerID: rookWagerID, rookTerms: rookTerms, improvedLift: improvedLift,
            rivalBody: rivalBody)
    }

    public let improvedLift: ImprovedLift?

    /// The set that beat last time. Describe a whole block only when every
    /// working set was logged with exactly the same weight and repetitions.
    public struct ImprovedLift: Codable, Equatable, Sendable {
        public let templateID, title, gain: String
        public let sets, reps: Int
        public let kilograms: Double

        fileprivate init?(_ block: LiveWorkout.Block, set: LoggedSet, gain: String) {
            guard set.kind == "normal", let kg = set.weightKilograms, kg > 0, kg <= LoggedWorkoutLimits.kilograms,
                  let reps = set.repetitions, (1...LoggedWorkoutLimits.repetitions).contains(reps) else { return nil }
            let working = block.rows.filter { !$0.set.isWarmUp }
            let same = working.allSatisfy {
                $0.loggedAt != nil && $0.set.kind == "normal" && $0.set.weightKilograms == kg && $0.set.repetitions == reps
            }
            templateID = block.templateID
            title = block.title
            self.gain = gain
            sets = same ? working.count : 1
            self.reps = reps
            kilograms = kg
        }
    }

    public init(workoutID: String, title: String, minutes: Int, sets: Int, lastXP: Double?, setsBeaten: Int, setsShort: Int? = nil,
                skills: [Skill], hasDistance: Bool, rook: RookResult? = nil, rookStory: RookStory? = nil,
                rookWagerID: String? = nil, rookTerms: RookWager.Terms? = nil, improvedLift: ImprovedLift? = nil,
                rivalBody: OwnBody? = nil) {
        self.workoutID = workoutID
        self.title = title
        self.minutes = minutes
        self.sets = sets
        self.lastXP = lastXP
        self.setsBeaten = setsBeaten
        self.setsShort = setsShort
        self.skills = skills
        self.hasDistance = hasDistance
        self.rook = rook
        self.rivalBody = rivalBody
        self.rookStory = rookStory
        self.rookWagerID = rookWagerID
        self.rookTerms = rookTerms
        self.improvedLift = improvedLift
    }

    /// A row that says what went up beside last time's has beaten it, and one that says what fell is short of it.
    /// Warm-ups are not counted.
    /// - Parameter figures: the ones the finish shows, where they are newer than the workout's own.
    public init(_ workout: LiveWorkout, finishedAt: Date, figures: TrainFiguresPayload? = nil) {
        let done = workout.blocks.filter { $0.loggedCount > 0 }
        let known = done.map { block in workout.figures.exercises.first { $0.templateID == block.templateID } }
        var beaten = 0, short = 0
        var improvement: ImprovedLift?
        for (block, exercise) in zip(done, known) {
            guard let exercise else { continue }
            let sets = block.rows.map(\.set)
            for i in sets.indices where block.rows[i].loggedAt != nil && !sets[i].isWarmUp {
                let last = LastTime.set(i, of: sets, in: exercise.lastSets)
                if let gain = SetComparison.line(sets[i], last: last, kind: exercise.entryKind) {
                    beaten += 1
                    if beaten == 1, workout.rookMatch?.accepted == true, exercise.entryKind == .weighted {
                        improvement = ImprovedLift(block, set: sets[i], gain: gain)
                    }
                }
                if SetComparison.fall(sets[i], last: last, kind: exercise.entryKind) != nil { short += 1 }
            }
        }
        let seconds = workout.endedAt(finishedAt: finishedAt).timeIntervalSince(workout.startedAt(finishedAt: finishedAt))
        self.init(
            workoutID: LoggedWorkouts.workoutID(for: workout.id.uuidString.lowercased()), title: workout.title,
            minutes: max(1, Int((seconds / 60).rounded())), sets: workout.setsDone, lastXP: workout.lastXP,
            setsBeaten: beaten, setsShort: short,
            skills: Self.order(workout, figures ?? workout.figures), hasDistance: known.contains { $0?.entryKind == .distance },
            rook: workout.rookResult(), rookStory: RookStory(workout), rookWagerID: workout.rookWagerID,
            rookTerms: workout.rookAgreement?.validTerms, improvedLift: beaten == 1 && short == 0 ? improvement : nil,
            rivalBody: workout.rookMatch?.accepted == true ? workout.rivalBody : nil)
    }

    /// How much more it paid than last time, or how much less, for a workout of `total`. Nil the first time, and with a
    /// run in it, because last time's figure is of the lifts alone.
    public func gainOnLastTime(total: Double) -> Int? { hasDistance ? nil : WorkoutPourPlan.gainOnLastTime(total: total, last: lastXP) }

    /// The skills in the order the workout came to them: down its exercises, and
    /// each one's largest share first. A run, ride or row has no share here.
    public static func order(_ workout: LiveWorkout, _ figures: TrainFiguresPayload) -> [Skill] {
        var seen: Set<Skill> = []
        return workout.blocks.filter { $0.loggedCount > 0 }.flatMap { block in
            (figures.exercises.first { $0.templateID == block.templateID }?.shares ?? [])
                .sorted { $0.share > $1.share }.compactMap { Skill(rawValue: $0.skill) }
        }.filter { seen.insert($0).inserted }
    }
}

/// The small prizes under the skills. One that was not won is left out, but sets that fell short of last time are told.
public enum FinishTile: Equatable, Sendable {
    /// The one record of the workout. The weight is the set's own.
    case record(name: String, kind: LiftRecordKind, figure: Double, weightKilograms: Double, load: LiftLoadKind = .load)
    /// `FinishRecordGroup` lists them.
    case records(count: Int)
    /// From a server that says only which one-rep maxes went up.
    case bests(count: Int)
    case kinetics(Int64)
    /// How many sets beat last time's, and how many fell short of it.
    case setsBeaten(Int, short: Int = 0)

    public static func tiles(_ outcome: WorkoutOutcomePayload, detail: WorkoutDetailPayload?,
                             summary: WorkoutFinishSummary?) -> [FinishTile] {
        var tiles: [FinishTile] = []
        if detail?.records != nil {
            let groups = FinishRecordGroup.groups(detail), count = groups.reduce(0) { $0 + $1.records.count }
            if count == 1, let only = groups.first, let record = only.records.first {
                tiles.append(.record(name: only.name, kind: record.kind, figure: record.figure, weightKilograms: record.weightKilograms,
                                     load: record.load))
            } else if count > 1 {
                tiles.append(.records(count: count))
            }
        } else if let bests = detail?.presentableNewBests, let only = bests.first {
            tiles.append(bests.count > 1 ? .bests(count: bests.count)
                : .record(name: only.exercise.title, kind: .oneRepMax, figure: only.best.estimatedOneRepMaxKilograms,
                          weightKilograms: only.best.weightKilograms))
        }
        if let forged = outcome.kinetics?.forged, forged > 0 { tiles.append(.kinetics(forged)) }
        // The server's count is the one its list of worse sets goes by.
        let beaten = detail?.comparison?.setsBeaten ?? summary?.setsBeaten ?? 0
        let short = detail?.comparison?.setsShort ?? summary?.setsShort ?? 0
        if beaten + short > 0 { tiles.append(.setsBeaten(beaten, short: short)) }
        return tiles
    }
}

/// The records of one lift in the workout just saved, for the list under the
/// prizes, and in the same place what fell short of last time and what was left
/// out. In the order the exercises were done, and of importance within one.
public struct FinishRecordGroup: Equatable, Sendable, Identifiable {
    public struct Record: Equatable, Sendable {
        public let kind: LiftRecordKind
        /// Kilograms, or repetitions for `mostReps`.
        public let figure: Double
        /// The set it was won with.
        public let weightKilograms: Double
        public let load: LiftLoadKind

        public init(kind: LiftRecordKind, figure: Double, weightKilograms: Double, load: LiftLoadKind = .load) {
            self.load = load
            self.kind = kind
            self.figure = figure
            self.weightKilograms = weightKilograms
        }
    }

    public let id: Int
    /// The exercise as the workout names it.
    public let name: String
    public var records: [Record]
    public var worse: [WorkoutComparison.WorseSet]
    public var leftOut: LeftOutLift?

    public init(id: Int, name: String, records: [Record] = [], worse: [WorkoutComparison.WorseSet] = [], leftOut: LeftOutLift? = nil) {
        self.id = id
        self.name = name
        self.records = records
        self.worse = worse
        self.leftOut = leftOut
    }

    static func groups(_ detail: WorkoutDetailPayload?) -> [FinishRecordGroup] {
        guard let detail else { return [] }
        let won = Dictionary(grouping: detail.presentableRecords, by: \.exerciseIndex)
        return detail.exercises.compactMap { exercise in
            guard let own = won[exercise.index] else { return nil }
            return FinishRecordGroup(id: exercise.index, name: exercise.title, records: LiftRecordKind.allCases.compactMap { kind in
                own.first { $0.knownKind == kind }.map { .init(kind: kind, figure: $0.figure, weightKilograms: $0.weightKilograms, load: $0.load) }
            })
        }
    }

    /// No record where there is only one, whose tile says all of it. Every set that fell short, and everything left out.
    public static func list(_ detail: WorkoutDetailPayload?) -> [FinishRecordGroup] {
        let won = groups(detail), records = won.reduce(0) { $0 + $1.records.count } > 1 ? won : []
        return merged(records, detail)
    }

    /// Only what fell short and what was left out, for the workout's page in the Log and the Watch.
    public static func shortfalls(_ detail: WorkoutDetailPayload?) -> [FinishRecordGroup] { merged([], detail) }

    private static func merged(_ records: [FinishRecordGroup], _ detail: WorkoutDetailPayload?) -> [FinishRecordGroup] {
        guard let detail, let comparison = detail.comparison else { return records }
        let worse = Dictionary(grouping: comparison.worse ?? [], by: \.exerciseIndex)
        var left = comparison.leftOut ?? []
        var groups = detail.exercises.compactMap { exercise -> FinishRecordGroup? in
            var group = records.first { $0.id == exercise.index } ?? FinishRecordGroup(id: exercise.index, name: exercise.title)
            group.worse = worse[exercise.index] ?? []
            // Of one done in two places, once.
            if let place = left.firstIndex(where: { $0.templateID == exercise.templateID }) { group.leftOut = left.remove(at: place) }
            return group.records.isEmpty && group.worse.isEmpty && group.leftOut == nil ? nil : group
        }
        let next = (detail.exercises.map(\.index).max() ?? -1) + 1
        groups += left.enumerated().map { FinishRecordGroup(id: next + $0.offset, name: $0.element.title, leftOut: $0.element) }
        return groups
    }
}

/// A run, ride or row inside the workout. It is paid by itself, so its XP is in
/// neither the result's total nor the rows.
public struct FinishExtraLine: Equatable, Sendable {
    public let title: String
    public let xp: Double
    /// The exercise it was logged as, for its drawing.
    public let templateID: String?

    public init(title: String, xp: Double, templateID: String? = nil) {
        self.title = title
        self.xp = xp
        self.templateID = templateID
    }

    public static func lines(_ detail: WorkoutDetailPayload?) -> [FinishExtraLine] {
        (detail?.activities ?? []).compactMap { activity in
            let xp = activity.credited.reduce(0) { $0 + $1.xp }
            let exercise = detail?.exercises.first { $0.index == activity.hevyExerciseIndex }
            return xp >= 1 ? FinishExtraLine(title: activity.title, xp: xp, templateID: exercise?.templateID) : nil
        }
    }
}
