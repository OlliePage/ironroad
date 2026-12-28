import Foundation

/// The moving road of a run or a walk done as a set inside a workout, or the
/// river of a row. Nothing
/// measures how far it goes, so the road passes at last time's pace, or at an
/// ordinary one, and no figure on the screen is taken from it.
public struct SetRoad: Sendable, Equatable {
    public let kit: JourneyKit
    /// Metres a second, for the drawing alone.
    public let speed: Double

    /// Nil for a kind that a runner on a road would draw wrongly, such as a
    /// ride, a swim or stairs. Those keep their clock in the set's own card.
    public init?(activity: ActivityType?, last: LoggedSet? = nil) {
        switch activity {
        case .running: kit = .running
        case .walking, .hiking: kit = .walking
        case .rowing: kit = .rowing
        default: return nil
        }
        guard let metres = last?.distanceMetres, let seconds = last?.durationSeconds, metres > 0,
              PaceUnit.limits.contains(seconds / metres * 1_000) else {
            speed = kit.usualSpeed
            return
        }
        speed = metres / seconds
    }

    /// The same picture at any moment, whether or not those before it were
    /// drawn, so that it is right after the app has been closed.
    public func instant(seconds: Double) -> RaceInstant { RaceInstant(you: max(0, seconds) * speed) }
}
