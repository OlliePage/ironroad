import Foundation

/// A press on the Lock Screen's panel. It carries the set and the count as they
/// were drawn, so what the player read is what is logged.
public enum TrainPanelAction: Equatable, Sendable {
    case logSet(rowID: UUID, repetitions: Int)
    case changeRepetitions(rowID: UUID, by: Int)
    case addRest(seconds: Int)
}

/// Whether a press does anything. The panel may be older than the workout, and
/// nobody is there to see a wrong set logged.
public enum TrainPanelRule {
    /// Once a set is logged the panel draws the next one under the same finger,
    /// and a second tap must not log that.
    public static let secondsBetweenSets = 5.0

    public enum Decision: Equatable, Sendable {
        case go, noWorkout, notThisSet, noRest, tooSoon, openInstead
    }

    public static func decide(_ action: TrainPanelAction, workout: LiveWorkout?, now: Date) -> Decision {
        guard let workout, workout.finishedAt == nil else { return .noWorkout }
        switch action {
        case .addRest: return workout.rest == nil ? .noRest : .go
        case .logSet(let row, _), .changeRepetitions(let row, _):
            guard let current = workout.current, current.row == row else { return .notThisSet }
            guard workout.isReadyToLog(current) else { return .openInstead }
        }
        if case .logSet = action, let last = workout.lastLoggedAt,
           (0..<secondsBetweenSets).contains(now.timeIntervalSince(last)) { return .tooSoon }
        return .go
    }
}

extension LiveWorkout {
    /// Whether a set can be logged with one press and nothing typed: it is
    /// counted in repetitions, and has a weight if its exercise is done with one.
    public func isReadyToLog(_ reference: RowReference) -> Bool {
        guard let block = block(reference.block), let row = row(reference) else { return false }
        return switch figures.exercises.first(where: { $0.templateID == block.templateID })?.entryKind ?? .weighted {
        case .timed, .distance: false
        // A nought from a routine says only that nothing was filled in.
        case .weighted: (row.set.weightKilograms ?? 0) > 0
        case .bodyweight, .weightedBodyweight, .assisted: true
        }
    }
}
