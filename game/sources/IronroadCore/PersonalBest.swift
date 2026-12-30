import Foundation

/// Read-time evidence from a complete history, separate from XP and rolling effort records.
public struct WorkoutNewBestPayload: Codable, Sendable, Equatable {
    public let key: String
    public let name: String
    public let skill: Skill
    public let templateID: String
    public let exerciseIndex: Int
    public let setIndex: Int
    public let weightKilograms: Double
    public let repetitions: Double
    public var previousEstimatedOneRepMaxKilograms: Double
    public let estimatedOneRepMaxKilograms: Double
    public let ruleVersion: Int
    public let provenance: String
    /// The variant as logged. The movement name can cover several different templates.
    public let exerciseTitle: String?

    public init(key: String, name: String, skill: Skill, templateID: String, exerciseIndex: Int,
                setIndex: Int, weightKilograms: Double, repetitions: Double,
                previousEstimatedOneRepMaxKilograms: Double, estimatedOneRepMaxKilograms: Double,
                exerciseTitle: String? = nil) {
        self.key = key
        self.name = name
        self.skill = skill
        self.templateID = templateID
        self.exerciseIndex = exerciseIndex
        self.setIndex = setIndex
        self.weightKilograms = weightKilograms
        self.repetitions = repetitions
        self.previousEstimatedOneRepMaxKilograms = previousEstimatedOneRepMaxKilograms
        self.estimatedOneRepMaxKilograms = estimatedOneRepMaxKilograms
        self.ruleVersion = 1
        self.provenance = "computedFromCompleteHistory"
        self.exerciseTitle = exerciseTitle?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false ? exerciseTitle : nil
    }
    /// Fail closed for future, partial or malformed evidence without rewriting it.
    /// This validates presentation facts; it never awards or recomputes XP/history.
    public var isPresentationEligible: Bool {
        guard ruleVersion == 1, provenance == "computedFromCompleteHistory", skill.isLifting,
              [key, name, templateID].allSatisfy({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }),
              exerciseIndex >= 0, setIndex >= 0,
              weightKilograms.isFinite, weightKilograms > 0,
              repetitions.isFinite, repetitions > 0,
              previousEstimatedOneRepMaxKilograms.isFinite, previousEstimatedOneRepMaxKilograms > 0,
              estimatedOneRepMaxKilograms.isFinite, estimatedOneRepMaxKilograms > 0 else { return false }
        let previous = previousEstimatedOneRepMaxKilograms * 10
        let current = estimatedOneRepMaxKilograms * 10
        return previous.isFinite && current.isFinite && current.rounded() > previous.rounded()
    }

}

/// One new best the phone may show, joined to the exercise and the set that made it.
public struct PresentableNewBest: Sendable, Equatable, Identifiable {
    public let best: WorkoutNewBestPayload
    public let exercise: WorkoutExercisePayload
    public let set: WorkoutSetPayload

    public var id: String { "\(best.skill.rawValue)|\(best.key)" }

    /// The difference between the two figures as printed, to one decimal place.
    public var gainKilograms: Double {
        let new = (best.estimatedOneRepMaxKilograms * 10).rounded()
        let previous = (best.previousEstimatedOneRepMaxKilograms * 10).rounded()
        return (new - previous) / 10
    }
}

public extension WorkoutDetailPayload {
    /// The bests this page may show, in the order the exercises were done.
    /// Whether the set was scored is no part of it: a custom exercise never
    /// scores, and the best it sets counts like any other.
    var presentableNewBests: [PresentableNewBest] {
        guard detailsAvailable, frozenOriginal != true, sourceRemoved != true else { return [] }
        return (newBests ?? []).compactMap(presentable)
            .sorted { $0.exercise.index < $1.exercise.index }
    }

    func presentableNewBest(forExercise index: Int) -> PresentableNewBest? {
        presentableNewBests.first { $0.exercise.index == index }
    }

    private func presentable(_ best: WorkoutNewBestPayload) -> PresentableNewBest? {
        guard best.isPresentationEligible,
              let exercise = exercises.first(where: { $0.index == best.exerciseIndex }),
              exercise.templateID == best.templateID,
              let set = exercise.sets.first(where: { $0.index == best.setIndex }),
              set.type != "warmup",
              set.weightKilograms == best.weightKilograms,
              set.repetitions == best.repetitions else { return nil }
        return PresentableNewBest(best: best, exercise: exercise, set: set)
    }
}

/// A record a workout set, of any of the four kinds. The kind is text, so an
/// app that does not know a later one leaves it out rather than losing the page.
public struct WorkoutRecordPayload: Codable, Sendable, Equatable {
    public let kind: String
    public let key: String
    public let name: String
    public let skill: Skill
    public let templateID: String
    public let exerciseIndex: Int
    public let setIndex: Int
    public let weightKilograms: Double
    public let repetitions: Double
    /// Kilograms, or repetitions for `mostReps`. The previous one is what stood before the workout.
    /// Of a lift done with the body, what was added to it, or below nothing what helped.
    public let figure: Double
    public let previousFigure: Double
    /// Nil for a plain weight, and from a server that had records for no other.
    public let loadKind: LiftLoadKind?
    public var load: LiftLoadKind { loadKind ?? .load }

    public init(kind: String, key: String, name: String, skill: Skill, templateID: String, exerciseIndex: Int, setIndex: Int,
                weightKilograms: Double, repetitions: Double, figure: Double, previousFigure: Double, load: LiftLoadKind = .load) {
        loadKind = load == .load ? nil : load
        self.kind = kind
        self.key = key
        self.name = name
        self.skill = skill
        self.templateID = templateID
        self.exerciseIndex = exerciseIndex
        self.setIndex = setIndex
        self.weightKilograms = weightKilograms
        self.repetitions = repetitions
        self.figure = figure
        self.previousFigure = previousFigure
    }

    public var knownKind: LiftRecordKind? { LiftRecordKind(rawValue: kind) }
}

public extension WorkoutDetailPayload {
    /// The records this page may show, in the order the exercises were done:
    /// kinds this app knows, with figures it can print and a set that is here.
    var presentableRecords: [WorkoutRecordPayload] {
        guard detailsAvailable, frozenOriginal != true, sourceRemoved != true else { return [] }
        return (records ?? []).filter { record in
            record.knownKind != nil && record.figure.isFinite && record.previousFigure.isFinite
                && (record.previousFigure > 0 || record.load != .load) && record.figure > record.previousFigure
                && exercises.contains { exercise in
                    exercise.index == record.exerciseIndex && exercise.templateID == record.templateID && exercise.sets.contains {
                        $0.index == record.setIndex && $0.type != "warmup"
                            && $0.weightKilograms == record.weightKilograms && $0.repetitions == record.repetitions
                    }
                }
        }
    }
}

/// Bounded presentation memory. Account scope is an opaque local identity, never a workout ID alone.
public struct PersonalBestSheenHistory: Codable, Sendable, Equatable {
    private var accounts: [String] = []
    private var workouts: [String: [String]] = [:]
    private let maximumAccounts: Int
    private let maximumWorkoutsPerAccount: Int
    public var accountCount: Int { accounts.count }
    public var retainedWorkoutCount: Int { workouts.values.reduce(0) { $0 + $1.count } }

    public init(maximumAccounts: Int = 4, maximumWorkoutsPerAccount: Int = 256) {
        self.maximumAccounts = max(1, maximumAccounts)
        self.maximumWorkoutsPerAccount = max(1, maximumWorkoutsPerAccount)
    }

    public mutating func claim(workoutID: String, hasNewBest: Bool, accountScope: String) -> Bool {
        guard hasNewBest, !workoutID.isEmpty, !accountScope.isEmpty else { return false }
        accounts.removeAll { $0 == accountScope }
        accounts.append(accountScope)
        while accounts.count > maximumAccounts { workouts.removeValue(forKey: accounts.removeFirst()) }
        var seen = workouts[accountScope] ?? []
        guard !seen.contains(workoutID) else { return false }
        seen.append(workoutID)
        if seen.count > maximumWorkoutsPerAccount { seen.removeFirst(seen.count - maximumWorkoutsPerAccount) }
        workouts[accountScope] = seen
        return true
    }
}
