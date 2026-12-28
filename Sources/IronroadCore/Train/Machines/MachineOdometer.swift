import Foundation

/// This workout's own distance, counted from a machine's running total.
///
/// The figure on a gym machine is not the player's. It may be the last person's,
/// it starts again from 0 at an interval, and it can be read wrongly. So the
/// total here only ever grows, by what the machine can be believed to have
/// counted since START, and nothing is ever guessed in between.
public struct MachineOdometer: Codable, Equatable, Sendable {
    /// What was done about a figure, for the trial record. The last fifty.
    public enum Event: Codable, Equatable, Sendable {
        /// The first figure was somebody else's, and counting began from it.
        case leftover(Double)
        /// The first figure was the player's own, rowed before START.
        case adopted(Double)
        /// The machine began again. The figure it had reached.
        case reset(at: Double)
        /// It rose by this much, which nobody could have done, and none of it was counted.
        case jump(Double)
    }

    private static let mostEvents = 50
    /// Longer than this on the machine's clock, and it was left running.
    private static let longestSeconds = 3.0 * 3_600
    private static let staleSeconds = 3.0
    private static let unsharedSeconds = 5.0

    private let reference: Double
    private let activeSecondsAlready: Double
    private let notBefore: Date?

    /// The workout's distance so far.
    public private(set) var metres = 0.0
    /// How much earlier than START the player had begun on the machine.
    public private(set) var backdateSeconds = 0.0
    public private(set) var events: [Event] = []

    /// The machine's own figures, as last believed.
    private var figure: Double?
    private var machineSeconds: Double?
    /// When `figure` last changed. A machine that moves in steps of a hundredth
    /// of a mile says the same thing many times in between.
    private var changedAt = Date.distantPast
    private var heardAt: Date?
    private var movingSince: Date?
    private var isSetAside = false

    /// - Parameters:
    ///   - activeSecondsAlready: how long the workout had run when the machine was joined.
    ///   - notBefore: the end of the last workout saved here. A piece that began
    ///     before it was paid with that workout.
    public init(kind: MachineKind, activeSecondsAlready: Double = 0, notBefore: Date? = nil) {
        reference = kind.referenceSpeed
        self.activeSecondsAlready = activeSecondsAlready
        self.notBefore = notBefore
    }

    /// While the player is paused and stands beside a belt that runs on, what it
    /// counts is followed and is not theirs. A rower or a bike stops by itself.
    public mutating func setAside(_ on: Bool) { isSetAside = on }

    /// Takes every reading, also one with no distance: only from those can it
    /// tell that a machine shares none.
    public mutating func take(_ reading: MachineReading, at now: Date) {
        heardAt = now
        if reading.isMoving {
            movingSince = movingSince ?? now
        } else if reading.phase != .unknown || reading.metresPerSecond != nil {
            movingSince = nil
        }
        guard let new = reading.metres, new.isFinite, new >= 0 else { return }
        defer { machineSeconds = max(machineSeconds ?? 0, reading.machineSeconds ?? 0) }
        guard let old = figure else {
            begin(at: new, reading, now: now)
            return follow(new, now)
        }
        let believable = 3 * reference * (max(0, now.timeIntervalSince(changedAt)) + 1)
        if new <= old - 3 || (reading.machineSeconds ?? .infinity) <= (machineSeconds ?? 0) - 2 {
            // The new piece counts from 0. After one wild reading, though, the
            // right figure is a fall too, and would count the whole row twice.
            note(.reset(at: old))
            if new <= believable { count(new) }
            machineSeconds = nil
            follow(new, now)
        } else if new - old > believable {
            note(.jump(new - old))
            follow(new, now)
        } else if new > old {
            count(new - old)
            follow(new, now)
        }
        // A smaller fall is held, so that what comes back is not counted twice.
    }

    /// The first figure of all: the player's if they are rowing now and could
    /// have rowed it in the time the machine says, and else somebody else's.
    private mutating func begin(at new: Double, _ reading: MachineReading, now: Date) {
        if reading.isMoving, let seconds = reading.machineSeconds, seconds <= Self.longestSeconds, new <= 2 * reference * seconds,
           now.addingTimeInterval(-seconds) >= notBefore ?? .distantPast {
            metres = new
            backdateSeconds = max(0, seconds - activeSecondsAlready)
            if new > 0 { note(.adopted(new)) }
        } else if new > 0 {
            note(.leftover(new))
        }
    }

    private mutating func count(_ rise: Double) { if !isSetAside { metres += rise } }

    private mutating func follow(_ new: Double, _ now: Date) { (figure, changedAt) = (new, now) }

    private mutating func note(_ event: Event) { events = events.suffix(Self.mostEvents - 1) + [event] }

    /// Nothing has been heard for three seconds, or yet.
    public func isStale(at now: Date) -> Bool {
        guard let heardAt else { return true }
        return now.timeIntervalSince(heardAt) >= Self.staleSeconds
    }

    /// The machine has been moving for five seconds and has given no total.
    public func sharesNoDistance(at now: Date) -> Bool {
        guard figure == nil, let movingSince, let heardAt else { return false }
        return min(now, heardAt).timeIntervalSince(movingSince) >= Self.unsharedSeconds
    }
}

extension MachineKind {
    /// Metres a second at an ordinary effort, which is what scoring goes by.
    /// Skiing is not scored by distance, and borrows rowing's.
    var referenceSpeed: Double {
        let activity: ActivityType = switch self {
        case .rowing, .skiing: .rowing
        case .cycling: .cycling
        case .running: .running
        }
        return ActivityScoring.Rules.v6.registry[activity]?.referenceSpeedMetresPerSecond ?? 500 / 150
    }
}
