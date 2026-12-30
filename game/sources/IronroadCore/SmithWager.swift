import Foundation

/// Frozen on arrival so that a later change at the forge cannot reprice an existing wager.
public struct SmithGear: Codable, Sendable, Equatable {
    public let productID: String
    public let name: String
    public let bonusPercent: Int
    public let workouts: Int
    public let repairCost: Int

    public init(productID: String, name: String, bonusPercent: Int, workouts: Int, repairCost: Int) {
        self.productID = productID
        self.name = name
        self.bonusPercent = bonusPercent
        self.workouts = workouts
        self.repairCost = repairCost
    }
}

public struct SmithTarget: Codable, Sendable, Equatable {
    public let templateID: String
    public let title: String
    public let weightKilograms: Double
    public let sets: Int
    public let usual: Int
    public let target: Int

    public init(templateID: String, title: String, weightKilograms: Double, sets: Int, usual: Int, target: Int) {
        self.templateID = templateID
        self.title = title
        self.weightKilograms = weightKilograms
        self.sets = sets
        self.usual = usual
        self.target = target
    }
}

public struct SmithFarewellRequest: Codable, Sendable, Equatable {
    public let id: String
    public init(id: String) { self.id = id }
}

public struct SmithWagerDecision: Codable, Sendable, Equatable {
    public let id: String
    public let accept: Bool
    public init(id: String, accept: Bool) {
        self.id = id
        self.accept = accept
    }
}

public struct SmithWager: Codable, Sendable, Equatable, Identifiable {
    public enum State: String, Codable, Sendable { case offered, accepted, declined, won, lost, expired }

    public let id: String
    public let routineID: String
    public let routineTitle: String
    public let offeredAt: Date
    public let expiresAt: Date
    public let acceptedAt: Date?
    public let state: State
    public let silver: SmithGear
    public let gold: SmithGear
    public let targets: [SmithTarget]
    public let required: Int
    public let matched: Int?
    public let workoutID: String?
    public let endedAt: Date?

    public init(id: String, routineID: String, routineTitle: String, offeredAt: Date, expiresAt: Date,
                acceptedAt: Date? = nil, state: State, silver: SmithGear, gold: SmithGear, targets: [SmithTarget],
                required: Int, matched: Int? = nil, workoutID: String? = nil, endedAt: Date? = nil) {
        self.id = id
        self.routineID = routineID
        self.routineTitle = routineTitle
        self.offeredAt = offeredAt
        self.expiresAt = expiresAt
        self.acceptedAt = acceptedAt
        self.state = state
        self.silver = silver
        self.gold = gold
        self.targets = targets
        self.required = required
        self.matched = matched
        self.workoutID = workoutID
        self.endedAt = endedAt
    }

    public func resolved(state next: State, at date: Date, matched: Int? = nil, workoutID: String? = nil) -> Self {
        let accepting = next == .accepted
        return Self(id: id, routineID: routineID, routineTitle: routineTitle, offeredAt: offeredAt,
                    expiresAt: accepting ? date.addingTimeInterval(SmithRules.lifetime) : expiresAt,
                    acceptedAt: accepting ? date : acceptedAt, state: next, silver: silver, gold: gold,
                    targets: targets, required: required, matched: matched, workoutID: workoutID,
                    endedAt: accepting ? nil : date)
    }

    public func countdown(at date: Date) -> String? {
        let left = expiresAt.timeIntervalSince(date)
        guard state == .accepted || state == .offered, left > 0 else { return nil }
        if left < 3600 { return "\(Int(ceil(left / 60)))m" }
        if left < 86400 { return "\(Int(ceil(left / 3600)))h" }
        return "\(Int(ceil(left / 86400)))d"
    }
}

public enum SmithRules {
    public static let lifetime: TimeInterval = 7 * 86400

    public static func required(for targets: [SmithTarget]) -> Int { min(3, targets.count) }

    /// Use the first working sets only. Extra volume cannot buy a second try.
    public static func reps(for target: SmithTarget, in exercises: [LoggedWorkoutSubmission.Exercise]) -> Int? {
        let work = exercises.filter { $0.templateID == target.templateID }
            .flatMap(\.sets).filter { $0.kind != "warmup" }.prefix(target.sets)
        guard work.count == target.sets, work.allSatisfy({
            $0.kind == "normal" && $0.weightKilograms == target.weightKilograms && ($0.repetitions ?? 0) > 0
        }) else { return nil }
        return work.reduce(0) { $0 + ($1.repetitions ?? 0) }
    }

    public static func matched(_ targets: [SmithTarget], in workout: LoggedWorkoutSubmission) -> Int {
        targets.filter { (reps(for: $0, in: workout.exercises) ?? 0) >= $0.target }.count
    }

    /// Newest first. Only repeated fixed-load lifts with a comparable history qualify.
    /// Aim for a challenge met in at most half of recent sessions. Never alter an accepted target.
    public static func targets(history: [LoggedWorkoutSubmission]) -> [SmithTarget] {
        guard let last = history.first, let routine = last.routineID, !routine.isEmpty else { return [] }
        let recent = history.filter { $0.routineID == routine }.prefix(10)
        guard recent.count >= 3 else { return [] }
        var seen = Set<String>()
        var choices: [SmithTarget] = []
        for exercise in last.exercises {
            let work = exercise.sets.filter { $0.kind != "warmup" }
            guard seen.insert(exercise.templateID).inserted, work.count >= 2,
                  let kg = work.first?.weightKilograms, kg > 0,
                  work.allSatisfy({ $0.kind == "normal" && $0.weightKilograms == kg }) else { continue }
            let sample = SmithTarget(templateID: exercise.templateID, title: exercise.title, weightKilograms: kg,
                                     sets: work.count, usual: 0, target: 0)
            let totals = recent.compactMap { reps(for: sample, in: $0.exercises) }.sorted()
            guard totals.count >= 3 else { continue }
            let usual = totals[totals.count / 2]
            let increase = max(1, Int((Double(usual) * 0.06).rounded()))
            choices.append(.init(templateID: exercise.templateID, title: exercise.title, weightKilograms: kg,
                                 sets: work.count, usual: usual, target: usual + increase))
            if choices.count == 5 { break }
        }
        guard choices.count >= 3 else { return [] }
        let wins = recent.filter { matched(choices, in: $0) >= required(for: choices) }
        return wins.count * 2 > recent.count ? [] : choices
    }
}
