import Combine
import IronroadCore
import SwiftUI

/// What the shell does for Train as things change round it: reads it again,
/// holds results back while a workout is on screen, and keeps the workout in
/// front through a change of window.
struct TrainLifecycle: ViewModifier {
    let store: LiveWorkoutStore
    let place: TrainPlace
    @ObservedObject var inbox: PhoneOutcomeInbox
    let holdsResults: Bool
    let isPad: Bool
    let isOnTrain: Bool
    let configurationVersion: Int
    let readEnergy: () async -> Void
    /// Everything a paid workout changes, read again, and each time it has been.
    let refresh: () async -> Void
    let refreshed: PassthroughSubject<Void, Never>
    /// The finish has closed on a result it showed.
    let finishClosed: (WorkoutOutcomePayload) -> Void
    let openTrain: () -> Void

    @ObservedObject private var router = PhoneWorkoutRouter.shared
    @Environment(\.scenePhase) private var scenePhase
    @Environment(LiveRun.self) private var run: LiveRun?

    func body(content: Content) -> some View {
        content
            .task(id: "\(configurationVersion)-\(scenePhase == .active)") {
                guard scenePhase == .active else { return }
                store.load()
                // With no signal this waits as long as a request does, and the page must not.
                Task { await store.sendUnsent() }
                Task { await store.exerciseList.refresh() }
                await store.refreshHome()
            }
            // One left waiting goes by itself when the signal is back.
            .onReceive(refreshed) {
                Task { await store.sendUnsent() }
                Task { await run?.sendUnsent() }
            }
            .onChange(of: store.unsent.map(\.id)) { before, now in
                // The Log's own row takes the place of the one that waited.
                if Set(now).isStrictSubset(of: before) {
                    Task { await refresh() }
                    Task { await store.exerciseList.refresh(isStale: true) }
                }
            }
            .onChange(of: store.saved) { _, saved in
                guard let saved, store.isSaved, let finish = store.finish else { return }
                let workoutID = LoggedWorkouts.workoutID(for: LiveWorkoutStore.sentID(finish.workout))
                Task {
                    await SavedResult(inbox: inbox, refresh: refresh,
                                      isAwaited: { place.isWorkoutOpen && store.saved == saved }).find(saved, workoutID: workoutID)
                }
            }
            // The finish of a saved workout is only a page. Whatever closes it
            // loses nothing, and its result comes as any other's does.
            .onChange(of: place.isWorkoutOpen) { _, isOpen in
                if !isOpen { FinishResult(store: store, inbox: inbox).close(finishClosed) }
            }
            .onChange(of: scenePhase, initial: true) { _, phase in
                switch phase {
                case .active: store.isAway = false
                case .background: store.isAway = true
                // A call, or the app switcher: neither here nor away yet.
                default: break
                }
            }
            .onChange(of: router.pending, initial: true) { _, isPending in
                guard isPending else { return }
                router.pending = false
                // The bell and a result open over the page, so the workout would stand behind them.
                inbox.isShowingInbox = false
                inbox.presentedDetail = nil
                // The Lock Screen may still show one that was saved or discarded a moment ago.
                if store.workout != nil { place.isWorkoutOpen = true } else { openTrain() }
            }
            .onChange(of: isOnTrain) { _, isOn in
                // On iPad the workout is on this page, so leaving the page leaves it.
                if !isOn, isPad { place.isWorkoutOpen = false }
                guard isOn else { return }
                Task { await store.refreshHome() }
                Task { await readEnergy() }
            }
            .onChange(of: holdsResults, initial: true) { _, holds in inbox.isHeldByWorkout = holds }
            // While it is held, only the player's own tap opens a result or the bell.
            .onChange(of: inbox.presentedDetail?.id) { _, id in if id != nil { place.isWorkoutOpen = false } }
            .onChange(of: inbox.isShowingInbox) { _, isShowing in if isShowing { place.isWorkoutOpen = false } }
            // On iPad a workout is TRAIN's page, however it was opened, and a
            // window made wide must not lose the workout that filled it.
            .onChange(of: place.isWorkoutOpen && isPad, initial: true) { _, isPage in if isPage { openTrain() } }
            #if DEBUG
            .transformEnvironment(\.workoutInstant) {
                if TrainFixture.board != nil, !WrittenRace.plays { $0 = TrainFixture.instant.addingTimeInterval(TrainFixture.board == .best ? 2 : 0) }
            }
            .transformEnvironment(\.workoutMoment) { if TrainFixture.board != nil, !WrittenRace.plays { $0 = TrainFixture.moment } }
            #endif
    }
}
