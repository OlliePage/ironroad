import Foundation

/// How a workout stands beside the last one, both ways: what it paid, each set that fell short of last time's, what was
/// planned and not done, and a run that stopped before its target. The server works it out as the Log is read. Nothing
/// is said of a workout with none before it.
///
/// Ollie, 29 December 2026: an app that shows only the wins "hides the fact of losing, which is just a true infraction".
public struct WorkoutComparison: Codable, Sendable, Equatable {
    /// One set below last time's, with both figures.
    public struct WorseSet: Codable, Sendable, Equatable {
        public let exerciseIndex: Int
        public let title: String
        /// As the set table counts it. Nil for a drop set, which has none.
        public let number: Int?
        public let kind: LiftEntryKind
        public let now: LoggedSet
        public let last: LoggedSet

        public init(exerciseIndex: Int, title: String, number: Int?, kind: LiftEntryKind, now: LoggedSet, last: LoggedSet) {
            self.exerciseIndex = exerciseIndex
            self.title = title
            self.number = number
            self.kind = kind
            self.now = now
            self.last = last
        }
    }

    /// One exercise of a workout, with the sets it had the time before. None for the first time.
    public struct Exercise: Sendable, Equatable {
        public let index: Int
        public let title: String
        public let kind: LiftEntryKind
        public let sets: [LoggedSet]
        public let last: [LoggedSet]

        public init(index: Int, title: String, kind: LiftEntryKind, sets: [LoggedSet], last: [LoggedSet]) {
            self.index = index
            self.title = title
            self.kind = kind
            self.sets = sets
            self.last = last
        }
    }

    /// XP more than the same routine paid last time, or less, below nought. Nil the first time.
    public var gain: Int?
    /// When that was.
    public var lastEndedAt: Date?
    public var setsBeaten: Int
    public var setsShort: Int
    /// Working sets done, and those with the ones left out. Nil where nothing was left out, or nobody knows.
    public var setsDone: Int?
    public var setsPlanned: Int?
    public var stopped: StoppedShort?
    /// Nil in the Log's list, which has only the counts.
    public var worse: [WorseSet]?
    public var leftOut: [LeftOutLift]?

    public init(gain: Int? = nil, lastEndedAt: Date? = nil, setsBeaten: Int = 0, setsShort: Int = 0, setsDone: Int? = nil,
                setsPlanned: Int? = nil, stopped: StoppedShort? = nil, worse: [WorseSet]? = nil, leftOut: [LeftOutLift]? = nil) {
        self.gain = gain
        self.lastEndedAt = lastEndedAt
        self.setsBeaten = setsBeaten
        self.setsShort = setsShort
        self.setsDone = setsDone
        self.setsPlanned = setsPlanned
        self.stopped = stopped
        self.worse = worse
        self.leftOut = leftOut
    }

    /// By the rule of the workout's own page (`SetComparison`), so that the Log says what the finish said.
    public init(exercises: [Exercise], leftOut: [LeftOutLift] = [], gain: Int? = nil, lastEndedAt: Date? = nil) {
        var worse: [WorseSet] = [], beaten = 0
        for exercise in exercises where !exercise.last.isEmpty {
            let marks = SetComparison.numbers(exercise.sets.map(\.kind))
            for (index, set) in exercise.sets.enumerated() where !set.isWarmUp {
                let last = LastTime.set(index, of: exercise.sets, in: exercise.last)
                if SetComparison.line(set, last: last, kind: exercise.kind) != nil { beaten += 1 }
                guard let last, SetComparison.fall(set, last: last, kind: exercise.kind) != nil else { continue }
                worse.append(WorseSet(exerciseIndex: exercise.index, title: exercise.title, number: marks[index], kind: exercise.kind,
                                      now: set, last: last))
            }
        }
        let left = leftOut.filter { $0.sets > 0 }, done = LiveWorkout.countedSets(exercises.flatMap(\.sets))
        self.init(gain: gain, lastEndedAt: gain == nil ? nil : lastEndedAt, setsBeaten: beaten, setsShort: worse.count,
                  setsDone: left.isEmpty ? nil : done, setsPlanned: left.isEmpty ? nil : done + left.reduce(0) { $0 + $1.sets },
                  worse: worse.isEmpty ? nil : worse, leftOut: left.isEmpty ? nil : left)
    }

    /// Nothing at all to say.
    public var isEmpty: Bool { gain == nil && setsBeaten == 0 && setsShort == 0 && setsPlanned == nil && stopped == nil }

    /// As the Log's list has it.
    public var counts: WorkoutComparison {
        var counts = self
        (counts.worse, counts.leftOut) = (nil, nil)
        return counts
    }
}

/// An exercise with working sets that were planned at START and not done.
public struct LeftOutLift: Codable, Sendable, Equatable {
    public let templateID: String
    public let title: String
    public let done: Int
    public let planned: Int
    /// How many were left out.
    public var sets: Int { max(0, planned - done) }

    public init(templateID: String, title: String, done: Int, planned: Int) {
        self.templateID = templateID
        self.title = title
        self.done = done
        self.planned = planned
    }

    /// The most sets one exercise can have been planned to have: it may be in the workout in every place there is.
    static let most = LoggedWorkoutLimits.exercises * LoggedWorkoutLimits.setsPerExercise
    var isPossible: Bool { !templateID.isEmpty && done >= 0 && done < planned && planned <= Self.most }
}

/// A run, a row or a ride that ended before the distance or the time set for it.
public struct StoppedShort: Codable, Sendable, Equatable {
    public let activity: ActivityType
    /// Metres, or seconds.
    public let done: Double
    public let target: Double
    public let isTime: Bool

    /// Nil where it got there, and with no target. A distance is held to the metres the player reads: ten of a run,
    /// and one of a row.
    public init?(_ activity: ActivityType, target: WorkoutTarget, metres: Double?, activeSeconds: Double) {
        let step: Double
        switch target {
        case .none: return nil
        case .seconds(let seconds): (done, self.target, isTime, step) = (activeSeconds, seconds, true, 1)
        case .metres(let planned): (done, self.target, isTime, step) = (metres ?? 0, planned, false, activity == .rowing ? 1 : 10)
        }
        self.activity = activity
        func steps(_ value: Double) -> Double { (max(0, value) / step + 1e-6).rounded(.down) }
        guard steps(done) < steps(self.target) else { return nil }
    }
}
