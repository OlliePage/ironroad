import Foundation
import IronroadCore
import Observation
import SwiftUI

/// Only what is OPEN on TRAIN and in the workout. The workout itself belongs to
/// `LiveWorkoutStore`, so clearing this place loses nothing.
@MainActor @Observable
final class TrainPlace {
    enum EntryField { case distance, time }

    enum Panel: Equatable {
        case weight(LiveWorkout.RowReference)
        case kind(LiveWorkout.RowReference)
        case entry(LiveWorkout.RowReference, EntryField)
        /// The strip of seconds in the place of a hold's ring.
        case typedHold(LiveWorkout.RowReference)
        /// The question on the finish.
        case discard
        /// The list of exercises, for one in place of this, or for more.
        case swap(UUID), addExercises
        /// Over a routine's page: the folders it can go into, and Hevy's newer version of it.
        case folders, hevysVersion

        /// The set it is about.
        var row: LiveWorkout.RowReference? {
            switch self {
            case .weight(let row), .kind(let row), .entry(let row, _), .typedHold(let row): row
            case .discard, .swap, .addExercises, .folders, .hevysVersion: nil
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
            ownExercise = nil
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

    /// The page of all the routines, which a routine opened from it goes back to.
    var isRoutineListOpen = false

    /// An exercise being made or corrected, in the place of the list it was opened from.
    var ownExercise: OwnExerciseForm?

    /// The exercise whose sets are open on a routine's page, and which of them.
    var routineExercise: UUID?
    var routineSet: UUID?

    func openExercise(_ id: UUID) {
        panel = nil
        routineSet = nil
        routineExercise = routineExercise == id ? nil : id
    }

    func closeExercise() {
        panel = nil
        ownExercise = nil
        routineSet = nil
        routineExercise = nil
    }

    /// The rest road is up, over the sets.
    private(set) var isRoadOpen = false
    /// The set whose rest it has opened in: by itself it does so once in each.
    private var roadOpenedAfter: LiveWorkout.RowReference?

    /// The exercise whose moving road the player shrank to the set's card. Its
    /// next set stays there too, and another exercise opens on its road.
    private var shrunkSetRoad: UUID?

    func shrinkSetRoad(_ clock: LiveWorkout.DistanceClock) {
        panel = nil
        shrunkSetRoad = clock.row.block
    }

    func openSetRoad() {
        panel = nil
        shrunkSetRoad = nil
    }

    func isShrunk(_ clock: LiveWorkout.DistanceClock) -> Bool { shrunkSetRoad == clock.row.block }

    enum Exercises { case ten, every }
    /// Exercises is open: the ten there are to record, or the list of every one.
    var exercises: Exercises?

    /// A run, from its set-up to its end.
    let run = RunDesk()

    /// How tall the shrunk workout's bar has drawn itself. A long name makes it
    /// taller, and the shell gives it that room.
    var barHeight: CGFloat = 0

    func clear() {
        isWorkoutOpen = false
        isRoadOpen = false
        roadOpenedAfter = nil
        shrunkSetRoad = nil
        panel = nil
        typed = nil
        showsRoutineList = false
        chosenRoutineID = nil
        isRoutineOpen = false
        isRoutineListOpen = false
        exercises = nil
        closeExercise()
        run.close()
    }

    // MARK: - The rest road

    static let roadFadeTime = 0.7
    /// It fades in over the sets, and makes way at once for one just logged.
    static func roadFade(_ isOpening: Bool) -> Animation { .easeOut(duration: isOpening ? roadFadeTime : 0.2) }

    private func moment(_ rest: LiveWorkout.Rest, _ workout: LiveWorkout, now: Date, isPad: Bool, isBlocked: Bool = false) -> RestRoad.Moment {
        let hasOpened = roadOpenedAfter == rest.after
        // Only the iPhone's road, and a window's as narrow, has the next set on it.
        return .init(phase: RestRoad.phase(rest, now: now), face: workout.restFace ?? .road, isShown: isRoadOpen && hasOpened,
                     hasOpened: hasOpened, isBlocked: isBlocked || panel != nil, carriesTheSet: !isPad)
    }

    /// Not for a moment longer than the rest it opened in.
    func showsRoad(_ workout: LiveWorkout) -> Bool { isRoadOpen && workout.rest != nil && workout.rest?.after == roadOpenedAfter }

    /// Opens or closes the road as the rule says at this moment. A record being
    /// shown blocks it, as an open panel does.
    func followRest(_ workout: LiveWorkout, now: Date, isPad: Bool, isBlocked: Bool = false) {
        let shows = workout.rest.map { RestRoad.showsRoad(moment($0, workout, now: now, isPad: isPad, isBlocked: isBlocked)) } ?? false
        if shows { roadOpenedAfter = workout.rest?.after }
        if isRoadOpen != shows { isRoadOpen = shows }
    }

    /// The clock along the foot of the sets was tapped. Where the road has no
    /// set on it there is nothing to open once the rest is over.
    func openRoad(_ store: LiveWorkoutStore, isPad: Bool) {
        guard let rest = store.workout?.rest, !isPad || rest.endsAt > store.now else { return }
        panel = nil
        roadOpenedAfter = rest.after
        isRoadOpen = true
        // The road has the next set on it, so an exercise opened again is closed.
        store.change {
            $0.closeReopened()
            if $0.restFace == .table { $0.restFace = .road }
        }
    }

    /// Back to the sets, which the next rest then keeps to unless this one was
    /// over anyway.
    func leaveRoad(_ store: LiveWorkoutStore) {
        guard isRoadOpen, let workout = store.workout, let rest = workout.rest else { return }
        let face = RestRoad.faceAfterLeaving(moment(rest, workout, now: store.now, isPad: false))
        isRoadOpen = false
        if face != workout.restFace ?? .road { store.change { $0.restFace = face } }
    }

    #if DEBUG
    /// A board that is of the road has it open from the first.
    func showRoad(after row: LiveWorkout.RowReference?) {
        roadOpenedAfter = row
        isRoadOpen = row != nil
    }

    /// `--ironroad-open=train/workout` opens the workout that is going.
    func open(_ words: [String]) {
        isWorkoutOpen = words.first == "workout"
        isRoutineOpen = words.first == "routine"
    }
    #endif
}
