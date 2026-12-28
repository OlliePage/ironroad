import Foundation
import IronroadCore

/// The words above the road on the wrist: whoever you race and the metres
/// between you, or that you have just gone past.
public enum WatchRunBadge: Equatable, Sendable {
    /// Longer than on the iPhone, because a wrist takes a moment to come up.
    public static let frontSeconds = 3.0

    case inFront
    /// `edge` is the side they went off, when they are off the screen.
    case ghost(name: String, gap: String, isInFront: Bool, edge: JourneyFrame.Side?)

    /// Nil with nobody to race, with nothing to measure by, and while paused.
    public init?(_ reading: RunReading) {
        let body = reading.body
        guard reading.isMeasured, body.metres != nil, !body.clock.isPaused, let race = body.race, let ghost = race.race.ghost else { return nil }
        let seconds = body.clock.raceSeconds(at: reading.now)
        if let passed = race.passedAt, (0..<Self.frontSeconds).contains(seconds - passed) {
            self = .inFront
            return
        }
        let gap = race.instant(atRaceSeconds: seconds).gap
        self = .ghost(name: ghost.name, gap: RaceWords.gap(gap), isInFront: gap.rounded() >= 0,
                      edge: GhostScale.isOnScreen(gap: gap) ? nil : gap > 0 ? .behind : .ahead)
    }
}

/// The one moment at which passing somebody is felt. It is told every second,
/// and says yes once for each time you go past.
public struct OvertakeTap: Equatable, Sendable {
    private var told: Double?

    public init() {}

    /// An old one is only noted: the app was closed when it happened.
    public mutating func isDue(_ body: RunBody?, at now: Date) -> Bool {
        guard let body, let passed = body.race?.passedAt, passed != told else { return false }
        told = passed
        return !body.clock.isPaused && body.clock.raceSeconds(at: now) - passed < WatchRunBadge.frontSeconds
    }
}
