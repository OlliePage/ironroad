import Foundation
import IronroadCore

/// The system's Live Activities, as far as the panel needs them.
@MainActor
protocol TrainPanelPresenting: AnyObject {
    /// Whether the player lets Ironroad have any.
    var isAllowed: Bool { get }
    /// Those on the Lock Screen now, not those the system has ended.
    func shown() -> [(id: String, workoutID: UUID)]
    func start(_ attributes: TrainActivityAttributes, _ state: TrainPanelState) throws -> String
    func update(_ id: String, _ state: TrainPanelState, alert: TrainPanelAlert?) async
    /// At once, those the system has already ended included.
    func endAll(except id: String?) async
}

/// Keeps one panel for one workout: starts it, brings it up to date, and takes
/// it away with the workout. It works out nothing about the workout itself.
@MainActor
final class TrainPanelController {
    /// Absent means on.
    static let preferenceKey = "train.lockScreenPanel"
    private static let workoutKey = "train.lockScreenPanel.workout", startedKey = "train.lockScreenPanel.startedAt"
    /// The system ends a Live Activity after this long.
    private static let longest: TimeInterval = 8 * 3_600

    private let panels: any TrainPanelPresenting
    private let defaults: UserDefaults
    private let now: () -> Date
    private var sent: (workoutID: UUID, state: TrainPanelState)?
    /// The system refused one. It would again, until the player has been away and back.
    private var waitsForReturn = false
    private var lastCall: Task<Void, Never>?

    init(panels: any TrainPanelPresenting, defaults: UserDefaults, now: @escaping () -> Date = Date.init) {
        self.panels = panels
        self.defaults = defaults
        self.now = now
    }

    var isAllowed: Bool { panels.isAllowed }
    var isShown: Bool { current != nil }

    private var current: String? {
        guard let workout = defaults.string(forKey: Self.workoutKey).flatMap(UUID.init) else { return nil }
        return panels.shown().first { $0.workoutID == workout }?.id
    }

    /// `workout` is nil when there is none to show.
    func synchronise(_ workout: (id: UUID, startedAt: Date, state: TrainPanelState)?, partIsOn: Bool, appIsActive: Bool,
                     alert: TrainPanelAlert? = nil) async {
        await inTurn { await self.show(workout, partIsOn: partIsOn, appIsActive: appIsActive, alert: alert) }
    }

    /// The panel as it was last sent, with its rest over, lighting the screen.
    /// False when it cannot be said there, and somebody else has to.
    func restIsOver(_ alert: TrainPanelAlert) async -> Bool {
        await inTurn {
            guard let id = self.current, let sent = self.sent, let over = sent.state.restOver else { return false }
            await self.panels.update(id, over, alert: alert)
            self.sent = (sent.workoutID, over)
            return true
        }
    }

    /// Each call waits for the one before, or two could each start a panel.
    private func inTurn<Answer: Sendable>(_ work: @escaping @MainActor () async -> Answer) async -> Answer {
        let before = lastCall
        let task = Task {
            await before?.value
            return await work()
        }
        lastCall = Task { _ = await task.value }
        return await task.value
    }

    private func show(_ workout: (id: UUID, startedAt: Date, state: TrainPanelState)?, partIsOn: Bool, appIsActive: Bool,
                      alert: TrainPanelAlert?) async {
        if !appIsActive { waitsForReturn = false }
        guard let workout, partIsOn, defaults.object(forKey: Self.preferenceKey) as? Bool ?? true, panels.isAllowed else {
            sent = nil
            // Forgotten, so that one swiped away is back when the switch is next turned on.
            defaults.removeObject(forKey: Self.workoutKey)
            defaults.removeObject(forKey: Self.startedKey)
            await panels.endAll(except: nil)
            return
        }
        if let sent, sent.workoutID == workout.id, workout.state.revision < sent.state.revision { return }
        let shown = panels.shown()
        if let own = shown.first(where: { $0.workoutID == workout.id })?.id {
            if shown.count > 1 { await panels.endAll(except: own) }
            guard alert != nil || sent?.workoutID != workout.id || sent?.state != workout.state else { return }
            await panels.update(own, workout.state, alert: alert)
            sent = (workout.id, workout.state)
            return
        }
        // Another workout's.
        if !shown.isEmpty { await panels.endAll(except: nil) }
        // The system lets an app start one only while it is in front.
        guard appIsActive, !waitsForReturn, !wasSwipedAway(workout.id) else { return }
        // One the system closed can stand there for hours yet, saying what was.
        await panels.endAll(except: nil)
        do {
            _ = try panels.start(.init(workoutID: workout.id, startedAt: workout.startedAt), workout.state)
        } catch {
            waitsForReturn = true
            return
        }
        sent = (workout.id, workout.state)
        defaults.set(workout.id.uuidString, forKey: Self.workoutKey)
        defaults.set(now(), forKey: Self.startedKey)
    }

    /// The system does not tell an app that was asleep who took its panel away.
    /// Before the system's own time is up it can only have been the player, and
    /// they do not want it back for this workout.
    private func wasSwipedAway(_ workout: UUID) -> Bool {
        guard defaults.string(forKey: Self.workoutKey) == workout.uuidString,
              let startedAt = defaults.object(forKey: Self.startedKey) as? Date else { return false }
        return now() < startedAt.addingTimeInterval(Self.longest)
    }
}
