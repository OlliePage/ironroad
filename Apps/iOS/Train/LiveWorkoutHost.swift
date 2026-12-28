import IronroadCore
import SwiftUI

/// The one place a workout is drawn. It is in front, or shrunk to a bar with
/// the app behind it. It stands at one place in the tree for a page and for a
/// whole window, because two would lose the scroll and the open panel when an
/// iPad's window changes.
struct LiveWorkoutHost: ViewModifier {
    let store: LiveWorkoutStore
    let place: TrainPlace
    let layout: ShellLayout
    let isInFront: Bool
    @ObservedObject var inbox: PhoneOutcomeInbox
    let services: WorkoutPourServices
    let openTrain: () -> Void
    let finishClosed: (WorkoutOutcomePayload) -> Void

    private var isPad: Bool { layout.style == .pad }

    private var showsRoad: Bool { store.workout.map(place.showsRoad) ?? false }

    /// Back to TRAIN, whichever page the workout was opened over.
    private func leave() {
        withAnimation(isPad ? nil : .easeInOut(duration: 0.28)) {
            place.isWorkoutOpen = false
            FinishResult(store: store, inbox: inbox).close(finishClosed)
        }
        openTrain()
    }

    private var result: PhoneClaimedResult? {
        #if DEBUG
        if let board = TrainFixture.board?.result { return board }
        #endif
        return inbox.claimedResult
    }

    @ViewBuilder
    private func page(_ workout: LiveWorkout) -> some View {
        if let finish = store.finish {
            FinishWorkoutScreen(store: store, place: place, finish: finish, isInFront: isInFront, isPad: isPad,
                                contentPadding: layout.contentPadding, inbox: inbox, result: result, services: services, leave: leave)
        } else {
            LiveWorkoutScreen(store: store, place: place, workout: workout, isInFront: isInFront, isPad: isPad,
                              contentPadding: layout.contentPadding)
        }
    }

    func body(content: Content) -> some View {
        content
            .overlay {
                if let workout = store.workout ?? store.finish?.workout {
                    GeometryReader { proxy in
                        let frame = layout.workoutFrame(.page, in: proxy.size)
                        page(workout)
                        .frame(width: frame.width, height: frame.height)
                        .background { if !isPad { IronroadStyle.background.ignoresSafeArea() } }
                        // On iPhone it slides down behind its bar. On iPad it is a page, and pages change in place.
                        .offset(x: frame.minX, y: frame.minY + (isInFront || isPad ? 0 : proxy.size.height * 0.5))
                        .opacity(isInFront ? 1 : 0)
                        .allowsHitTesting(isInFront)
                        if store.workout != nil, let bar = layout.liveBar {
                            LiveWorkoutBar(workout: workout, isPad: isPad, open: { place.isWorkoutOpen = true })
                                .frame(width: bar.width)
                                .fixedSize(horizontal: false, vertical: true)
                                .onGeometryChange(for: CGFloat.self, of: \.size.height) { place.barHeight = $0 }
                                // The shell stands this far in from the window.
                                .offset(x: bar.minX + ShellLayout.outerMargin, y: bar.minY)
                                .transition(.opacity)
                        }
                    }
                    .animation(.easeInOut(duration: 0.28), value: isInFront)
                    .animation(nil, value: layout.style)
                }
            }
            // The iPad's road has the whole window, the tabs' rail as well.
            .overlay {
                if isPad, isInFront, store.finish == nil, showsRoad, let workout = store.workout, let rest = workout.rest {
                    PadTrainRest(store: store, place: place, workout: workout, rest: rest)
                        .ignoresSafeArea()
                        .transition(.opacity)
                }
            }
            .animation(TrainPlace.roadFade(showsRoad), value: showsRoad)
    }
}
