import Foundation

/// This workout's own distance, counted from a machine's running total.
///
/// The figure on a gym machine is not the player's. It may be the last person's,
/// it starts again from 0 at an interval, and it can be read wrongly. So the
/// total here only ever grows, by what the machine can be believed to have
/// counted since START, and nothing is ever guessed in between. Where it could
/// be somebody else by now, what comes is held until the player has said.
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
        /// Whoever is on it may no longer be the player (`MachineTurn`). The workout's metres then.
        case doubt(at: Double)
        /// What the player said of the metres that came in doubt.
        case answered(isOurs: Bool, Double)
    }

    private static let mostEvents = 50
    /// Longer than this on the machine's clock, and it was left running.
    private static let longestSeconds = 3.0 * 3_600
    private static let staleSeconds = 3.0
    private static let unsharedSeconds = 5.0
    /// Less than this on a machine is not worth a question.
    private static let leastUnderWay = 10.0

    private let reference: Double
    private let secondsAlready: Double
    private let isOurs: Bool
    private let notBefore: Date?

    /// The workout's distance so far.
    public private(set) var metres = 0.0
    /// How much earlier than START the player had begun on the machine.
    public private(set) var backdateSeconds = 0.0
    public private(set) var events: [Event] = []

    /// The machine's own figures, as last believed.
    public private(set) var figure: Double?
    public private(set) var machineSeconds: Double?
    /// When `figure` last changed. A machine that moves in steps of a hundredth
    /// of a mile says the same thing many times in between.
    private var changedAt = Date.distantPast
    public private(set) var heardAt: Date?
    /// When a figure last came, the same one or another.
    private var figuredAt: Date?
    private var movingSince: Date?
    /// The machine moved for five seconds and gave no total. Only its effort can be followed.
    public private(set) var hasNoTotal = false
    private var isSetAside = false
    private var turn = MachineTurn()
    /// Metres that came in doubt, which count only when the player says that they are theirs.
    public private(set) var held = 0.0

    /// - Parameters:
    ///   - secondsAlready: how long ago START was when the machine was first heard.
    ///   - isOurs: the player has said that what is on the machine is theirs.
    ///   - notBefore: the end of the last workout saved here. A piece that began
    ///     before it was paid with that workout.
    public init(kind: MachineKind, secondsAlready: Double = 0, isOurs: Bool = false, notBefore: Date? = nil) {
        reference = kind.referenceSpeed
        self.secondsAlready = secondsAlready
        self.isOurs = isOurs
        self.notBefore = notBefore
    }

    /// While the player is paused and stands beside a belt that runs on, what it
    /// counts is followed and is not theirs. A rower or a bike stops by itself.
    public mutating func setAside(_ on: Bool) { isSetAside = on }

    /// Whether what it counts now waits for the player's word.
    public var isInDoubt: Bool { turn.isInDoubt && !isSetAside }

    /// The player pressed something, so what comes next is theirs. What is held still waits for an answer.
    public mutating func press(at now: Date) { turn.press(at: now) }

    /// The answer about what is `held`. Not theirs, and nothing more counts
    /// until they go on (`setAside`), because somebody else is on the machine.
    public mutating func settle(isOurs: Bool, at now: Date) {
        note(.answered(isOurs: isOurs, held))
        if isOurs {
            metres += held
            press(at: now)
        } else if turn.isInDoubt {
            isSetAside = true
        }
        held = 0
    }

    /// Takes every reading, also one with no distance: only from those can it
    /// tell that a machine shares none.
    public mutating func take(_ reading: MachineReading, at now: Date) {
        heardAt = now
        if reading.isMoving {
            movingSince = movingSince ?? now
        } else if reading.phase != .unknown || reading.metresPerSecond != nil {
            movingSince = nil
        }
        guard let new = reading.metres, new.isFinite, new >= 0 else {
            if sharesNoDistance(at: now) { hasNoTotal = true }
            if hasNoTotal { followEffort(reading, now) }
            return
        }
        let away = figuredAt.map { now.timeIntervalSince($0) } ?? 0
        figuredAt = now
        defer { machineSeconds = max(machineSeconds ?? 0, reading.machineSeconds ?? 0) }
        guard let old = figure else {
            begin(at: new, reading, now: now)
            return follow(new, now)
        }
        let believable = 3 * reference * (max(0, now.timeIntervalSince(changedAt)) + 1)
        let hasBegunAgain = new <= old - 3 || (reading.machineSeconds ?? .infinity) <= (machineSeconds ?? 0) - 2
        let rise = hasBegunAgain ? new : new - old, isRowed = rise > 0 && rise <= believable
        // Concept2 says what it is doing, and an interval of its own begins from 0 again in the same piece.
        let isOver = [.finished, .ready].contains(reading.phase) || hasBegunAgain && (reading.phase == .unknown || away > Self.staleSeconds)
        watch(isWorked: isRowed, isOver: isOver, hasBegunAgain: hasBegunAgain, reading, now)
        if hasBegunAgain {
            // The new piece counts from 0. After one wild reading, though, the
            // right figure is a fall too, and would count the whole row twice.
            note(.reset(at: old))
            if isRowed { count(rise) }
            machineSeconds = nil
            follow(new, now)
        } else if isRowed {
            count(rise)
            follow(new, now)
        } else if rise > 0 {
            note(.jump(rise))
            follow(new, now)
        }
        // A smaller fall is held, so that what comes back is not counted twice.
    }

    /// The first figure of all. A piece that somebody left unfinished still says
    /// that it is under way, its clock may still be running, and it climbs again
    /// at the next person's first stroke. Nothing the machine sends tells it from
    /// the player's own, so it counts only when the player has said so, or when
    /// the machine's clock says that it began after START.
    private mutating func begin(at new: Double, _ reading: MachineReading, now: Date) {
        guard new > 0 else { return }
        guard let seconds = Self.believable(new, reading, reference: reference, now: now, notBefore: notBefore),
              isOurs || reading.isMoving && seconds <= secondsAlready else { return note(.leftover(new)) }
        metres = new
        backdateSeconds = max(0, seconds - secondsAlready)
        turn.take(isWorked: true, isOver: false, machineSeconds: 0, at: now)
        note(.adopted(new))
    }

    /// The machine's seconds for a first figure that one person could have done
    /// in them since `notBefore`. Nil for any other.
    private static func believable(_ metres: Double, _ reading: MachineReading, reference: Double, now: Date, notBefore: Date?) -> Double? {
        guard let seconds = reading.machineSeconds, seconds <= longestSeconds, metres <= 2 * reference * seconds,
              now.addingTimeInterval(-seconds) >= notBefore ?? .distantPast else { return nil }
        return seconds
    }

    /// What stands on a machine before START and could be the player's, for the
    /// question on the page: metres under way, and how long they took.
    /// - Parameter counted: this machine's figures when a workout on it was last
    ///   saved here. As much or more on it is that piece again, unless it has begun anew.
    public static func underWay(_ reading: MachineReading, kind: MachineKind, now: Date, notBefore: Date? = nil,
                                counted: MachineFigures? = nil) -> MachineFigures? {
        guard let metres = reading.metres, metres >= leastUnderWay, [.moving, .resting, .unknown].contains(reading.phase),
              let seconds = believable(metres, reading, reference: kind.referenceSpeed, now: now, notBefore: notBefore) else { return nil }
        if let counted, metres >= counted.metres, seconds >= counted.seconds { return nil }
        return MachineFigures(metres: metres, seconds: seconds)
    }

    /// The machine's own figures now, to know the same piece by.
    public var figures: MachineFigures? { figure.map { MachineFigures(metres: $0, seconds: machineSeconds ?? 0) } }

    private mutating func count(_ rise: Double) {
        guard !isSetAside else { return }
        if turn.isInDoubt { held += rise } else { metres += rise }
    }

    /// A machine with no total, as a bike that shares only its watts.
    private mutating func followEffort(_ reading: MachineReading, _ now: Date) {
        let hasBegunAgain = (reading.machineSeconds ?? .infinity) <= (machineSeconds ?? 0) - 2
        watch(isWorked: reading.isMoving, isOver: hasBegunAgain, hasBegunAgain: hasBegunAgain, reading, now)
        if let seconds = reading.machineSeconds { machineSeconds = hasBegunAgain ? seconds : max(machineSeconds ?? 0, seconds) }
    }

    private mutating func watch(isWorked: Bool, isOver: Bool, hasBegunAgain: Bool, _ reading: MachineReading, _ now: Date) {
        let was = turn.isInDoubt, seconds = reading.machineSeconds.map { hasBegunAgain ? $0 : $0 - (machineSeconds ?? 0) } ?? 0
        turn.take(isWorked: isWorked, isOver: isOver, machineSeconds: seconds, at: now)
        if !was, isInDoubt { note(.doubt(at: metres)) }
    }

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

/// What stood on a machine's own screen at one moment.
public struct MachineFigures: Codable, Equatable, Sendable {
    public let metres: Double
    public let seconds: Double

    public init(metres: Double, seconds: Double) {
        self.metres = metres
        self.seconds = seconds
    }
}

/// The machine a workout is joined to, kept with it, so that the app can be
/// closed and opened again part way and go on counting from where it was.
public struct SavedMachine: Codable, Equatable, Sendable {
    public let id: UUID
    public var odometer: MachineOdometer

    public init(id: UUID, odometer: MachineOdometer) {
        self.id = id
        self.odometer = odometer
    }
}
