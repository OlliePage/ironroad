/// One visit to an exercise's sets in a planned session. It holds the sets
/// as the page found them, so figures that arrive meanwhile are never taken
/// for the player's own changes. The plan saves only what differs from its
/// routine, one change for each set.
public struct XPForecastSetEdit: Sendable, Equatable {
    public typealias SetInput = XPForecastScoringContextPayload.SetInput

    public let exercise: XPForecastExercisePayload
    /// The sets as the plan had them, with the changes already saved in it.
    public let opened: [SetInput]
    /// The same sets as the player has them now, then any that were added.
    public var sets: [SetInput]
    public private(set) var wasReset = false

    public init(_ exercise: XPForecastExercisePayload, sets: [SetInput]) {
        self.exercise = exercise
        self.opened = sets
        self.sets = sets
    }

    /// Takes away every change to the exercise, those of this visit too.
    public mutating func reset() {
        sets = opened
        wasReset = true
    }

    public mutating func wasSaved(_ sent: Self) {}

    /// Whether there is nothing to save.
    public var isUntouched: Bool { !wasReset && sets == opened }

    /// The plan's changes with this visit's in them. A set the visit left
    /// alone keeps the change saved for it; only Reset takes those away.
    public func applied(to saved: [XPForecastOverridePayload]) -> [XPForecastOverridePayload] {
        let positions = exercise.sets.compactMap { set in set.exerciseIndex.map { ($0, set.setIndex) } }
        guard let last = positions.max(by: { $0 < $1 }) else { return saved }
        var changes = saved
        if wasReset {
            let occurrences = Set(positions.map(\.0))
            changes.removeAll { occurrences.contains($0.exerciseIndex) }
        }
        for (index, set) in sets.enumerated() {
            if index < opened.count, opened[index] == set { continue }
            // Added sets go after the last set of the exercise's last occurrence.
            let position = index < positions.count ? positions[index] : (last.0, last.1 + 1 + (index - positions.count))
            changes.removeAll { ($0.exerciseIndex, $0.setIndex) == position }
            // A bodyweight set's load includes body mass; only its reps and
            // type are the plan's to change.
            changes.append(.init(exerciseIndex: position.0, setIndex: position.1,
                                 weightKilograms: exercise.usesBodyMass ? nil : set.weightKilograms,
                                 repetitions: set.repetitions, kind: set.kind))
        }
        return changes
    }
}
