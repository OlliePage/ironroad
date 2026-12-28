import Foundation
import IronroadCore

/// Joins the live workout to its panel on the Lock Screen, both ways: what
/// changes in the one is drawn on the other, and a press there changes the
/// workout. It needs no screen, because the app may have been started unseen
/// for one press.
@MainActor
final class TrainPanelHost {
    private let store: LiveWorkoutStore
    private let panel: TrainPanelController
    private var isPressing = false

    init(store: LiveWorkoutStore, panel: TrainPanelController) {
        self.store = store
        self.panel = panel
        store.onWrite = { [weak self] in self?.follow() }
        // The workout may have ended, or begun, since the panel was last drawn.
        follow()
    }

    /// To the disk, then the end of rest, then the panel, and only then back to
    /// the system, which may put the app to sleep. The panel is drawn again even
    /// where the press did nothing, as it was then out of date.
    func press(_ action: TrainPanelAction) async {
        isPressing = true
        store.perform(action)
        await store.followPress()
        isPressing = false
        await synchronise()
    }

    /// A press draws the panel itself, after the end of rest is settled.
    private func follow() {
        Task { if !isPressing { await synchronise() } }
    }

    private func synchronise() async {
        // A workout that will not open yet is not one that has gone.
        guard store.problem != .couldNotOpen else { return }
        // One on its finish is over, unless the player keeps going.
        let workout = store.workout.flatMap { $0.finishedAt == nil ? $0 : nil }
        await panel.synchronise(
            workout.map { workout in
                (workout.id, workout.startedAt,
                 TrainPanelState.lift(workout, reading: store.reading, revision: store.revision, now: store.now) {
                     ExercisePicture.assetName(templateID: $0)
                 })
            },
            partIsOn: store.parts[.lockScreen], appIsActive: store.isAway == false)
    }
}
