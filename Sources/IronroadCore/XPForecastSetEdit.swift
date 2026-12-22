/// One visit to an exercise's sets in a planned session. It holds the sets
/// as the page found them, so figures that arrive meanwhile are never taken
/// for the player's own changes. The plan saves only what differs from its
/// routine, one change for each set.
public struct XPForecastSetEdit: Sendable, Equatable {
    public typealias SetInput = XPForecastScoringContextPayload.SetInput

    public let exercise: XPForecastExercisePayload
    /// The sets as the page found them, with the changes already in the plan.
    public let opened: [SetInput]
    /// The same sets as the player has them now, then any that were added.
    public var sets: [SetInput]
    /// The sets as the plan has them now: as found, until a change is saved.
    private var saved: [SetInput]
    /// The sets whose change has gone out and not been confirmed. The plan may
    /// have it, so they are not settled by going back to what it had before.
    private var unconfirmed: Set<Int> = []
    private var saves = 0
    private var resets = 0
    private var savedResets = 0

    public init(_ exercise: XPForecastExercisePayload, sets: [SetInput]) {
        self.exercise = exercise
        self.opened = sets
        self.sets = sets
        self.saved = sets
    }

    /// Takes away every change to the exercise, those of this visit too.
    public mutating func reset() {
        sets = opened
        saved = opened
        unconfirmed = []
        resets += 1
    }

    /// What there is to save, if anything. From here on the plan may have it.
    public mutating func sending() -> Self? {
        guard !isUntouched else { return nil }
        unconfirmed.formUnion(sets.indices.filter(isChanged))
        saves += 1
        return self
    }

    /// The plan has `sent` in it now, so what is left to save is what was
    /// done after it.
    public mutating func wasSaved(_ sent: Self) {
        guard sent.resets == resets else { return }
        saved = sent.sets
        savedResets = sent.resets
        // One that went out later may still change them.
        if sent.saves == saves { unconfirmed = [] }
    }

    /// The server has answered that it took nothing of `sent`.
    public mutating func wasRefused(_ sent: Self) {}

    /// The visit once the forecast has been read again: one that has nothing
    /// to save goes on from the sets as they are now. What it saved itself
    /// comes back too, and changes nothing.
    public func readAgain(_ exercise: XPForecastExercisePayload, sets planned: [SetInput]) -> Self {
        isUntouched && planned != sets ? Self(exercise, sets: planned) : self
    }

    private var wasReset: Bool { resets > savedResets }

    private func isChanged(_ index: Int) -> Bool {
        unconfirmed.contains(index) || index >= saved.count || saved[index] != sets[index]
    }

    /// Whether there is nothing to save.
    public var isUntouched: Bool { !wasReset && !sets.indices.contains(where: isChanged) }

    /// The plan's changes with this visit's in them. A set the visit left
    /// alone keeps the change saved for it; only Reset takes those away.
    public func applied(to planned: [XPForecastOverridePayload]) -> [XPForecastOverridePayload] {
        let positions = exercise.sets.compactMap { set in set.exerciseIndex.map { ($0, set.setIndex) } }
        guard let last = positions.max(by: { $0 < $1 }) else { return planned }
        var changes = planned
        if wasReset {
            let occurrences = Set(positions.map(\.0))
            changes.removeAll { occurrences.contains($0.exerciseIndex) }
        }
        for (index, set) in sets.enumerated() where isChanged(index) {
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
