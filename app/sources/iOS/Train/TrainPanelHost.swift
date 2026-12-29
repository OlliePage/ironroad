import Foundation
import IronroadCore
import SwiftUI

/// A run, as far as its panel needs it.
@MainActor
protocol PanelledRun: AnyObject {
    /// Nil with none in hand.
    func reading(at now: Date) -> RunReading?
    /// How many times it has been written.
    var revision: Int { get }
    /// False until the disk has said whether there is one.
    var isKnown: Bool { get }
    /// Called as it goes on, and at every turn it takes.
    var moved: ((RunPanelPacing.Moment) -> Void)? { get set }
}

extension LiveRun: PanelledRun {
    func reading(at now: Date) -> RunReading? { reading(at: now, before: nil) }
    var isKnown: Bool { hasLooked && problem != .couldNotOpen }
}

/// Joins the live workout to its panel on the Lock Screen, both ways: what
/// changes in the one is drawn on the other, and a press there changes the
/// workout. It needs no screen, because the app may have been started unseen
/// for one press. A lift has buttons there; a run is only looked at.
@MainActor
final class TrainPanelHost {
    private let store: LiveWorkoutStore
    /// Nil where none can be recorded.
    private let run: (any PanelledRun)?
    private let panel: TrainPanelController
    /// Whether what the Watch last said is still fresh at an instant (`WatchBeside`).
    var watchIsHeard: (Date) -> Bool = { _ in false }
    private var pacing = RunPanelPacing()
    private var isPressing = false
    private var lastLog: TrainPanelRule.LastLog?

    init(store: LiveWorkoutStore, run: (any PanelledRun)? = nil, panel: TrainPanelController) {
        self.store = store
        self.run = run
        self.panel = panel
        store.onWrite = { [weak self] in self?.follow() }
        run?.moved = { [weak self] in self?.follow($0) }
        // The workout may have ended, or begun, since the panel was last drawn.
        follow()
    }

    /// To the disk, then the end of rest, then the panel, and only then back to
    /// the system, which may put the app to sleep. The panel is drawn again even
    /// where the press did nothing, as it was then out of date.
    func press(_ action: TrainPanelAction, at pressedAt: Date? = nil) async {
        let pressedAt = pressedAt ?? store.now
        isPressing = true
        let decision = store.perform(action, pressedAt: pressedAt, lastLog: lastLog)
        var isLogged = false
        if case .logSet = action, decision == .go { isLogged = true }
        if isLogged { lastLog = .init(pressedAt: pressedAt) }
        await store.followPress()
        isPressing = false
        await synchronise()
        if isLogged { lastLog?.drawnAt = store.now }
    }

    /// Whether the server has the panel switched on, and so Settings its row.
    var isOffered: Bool { store.parts[.lockScreen] }
    /// What iOS says of Ironroad's Live Activities.
    var isAllowed: Bool { panel.isAllowed }

    /// After a change to the workout, or to the switch in Settings. A press draws
    /// the panel itself, once the end of rest is settled.
    func follow() { follow(.turned) }

    private func follow(_ moment: RunPanelPacing.Moment) {
        var alert: TrainPanelAlert?
        if case .run(let shown)? = going?.state.body {
            // A Watch that is heard taps for the ghost, and iOS would pass the panel's alert on to the same wrist.
            let next = pacing.next(moment, run: shown, now: store.now, appIsActive: isInFront || watchIsHeard(store.now))
            guard next.update else { return }
            alert = next.alert
        } else if moment != .turned { return }
        Task { if !isPressing { await synchronise(alert) } }
    }

    private var isInFront: Bool { store.isAway == false }

    /// The lift or the run in hand: the disk holds one workout. One on its finish
    /// is over, unless the player keeps going.
    private var going: (id: UUID, startedAt: Date, state: TrainPanelState)? {
        if let workout = store.workout {
            guard workout.finishedAt == nil else { return nil }
            return (workout.id, workout.startedAt,
                    TrainPanelState.lift(workout, reading: store.reading, revision: store.revision, now: store.now) { ExercisePicture.assetName(templateID: $0) })
        }
        guard let run, let reading = run.reading(at: store.now), reading.body.finishPressedAt == nil,
              // Its panel would be a run's. A stretch has none yet.
              reading.body.stretches == nil else { return nil }
        return (reading.body.runID, reading.body.clock.startedAt, TrainPanelState.run(reading, revision: run.revision))
    }

    private func synchronise(_ alert: TrainPanelAlert? = nil) async {
        // A workout that will not open yet is not one that has gone, and a run is looked for later than a lift.
        let going = going
        guard store.problem != .couldNotOpen, going != nil || store.workout != nil || run?.isKnown != false else { return }
        await panel.synchronise(going, partIsOn: store.parts[.lockScreen], appIsActive: isInFront, alert: alert)
    }
}

extension EnvironmentValues {
    /// Nil in the proofs and the tests of other screens, which have no Lock Screen.
    @Entry var lockScreenPanel: TrainPanelHost?
}
