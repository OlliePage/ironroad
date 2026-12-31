import Foundation
import IronroadCore
import Observation
import SwiftUI

/// Only what is OPEN on TRAIN and in the workout. The workout itself belongs to
/// `LiveWorkoutStore`, so clearing this place loses nothing.
@MainActor @Observable
final class TrainPlace {
    private(set) var dialogue = RookDialogue()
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

    // The list of what there is to start.

    /// What the player has ticked, or empty once they have unticked it. Nil until then, and TRAIN ticks for itself.
    var ticked: Set<ChooserPick>?
    var search = ""
    var isFindingRoutine = false
    var foundRoutine: ChooserPick?
    /// Which of its two lists is open.
    var list = ChooserList.routines
    /// The run planned for today that it opened on Exercises for, by its plan.
    private var openedFor: String?
    /// Folders the player has opened or folded here since the app was opened.
    private var openedFolders: Set<String> = []
    private var foldedFolders: Set<String> = []
    /// The list of every exercise there is stands over it.
    var isEveryExerciseOpen = false

    /// A routine is open as a page of its exercises.
    var isRoutineOpen = false
    /// What that page was opened by. Nil for a new one.
    var openedRoutineID: String?
    /// The day of the week that page, or a past workout's, was opened from. Nil for now.
    var planningDay: Date?

    /// Something to read and to do again, but not to change: a past workout, or
    /// today's plan of a routine that has gone since.
    struct PastPage: Equatable {
        let start: LiveWorkoutStore.Start
        /// By its row until it has been read.
        let title: String
    }
    var pastPage: PastPage?

    /// On an iPad with the list beside it, the routine whose newer version in Hevy
    /// stands in the place of its card.
    var lookedAtID: String?

    /// What is open is on its way into the week.
    var isAddingToWeek = false

    /// One of the two is open, from TRAIN or from the week.
    var isPageOpen: Bool { isRoutineOpen || pastPage != nil }
    var isPageOpenInTrain: Bool { isPageOpen && planningDay == nil }
    var isPageOpenInPlan: Bool { isPageOpen && planningDay != nil }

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

    /// A run, from its set-up to its end.
    let run = RunDesk()

    /// How tall the shrunk workout's bar has drawn itself. A long name makes it
    /// taller, and the shell gives it that room.
    var barHeight: CGFloat = 0

    func clear() {
        dialogue = RookDialogue()
        isWorkoutOpen = false
        isRoadOpen = false
        roadOpenedAfter = nil
        shrunkSetRoad = nil
        panel = nil
        typed = nil
        ticked = nil
        search = ""
        isFindingRoutine = false
        foundRoutine = nil
        list = .routines
        openedFor = nil
        (openedFolders, foldedFolders) = ([], [])
        isEveryExerciseOpen = false
        isRoutineOpen = false
        openedRoutineID = nil
        planningDay = nil
        pastPage = nil
        lookedAtID = nil
        closeExercise()
        run.close()
    }

    // MARK: - What is first today

    /// Opens the list on Exercises where a run or a swim is first of today's
    /// plans, set to what was planned, and on Routines again once it is done. It
    /// does so once for each plan: which list is open is then the player's own.
    func follow(_ first: TrainPlannedToday?, records: Bool) {
        guard records, first?.planID != openedFor else { return }
        if let first, let exercise = first.exercise {
            guard ticked == nil, !run.isOpen else { return }
            list = .exercises
            run.choose(exercise.kind, plan: first)
        } else {
            list = .routines
        }
        openedFor = first?.planID
    }

    // MARK: - Folders

    /// They stand as the week's list has them, and the one with the row TRAIN
    /// ticks is open as well, until the player folds it.
    func isOpen(folder: String, in model: ChooserModel, _ forecast: XPForecastPhoneStore?) -> Bool {
        if foldedFolders.contains(folder) { return false }
        if openedFolders.contains(folder) || forecast?.folderFolding.isExpanded(folder) == true { return true }
        guard let pick = model.opensAt else { return false }
        return model.groups.contains { $0.id == folder && $0.rows.contains { $0.id == pick } }
    }

    /// Show the match on return without changing the folders saved for planning.
    func chooseFromSearch(_ pick: ChooserPick, folder: String) {
        ticked = [pick]
        foundRoutine = pick
        foldedFolders.remove(folder)
        openedFolders.insert(folder)
    }

    func toggle(folder: String, in model: ChooserModel, _ forecast: XPForecastPhoneStore?) {
        let closes = isOpen(folder: folder, in: model, forecast)
        if closes {
            foldedFolders.insert(folder)
            openedFolders.remove(folder)
        } else {
            openedFolders.insert(folder)
            foldedFolders.remove(folder)
        }
        // Planning opens on the same folders.
        if let forecast, forecast.folderFolding.isExpanded(folder) == closes { forecast.toggleFolder(folder) }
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
