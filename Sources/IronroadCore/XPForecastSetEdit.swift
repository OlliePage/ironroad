/// One visit to an exercise's sets in a planned session. It holds the sets
/// as the page found them, so figures that arrive meanwhile are never taken
/// for the player's own changes, and the routine's own sets, which Reset goes
/// back to. The plan saves only what differs from its routine, one change for
/// each set.
public struct XPForecastSetEdit: Sendable, Equatable {
    public typealias SetInput = XPForecastScoringContextPayload.SetInput

    /// As last read, with the places that the plan knows its sets by.
    public private(set) var exercise: XPForecastExercisePayload
    /// The sets as the page found them, with the changes already in the plan.
    public let opened: [SetInput]
    /// The same sets as the player has them now, then any that were added.
    public var sets: [SetInput]
    /// The routine's own sets, which Reset goes back to.
    private let routine: [SetInput]
    /// The sets as the plan has them now: as found, until a change is saved.
    private var saved: [SetInput]
    /// The sets whose change has gone out and got no answer, by the save that
    /// sent it. The plan may have it, so they are not settled by going back to
    /// what it had before.
    private var unanswered: [Int: Set<Int>] = [:]
    private var saves = 0
    private var resets = 0
    private var savedResets = 0

    /// `routine` is nil where the plan has the routine's own sets.
    public init(_ exercise: XPForecastExercisePayload, sets: [SetInput], routine: [SetInput]? = nil) {
        self.exercise = exercise
        self.opened = sets
        self.sets = sets
        self.saved = sets
        self.routine = routine ?? sets
    }

    /// Takes away every change to the exercise, those of this visit and those
    /// of earlier ones.
    public mutating func reset() {
        sets = routine
        saved = routine
        unanswered = [:]
        resets += 1
    }

    /// What there is to save, if anything. From here on the plan may have it.
    public mutating func sending() -> Self? {
        guard !isUntouched else { return nil }
        saves += 1
        unanswered[saves] = Set(sets.indices.filter(isChanged))
        return self
    }

    /// The plan has `sent` in it now, so what is left to save is what was
    /// done after it.
    public mutating func wasSaved(_ sent: Self) {
        guard sent.resets == resets else { return }
        saved = sent.sets
        savedResets = sent.resets
        // One that went out later may still change them.
        unanswered = unanswered.filter { $0.key > sent.saves }
    }

    /// The server has answered that it took nothing of `sent`.
    public mutating func wasRefused(_ sent: Self) { unanswered[sent.saves] = nil }

    /// The visit once the forecast has been read again: one that has nothing
    /// to save goes on from the sets as they are now. Any other keeps its own,
    /// at the places they have now: the routine may have been updated meanwhile.
    /// What the visit saved itself comes back too, and changes nothing. It is
    /// over when the routine no longer has the exercise: what it still had to
    /// save would go to whatever stands there now.
    public func readAgain(_ exercise: XPForecastExercisePayload?, sets planned: [SetInput], routine: [SetInput]? = nil) -> Self? {
        guard let exercise else { return nil }
        if isUntouched, !planned.elementsEqual(sets, by: Self.isSame) { return Self(exercise, sets: planned, routine: routine) }
        var visit = self
        visit.exercise = exercise
        return visit
    }

    /// A hold's reps are its seconds over the tempo, and come back a hair off.
    private static func isSame(_ one: SetInput, _ other: SetInput) -> Bool {
        one.kind == other.kind && abs(one.weightKilograms - other.weightKilograms) < 0.001
            && abs(one.repetitions - other.repetitions) < 0.001
    }

    /// What a visit opens with: the sets as the plan has them, and the
    /// routine's own. `lastRead` is how the forecast last had the sets, and
    /// `changes` are all the plan's, while it has not been worked out with
    /// the newest of them.
    public static func opening(_ exercise: XPForecastExercisePayload, lastRead: [SetInput],
                               changes: [XPForecastOverridePayload]?) -> (sets: [SetInput], routine: [SetInput]) {
        // Sets the plan has not changed are the routine's own already.
        let routine = exercise.routineSets ?? lastRead
        // A change that was in them when last read may have been taken away.
        return (changes.map { planned(exercise, sets: routine, changes: $0) } ?? lastRead, routine)
    }

    /// The sets as the plan has them now, for a visit that starts before the
    /// forecast has been worked out again: `sets` as last read, with the
    /// plan's `changes` laid over them. It is `applied` the other way round.
    public static func planned(_ exercise: XPForecastExercisePayload, sets: [SetInput],
                               changes: [XPForecastOverridePayload]) -> [SetInput] {
        let positions = exercise.sets.compactMap { set in set.exerciseIndex.map { ($0, set.setIndex) } }
        guard let last = positions.max(by: { $0 < $1 }) else { return sets }
        func change(at position: (Int, Int)) -> XPForecastOverridePayload? {
            changes.first { ($0.exerciseIndex, $0.setIndex) == position }
        }
        // A bodyweight set's change names no weight.
        func changed(_ set: SetInput, by change: XPForecastOverridePayload) -> SetInput {
            .init(weightKilograms: change.weightKilograms ?? set.weightKilograms,
                  repetitions: change.repetitions ?? set.repetitions, kind: change.kind ?? set.kind)
        }
        var planned = zip(sets, positions).map { set, position in change(at: position).map { changed(set, by: $0) } ?? set }
        planned += sets.dropFirst(positions.count)
        while let previous = planned.last, let added = change(at: (last.0, last.1 + 1 + planned.count - positions.count)) {
            planned.append(changed(.init(weightKilograms: previous.weightKilograms, repetitions: previous.repetitions, kind: "normal"), by: added))
        }
        return planned
    }

    private var wasReset: Bool { resets > savedResets }

    private func isChanged(_ index: Int) -> Bool {
        unanswered.values.contains { $0.contains(index) } || index >= saved.count || !Self.isSame(saved[index], sets[index])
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
