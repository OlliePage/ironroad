import IronroadCore
import SwiftUI

/// The list for a day of the week, in the place of the week on iPhone.
struct PlanChooser: View {
    let store: XPForecastPhoneStore
    @Bindable var plan: PlanPlace
    let day: Date
    /// New routine, where this device may make one.
    let make: (() -> Void)?
    let open: (ChooserModel.Row) -> Void
    /// Goes back to the week, with what to say if something was not added.
    let close: (String?) -> Void

    @Environment(\.pageIsInFront) private var isInFront
    @Environment(LiveWorkoutStore.self) private var live: LiveWorkoutStore?

    var body: some View {
        let model = store.chooser(for: day, matching: plan.search, home: live?.home)
        ChooserScreen(model: model, look: store.look(day: day), search: $plan.search, list: model.takesExercises ? $plan.list : nil,
                      actions: ChooserActions(
                        tick: store.tick, open: open,
                        press: { Task { close(await store.addPicked(to: day)) } },
                        refresh: { Task { await store.loadLibrary(for: day, refresh: true) } },
                        isOpen: store.folderFolding.isExpanded, toggle: store.toggleFolder,
                        make: make, back: { close(nil) }, folders: ChooserFolders(live))) {
            PlanExercises(plan: plan, day: day, live: model.takesLifts ? live : nil)
        }
            // TRAIN reads the same routines for today, so they are read again on the way back.
            .task(id: Reading(isInFront: isInFront, day: day)) {
                if isInFront { await store.loadLibrary(for: day, refresh: false) }
            }
    }

    private struct Reading: Equatable { let isInFront: Bool, day: Date }
}

/// The ten that can be planned by themselves, and every other under them.
struct PlanExercises: View {
    let plan: PlanPlace
    let day: Date
    /// Where every exercise is kept. Nil on a server that plans no lift by itself.
    let live: LiveWorkoutStore?

    var body: some View {
        ScrollView {
            ExercisesList(open: { plan.openExercise($0, for: day) },
                          openAll: live?.exerciseList.exercises.isEmpty == false ? { plan.isEveryExerciseOpen = true } : nil)
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
    }
}

extension XPForecastPhoneStore {
    /// What the list says of itself: when it was read, what came with it, and what is wrong.
    func look(day: Date, isTight: Bool = false) -> ChooserLook {
        ChooserLook(hasPast: pastSessions != nil, readAt: library?.fetchedAt, isRefreshing: isRefreshingLibrary,
                    isBusy: isSaving, updateWords: updateWords, notice: notice(day), isTight: isTight)
    }

    private func notice(_ day: Date) -> ChooserLook.Notice? {
        guard let library else {
            guard let message = libraryLoad.failureMessage else {
                return .init(title: "READING YOUR ROUTINES...", message: "This can take a moment the first time.", isWaiting: true)
            }
            return .init(title: "ROUTINES UNAVAILABLE", message: message, retry: { Task { await self.loadLibrary(for: day, refresh: true) } })
        }
        // The routines are kept here whatever Hevy says, so only an empty list has nothing to
        // show. A key that Hevy refuses stays refused until the player does something about it.
        if let problem = library.problem, library.isEmpty || problem == .unauthorised && library.fetchedAt != nil {
            return .init(title: library.isEmpty ? "ROUTINES UNAVAILABLE" : "NOT UPDATED FROM HEVY", message: XPForecastText.problem(problem))
        }
        // A player with no Hevy has a list that was never read from there.
        guard library.isEmpty, library.fetchedAt != nil || !isRefreshingLibrary else { return nil }
        return .init(title: "NO ROUTINES YET", message: "Make one here, or save one in your workout app and refresh.")
    }
}
