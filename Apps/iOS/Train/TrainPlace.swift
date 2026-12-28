import Foundation
import IronroadCore
import Observation

/// Only what is OPEN on TRAIN and in the workout. The workout itself belongs to
/// `LiveWorkoutStore`, so clearing this place loses nothing.
@MainActor @Observable
final class TrainPlace {
    enum EntryField { case distance, time }

    enum Panel: Equatable {
        case weight(LiveWorkout.RowReference)
        case kind(LiveWorkout.RowReference)
        case entry(LiveWorkout.RowReference, EntryField)
        /// The question on the finish.
        case discard

        /// The set it is about.
        var row: LiveWorkout.RowReference? {
            switch self {
            case .weight(let row), .kind(let row), .entry(let row, _): row
            case .discard: nil
            }
        }
    }

    /// The workout is on screen, not shrunk to its bar.
    var isWorkoutOpen = false
    var panel: Panel? {
        didSet {
            guard panel != oldValue else { return }
            typed = nil
            following = nil
        }
    }
    /// What is typed in the open panel, kept while the window changes.
    var typed: String?
    /// The sets that go along with the weight in the open panel: those that held
    /// it as the panel was opened, whatever it passes on its way.
    @ObservationIgnored var following: Set<UUID>?
    /// A narrow iPad shows the workout or its list of exercises, not both.
    var showsRoutineList = false
    /// The routine in the big card: the one a row was tapped for, else the suggested one.
    var chosenRoutineID: String?
    /// On iPad the chosen routine is open as a page of its exercises.
    var isRoutineOpen = false

    /// How tall the shrunk workout's bar has drawn itself. A long name makes it
    /// taller, and the shell gives it that room.
    var barHeight: CGFloat = 0

    func clear() {
        isWorkoutOpen = false
        panel = nil
        typed = nil
        showsRoutineList = false
        chosenRoutineID = nil
        isRoutineOpen = false
    }

    #if DEBUG
    /// `--ironroad-open=train/workout` opens the workout that is going.
    func open(_ words: [String]) {
        isWorkoutOpen = words.first == "workout"
        isRoutineOpen = words.first == "routine"
    }
    #endif
}
