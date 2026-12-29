import Foundation

/// A timed hold while it is being done. It keeps when it began and how long it
/// is to be, and never a count, so it is right after a lock, a call or a closed
/// app.
public struct HoldClock: Codable, Equatable, Sendable {
    /// Hands are wanted on the floor before the clock counts.
    public static let secondsToGetReady = 5
    public static let longerBy = 15, usualSeconds = 30, longestSeconds = 3_600

    public let row: LiveWorkout.RowReference
    public let startedAt: Date
    public private(set) var targetSeconds: Int

    public init(row: LiveWorkout.RowReference, tappedAt: Date, targetSeconds: Int) {
        self.row = row
        startedAt = tappedAt.addingTimeInterval(TimeInterval(Self.secondsToGetReady))
        self.targetSeconds = min(max(1, targetSeconds), Self.longestSeconds)
    }

    public enum Phase: Equatable, Sendable {
        case gettingReady(Int)
        /// `fill` is how much of the ring is green, and moves between seconds.
        case holding(elapsed: Int, left: Int, fill: Double)
        case done
    }

    public var tappedAt: Date { startedAt.addingTimeInterval(-TimeInterval(Self.secondsToGetReady)) }
    public var endsAt: Date { startedAt.addingTimeInterval(TimeInterval(targetSeconds)) }

    public func phase(at now: Date) -> Phase {
        guard now >= startedAt else {
            return .gettingReady(min(Self.secondsToGetReady, Int(startedAt.timeIntervalSince(now).rounded(.up))))
        }
        guard now < endsAt else { return .done }
        let held = now.timeIntervalSince(startedAt)
        return .holding(elapsed: Int(held), left: targetSeconds - Int(held), fill: held / Double(targetSeconds))
    }

    /// Once it has ended it is logged, and nothing can be put on it.
    public mutating func holdLonger(now: Date) {
        guard now < endsAt else { return }
        targetSeconds = min(targetSeconds + Self.longerBy, Self.longestSeconds)
    }

    /// The routine's, else last time's, else what a set added on the day was
    /// copied from, else half a minute.
    public static func target(_ row: LiveWorkout.SetRow, last: LoggedSet?) -> Int {
        let seconds = [row.target, last, row.set].lazy.compactMap { $0?.durationSeconds }.first
        return min(max(1, Int((seconds ?? Double(usualSeconds)).rounded())), longestSeconds)
    }

    /// Where last time ended, 0 to 1 round the ring. None when it was longer
    /// than this one is to be: the words say how long it was.
    public static func mark(last: Double?, targetSeconds: Int) -> Double? {
        last.flatMap { $0 > 0 && $0 <= Double(targetSeconds) ? $0 / Double(targetSeconds) : nil }
    }
}

extension LiveWorkout {
    /// START on the current set, when that is a hold.
    public mutating func startHold(targetSeconds: Int, at instant: Date) {
        guard let current, hold == nil, let templateID = block(current.block)?.templateID,
              figures.exercises.first(where: { $0.templateID == templateID })?.entryKind == .timed else { return }
        // A second press of Stop or HOLD LONGER lands here once the set is
        // logged, and must not start the next one.
        if let lastLoggedAt, (0..<1).contains(instant.timeIntervalSince(lastLoggedAt)) { return }
        endRest()
        // Started from the rest road, it may be the exercise after the one in hand.
        if let next { bringForward(next) }
        hold = HoldClock(row: current, tappedAt: instant, targetSeconds: targetSeconds)
    }

    public mutating func holdLonger(now: Date) { hold?.holdLonger(now: now) }

    /// A hold whose time is up is logged as of the moment it was, whenever that
    /// is noticed: nobody can press a button in a plank.
    public mutating func settleHold(now: Date) {
        guard let hold, now >= hold.endsAt else { return }
        endHold(hold, seconds: hold.targetSeconds, at: hold.endsAt)
    }

    /// Stop logs the whole seconds held so far. Before the first of them it was
    /// a false start, and the ring goes back.
    public mutating func stopHold(now: Date) {
        settleHold(now: now)
        guard let hold else { return }
        guard case .holding(let elapsed, _, _) = hold.phase(at: now), elapsed > 0 else {
            self.hold = nil
            return
        }
        endHold(hold, seconds: elapsed, at: now)
    }

    private mutating func endHold(_ hold: HoldClock, seconds: Int, at instant: Date) {
        self.hold = nil
        guard row(hold.row)?.loggedAt == nil else { return }
        try? log(.hold(seconds: Double(seconds)), in: hold.row, at: instant)
    }
}
