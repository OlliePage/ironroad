import Foundation

/// The four records a weighted lift has, in order of importance.
public enum LiftRecordKind: String, Codable, Sendable, CaseIterable {
    case oneRepMax, heaviestWeight, mostReps, biggestSet
}

/// A set as the records see it.
public struct LiftRecordSet: Sendable, Equatable {
    /// Hevy's set type: "normal", "warmup", "failure" or "dropset".
    public let type: String
    public let weightKilograms: Double?
    public let repetitions: Double?

    public init(type: String, weightKilograms: Double?, repetitions: Double?) {
        self.type = type
        self.weightKilograms = weightKilograms
        self.repetitions = repetitions
    }

    var canHoldRecord: Bool { counted != nil }

    /// Its figures, or nil for one that can neither win a record nor hold one:
    /// a warm-up, or a set with no weight or no repetitions.
    fileprivate var counted: (weight: Double, repetitions: Double, oneRepMax: Double, total: Double)? {
        guard type != "warmup", let weight = weightKilograms, let repetitions, weight > 0, repetitions > 0,
              let oneRepMax = LiftRecordRules.oneRepMax(weightKilograms: weight, repetitions: repetitions),
              (weight * repetitions * 100).isFinite else { return nil }
        return (weight, repetitions, oneRepMax, weight * repetitions)
    }
}

/// What a set has to beat: the best a lift has seen, for every version of it.
public struct LiftRecordMarks: Codable, Sendable, Equatable {
    public struct Repetitions: Codable, Sendable, Equatable {
        public let weightKilograms: Double
        public let repetitions: Double

        public init(weightKilograms: Double, repetitions: Double) {
            self.weightKilograms = weightKilograms
            self.repetitions = repetitions
        }
    }

    /// Shared by every version of the movement, so a barbell set raises the
    /// marks of the dumbbells later in the same workout.
    public let group: String
    public private(set) var oneRepMaxKilograms: Double
    public private(set) var heaviestKilograms: Double
    /// The most at each weight ever lifted, heaviest first.
    public private(set) var repetitions: [Repetitions]
    public private(set) var biggestSetKilograms: Double

    /// Nil when no set can hold a record: a lift done for the first time wins nothing.
    public init?(group: String, sets: [LiftRecordSet]) {
        self.group = group
        (oneRepMaxKilograms, heaviestKilograms, repetitions, biggestSetKilograms) = (0, 0, [], 0)
        for set in sets { take(set) }
        if repetitions.isEmpty { return nil }
    }

    /// Before a lift's first set, when anything at all is its best.
    init(beforeTheFirst group: String) {
        self.group = group
        (oneRepMaxKilograms, heaviestKilograms, repetitions, biggestSetKilograms) = (0, 0, [], 0)
    }

    public mutating func take(_ set: LiftRecordSet) {
        guard let set = set.counted else { return }
        oneRepMaxKilograms = max(oneRepMaxKilograms, set.oneRepMax)
        heaviestKilograms = max(heaviestKilograms, set.weight)
        biggestSetKilograms = max(biggestSetKilograms, set.total)
        if let same = repetitions.firstIndex(where: { LiftRecordRules.agree($0.weightKilograms, set.weight) }) {
            guard set.repetitions > repetitions[same].repetitions else { return }
            repetitions[same] = Repetitions(weightKilograms: repetitions[same].weightKilograms, repetitions: set.repetitions)
        } else {
            let place = repetitions.firstIndex { $0.weightKilograms < set.weight } ?? repetitions.endIndex
            repetitions.insert(Repetitions(weightKilograms: set.weight, repetitions: set.repetitions), at: place)
        }
    }

    /// The most ever done at this weight or a heavier one. Nil for a weight
    /// never lifted before: that has no count to beat.
    fileprivate func mostRepetitions(at weight: Double) -> Double? {
        guard repetitions.contains(where: { LiftRecordRules.agree($0.weightKilograms, weight) }) else { return nil }
        return repetitions.filter { $0.weightKilograms > weight || LiftRecordRules.agree($0.weightKilograms, weight) }.map(\.repetitions).max()
    }
}

/// One record a set beat.
public struct LiftRecordHit: Sendable, Equatable {
    public let kind: LiftRecordKind
    public let weightKilograms: Double
    public let repetitions: Double
    /// Kilograms, or repetitions for `mostReps`.
    public let figure: Double
    public let previous: Double
}

/// The one rule for every record, on the server and on the phone.
public enum LiftRecordRules {
    /// The Log's own estimate, to 0.1 kg. One repetition is the weight itself.
    public static func oneRepMax(weightKilograms: Double, repetitions: Double) -> Double? {
        let estimate = repetitions == 1 ? weightKilograms
            : weightKilograms * (1 + repetitions / LiftingXP.Constants.default.epleyRepetitionDivisor)
        let rounded = (estimate * 10).rounded() / 10
        return weightKilograms > 0 && repetitions > 0 && rounded.isFinite && rounded > 0 ? rounded : nil
    }

    /// The records `set` beats, in order of importance. A tie beats nothing.
    public static func hits(_ set: LiftRecordSet, against marks: LiftRecordMarks) -> [LiftRecordHit] {
        guard let set = set.counted else { return [] }
        func hit(_ kind: LiftRecordKind, _ figure: Double, over previous: Double?) -> LiftRecordHit? {
            guard let previous, figure > previous, !agree(figure, previous) else { return nil }
            return LiftRecordHit(kind: kind, weightKilograms: set.weight, repetitions: set.repetitions, figure: figure, previous: previous)
        }
        return [hit(.oneRepMax, set.oneRepMax, over: marks.oneRepMaxKilograms), hit(.heaviestWeight, set.weight, over: marks.heaviestKilograms),
                hit(.mostReps, set.repetitions, over: marks.mostRepetitions(at: set.weight)),
                hit(.biggestSet, set.total, over: marks.biggestSetKilograms)].compactMap(\.self)
    }

    /// The fewest repetitions at this weight that beat the best one-rep max, or
    /// nil when even the last on the strip does not.
    public static func rosetteRepetitions(weightKilograms: Double, marks: LiftRecordMarks, through: Int) -> Int? {
        guard through >= 1 else { return nil }
        return (1...through).first { count in
            oneRepMax(weightKilograms: weightKilograms, repetitions: Double(count)).map { $0 > marks.oneRepMaxKilograms && !agree($0, marks.oneRepMaxKilograms) } ?? false
        }
    }

    /// Of a routine's working sets, the record nearest to what it asks for: at
    /// least 3 repetitions, and at most 2 more than the set's own. Of two as
    /// near, the earlier. Nil when none is.
    public static func inReach(_ sets: [PlannedSet]) -> TrainRecordInReach? {
        let reachable = sets.compactMap { set -> (far: Int, record: TrainRecordInReach)? in
            guard let count = rosetteRepetitions(weightKilograms: set.weightKilograms, marks: set.marks, through: set.repetitions + 2),
                  count >= 3 else { return nil }
            return (abs(count - set.repetitions), TrainRecordInReach(templateID: set.templateID, title: set.title,
                                                                     weightKilograms: set.weightKilograms, repetitions: count))
        }
        // `min` keeps the first of equals.
        return reachable.min { $0.far < $1.far }?.record
    }

    /// A set a routine asks for, and what its lift has to beat.
    public struct PlannedSet: Sendable {
        public let templateID: String
        public let title: String
        public let weightKilograms: Double
        public let repetitions: Int
        public let marks: LiftRecordMarks

        public init(templateID: String, title: String, weightKilograms: Double, repetitions: Int, marks: LiftRecordMarks) {
            self.templateID = templateID
            self.title = title
            self.weightKilograms = weightKilograms
            self.repetitions = repetitions
            self.marks = marks
        }
    }

    /// The same figure, to 0.01.
    static func agree(_ one: Double, _ other: Double) -> Bool { (one * 100).rounded() == (other * 100).rounded() }
}
