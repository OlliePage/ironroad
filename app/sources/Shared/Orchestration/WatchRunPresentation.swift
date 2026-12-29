import Foundation
import IronroadCore

/// The words above the road on the wrist: whoever you race and the metres
/// between you, or that one of you has just gone past.
public enum WatchRunBadge: Equatable, Sendable {
    /// Longer than on the iPhone, because a wrist takes a moment to come up.
    public static let frontSeconds = 3.0

    case inFront
    /// They have just gone past you.
    case behind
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
        if let fell = race.wasPassedAt, (0..<Self.frontSeconds).contains(seconds - fell) {
            self = .behind
            return
        }
        self.init(name: ghost.name, gap: race.instant(atRaceSeconds: seconds).gap, kit: race.kit)
    }

    /// From the road itself, where the iPhone does the measuring.
    public init?(_ instant: RaceInstant, kit: JourneyKit) {
        if let front = instant.inFrontFor, front < Self.frontSeconds {
            self = .inFront
            return
        }
        if let behind = instant.behindFor, behind < Self.frontSeconds {
            self = .behind
            return
        }
        guard let name = instant.name else { return nil }
        self.init(name: name, gap: instant.gap, kit: kit)
    }

    private init(name: String, gap: Double, kit: JourneyKit) {
        self = .ghost(name: name, gap: RaceWords.gap(gap), isInFront: gap.rounded() >= 0,
                      edge: GhostScale.isOnScreen(gap: gap / kit.metresToOne) ? nil : gap > 0 ? .behind : .ahead)
    }
}

/// The one moment at which going past somebody is felt, or being passed. It is told
/// every second, and says so once for each time.
public struct OvertakeTap: Equatable, Sendable {
    private var passed: Double?, fell: Double?

    public init() {}

    /// An old one is only noted: the app was closed when it happened.
    public mutating func due(_ body: RunBody?, at now: Date) -> GhostTurn? {
        guard let body, let race = body.race else { return nil }
        let seconds = body.clock.raceSeconds(at: now)
        func isNew(_ at: Double) -> Bool { seconds - at < WatchRunBadge.frontSeconds }
        // It goes past you while you stand as well.
        if let at = race.wasPassedAt, at != fell {
            fell = at
            if isNew(at) { return .itPassed }
        }
        guard let at = race.passedAt, at != passed else { return nil }
        passed = at
        return !body.clock.isPaused && isNew(at) ? .youPassed : nil
    }
}
