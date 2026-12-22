/// What one visit to an exercise's sets did to a plan. The plan saves only
/// what differs from its routine, one change for each set.
public struct XPForecastSetEdit: Sendable, Equatable {
    public typealias SetInput = XPForecastScoringContextPayload.SetInput

    public let exercise: XPForecastExercisePayload
    /// The sets as the plan had them, with the changes already saved in it.
    public let planned: [SetInput]
    /// The same sets after the visit, then any it added.
    public let edited: [SetInput]
    public let wasReset: Bool

    public init(exercise: XPForecastExercisePayload, planned: [SetInput], edited: [SetInput], wasReset: Bool) {
        self.exercise = exercise
        self.planned = planned
        self.edited = edited
        self.wasReset = wasReset
    }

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
        for (index, set) in edited.enumerated() {
            if index < planned.count, planned[index] == set { continue }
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
