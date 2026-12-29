import Foundation

/// When a run's panel is drawn again, and when it lights the screen. Once every
/// five seconds is as often as anybody reads it, and at once when something turns.
public struct RunPanelPacing: Sendable {
    public enum Moment: Sendable {
        /// Another second.
        case tick
        /// Begun, paused, gone on, another ghost, a level passed, or over.
        case turned
        /// You have gone past your ghost.
        case tookTheLead
        /// Your ghost has gone past you.
        case lostTheLead
    }

    public static let secondsBetweenUpdates = 5.0
    /// The system marks a panel old two minutes after it was last written, at the
    /// soonest. Asked for thirty seconds it takes two minutes all the same.
    public static let secondsUntilStale = 120.0
    /// Two who run side by side go past each other again and again.
    public static let secondsBetweenAlerts = RaceState.secondsBetweenTurns

    private var updatedAt: Date?
    private var alertedAt: Date?

    public init() {}

    /// In front of the player the run's own page says all of this, so nothing lights there.
    public mutating func next(_ moment: Moment, run: TrainPanelState.Run, now: Date, appIsActive: Bool) -> (update: Bool, alert: TrainPanelAlert?) {
        if moment == .tick, let updatedAt {
            let since = now.timeIntervalSince(updatedAt)
            // While paused nothing on it moves but what moves by itself. The phone's clock may have been put back.
            guard run.pausedAt == nil, since >= Self.secondsBetweenUpdates || since < 0 else { return (false, nil) }
        }
        updatedAt = now
        guard moment == .tookTheLead || moment == .lostTheLead, !appIsActive, let ghost = run.ghost,
              alertedAt.map({ abs(now.timeIntervalSince($0)) >= Self.secondsBetweenAlerts }) ?? true else { return (true, nil) }
        alertedAt = now
        return (true, TrainPanelAlert(title: moment == .tookTheLead ? RaceWords.inFront : RaceWords.behind, body: "\(ghost.name) \(ghost.gap)", obeysSoundSwitch: true))
    }
}
