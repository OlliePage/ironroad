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
    let openTrain: () -> Void

    @ObservedObject private var router = PhoneWorkoutRouter.shared
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
            .task(id: "\(configurationVersion)-\(scenePhase == .active)") {
                guard scenePhase == .active else { return }
                store.load()
                await store.refreshHome()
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
                if store.workout != nil { place.isWorkoutOpen = true }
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
            .transformEnvironment(\.workoutInstant) { if TrainFixture.board != nil { $0 = TrainFixture.instant } }
            .transformEnvironment(\.workoutMoment) { if TrainFixture.board != nil { $0 = TrainFixture.moment } }
            #endif
    }
}
