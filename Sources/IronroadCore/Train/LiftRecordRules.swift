import Foundation

/// The four records a weighted lift has, in order of importance. A lift done
/// with the body and a weight has the first three: its biggest set would have
/// to count the body, which is never shown.
public enum LiftRecordKind: String, Codable, Sendable, CaseIterable {
    case oneRepMax, heaviestWeight, mostReps, biggestSet
}

/// A set as the records see it.
public struct LiftRecordSet: Sendable, Equatable {
    /// Hevy's set type: "normal", "warmup", "failure" or "dropset".
    public let type: String
    /// As it was typed: 20 for 20 kg of help.
    public let weightKilograms: Double?
    public let repetitions: Double?
    public let load: LiftLoadKind

    public init(type: String, weightKilograms: Double?, repetitions: Double?, load: LiftLoadKind = .load) {
        self.type = type
        self.weightKilograms = weightKilograms
        self.repetitions = repetitions
        self.load = load
    }

    func canHoldRecord(body: Double?) -> Bool { counted(body: body) != nil }

    /// Its figures, or nil for one that can neither win a record nor hold one:
    /// a warm-up, a set with no weight or no repetitions, and one whose weight
    /// is beside a body that nobody has weighed.
    fileprivate func counted(body: Double?) -> (weight: Double, repetitions: Double, oneRepMax: Double, total: Double?)? {
        guard type != "warmup", let typed = weightKilograms, let repetitions, typed > 0, repetitions > 0, (load == .load) == (body == nil),
              let oneRepMax = LiftRecordRules.oneRepMax(signedKilograms: load.signed(typed), repetitions: repetitions, body: body),
              (typed * repetitions * 100).isFinite else { return nil }
        return (load.signed(typed), repetitions, oneRepMax, load == .load ? typed * repetitions : nil)
    }
}

extension LiftLoadKind {
    /// The harder the higher: a weight added counts up from the body alone, and
    /// help counts down from it, so less help beats more.
    public func signed(_ kilograms: Double) -> Double { self == .assisted ? -kilograms : kilograms }
}

extension LiftEntryKind {
    /// How its weight stands to the records. Nil for a lift that can have none.
    public var recordLoad: LiftLoadKind? {
        switch self {
        case .weighted: .load
        case .weightedBodyweight: .added
        case .assisted: .assisted
        case .bodyweight, .timed, .distance: nil
        }
    }
}

/// What a set has to beat: the best a lift has seen, for every version of it.
/// Of a lift done with the body, every weight in here is what was added to the
/// body, and below nothing what helped it.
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
    /// Nought for a lift done with the body, which has no such record.
    public private(set) var biggestSetKilograms: Double
    /// Of a lift done with the body, the player's weight that every set in here
    /// was worked out with. One weight for them all, or getting on the scales
    /// would be a record. Nil for any other lift, and never shown.
    public let bodyKilograms: Double?

    /// Nil when no set can hold a record: a lift done for the first time wins nothing.
    public init?(group: String, sets: [LiftRecordSet], bodyKilograms: Double? = nil) {
        self.init(beforeTheFirst: group, bodyKilograms: bodyKilograms)
        for set in sets { take(set) }
        if repetitions.isEmpty { return nil }
    }

    /// Before a lift's first set, when anything at all is its best. These are
    /// not to be sent: JSON has no figure for less than any help.
    init(beforeTheFirst group: String, bodyKilograms: Double? = nil) {
        self.group = group
        self.bodyKilograms = bodyKilograms
        let nothing = bodyKilograms == nil ? 0 : -Double.infinity
        (oneRepMaxKilograms, heaviestKilograms, repetitions, biggestSetKilograms) = (nothing, nothing, [], 0)
    }

    public mutating func take(_ set: LiftRecordSet) {
        guard let set = set.counted(body: bodyKilograms) else { return }
        oneRepMaxKilograms = max(oneRepMaxKilograms, set.oneRepMax)
        heaviestKilograms = max(heaviestKilograms, set.weight)
        biggestSetKilograms = max(biggestSetKilograms, set.total ?? 0)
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
    public let load: LiftLoadKind
    /// The set's, by `LiftLoadKind.signed`: below nothing for help.
    public let weightKilograms: Double
    public let repetitions: Double
    /// Kilograms as `weightKilograms` has them, or repetitions for `mostReps`.
    public let figure: Double
    public let previous: Double
}

/// The one rule for every record, on the server and on the phone.
public enum LiftRecordRules {
    /// The Log's own estimate, to 0.1 kg. One repetition is the weight itself.
    public static func oneRepMax(weightKilograms: Double, repetitions: Double) -> Double? {
        oneRepMax(signedKilograms: weightKilograms, repetitions: repetitions, body: nil)
    }

    /// The same with the body in it: the estimate is of the two together, and
    /// the figure is what of it is beside the body. 10 kg added to 82 kg, eight
    /// times, is 116.5 kg once, which is 34.5 kg added.
    static func oneRepMax(signedKilograms: Double, repetitions: Double, body: Double?) -> Double? {
        let lifted = signedKilograms + (body ?? 0)
        let estimate = repetitions == 1 ? signedKilograms
            : lifted * (1 + repetitions / LiftingXP.Constants.default.epleyRepetitionDivisor) - (body ?? 0)
        let rounded = (estimate * 10).rounded() / 10
        return lifted > 0 && repetitions > 0 && rounded.isFinite && (rounded > 0 || body != nil) ? rounded : nil
    }

    /// The records `set` beats, in order of importance. A tie beats nothing.
    public static func hits(_ set: LiftRecordSet, against marks: LiftRecordMarks) -> [LiftRecordHit] {
        let load = set.load
        guard let set = set.counted(body: marks.bodyKilograms) else { return [] }
        func hit(_ kind: LiftRecordKind, _ figure: Double?, over previous: Double?) -> LiftRecordHit? {
            guard let figure, let previous, figure > previous, !agree(figure, previous) else { return nil }
            return LiftRecordHit(kind: kind, load: load, weightKilograms: set.weight, repetitions: set.repetitions, figure: figure, previous: previous)
        }
        return [hit(.oneRepMax, set.oneRepMax, over: marks.oneRepMaxKilograms), hit(.heaviestWeight, set.weight, over: marks.heaviestKilograms),
                hit(.mostReps, set.repetitions, over: marks.mostRepetitions(at: set.weight)),
                hit(.biggestSet, set.total, over: marks.biggestSetKilograms)].compactMap(\.self)
    }

    /// The fewest repetitions at this weight that beat the best one-rep max, or
    /// nil when even the last on the strip does not.
    public static func rosetteRepetitions(weightKilograms: Double, load: LiftLoadKind = .load, marks: LiftRecordMarks, through: Int) -> Int? {
        guard through >= 1 else { return nil }
        return (1...through).first { count in
            hits(LiftRecordSet(type: "normal", weightKilograms: weightKilograms, repetitions: Double(count), load: load), against: marks)
                .first?.kind == .oneRepMax
        }
    }

    /// Of a routine's working sets, the record nearest to what it asks for: at
    /// least 3 repetitions, and at most 2 more than the set's own. Of two as
    /// near, the earlier. Nil when none is.
    public static func inReach(_ sets: [PlannedSet]) -> TrainRecordInReach? {
        let reachable = sets.compactMap { set -> (far: Int, record: TrainRecordInReach)? in
            guard let count = rosetteRepetitions(weightKilograms: set.weightKilograms, load: set.load, marks: set.marks, through: set.repetitions + 2),
                  count >= 3 else { return nil }
            return (abs(count - set.repetitions), TrainRecordInReach(templateID: set.templateID, title: set.title,
                                                                     weightKilograms: set.weightKilograms, repetitions: count, load: set.load))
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
        public let load: LiftLoadKind
        public let marks: LiftRecordMarks

        public init(templateID: String, title: String, weightKilograms: Double, repetitions: Int, load: LiftLoadKind = .load,
                    marks: LiftRecordMarks) {
            self.load = load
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
