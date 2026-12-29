import Foundation

/// When a run, a walk, a row or a ride was last known to be going on: by its
/// metres, the turns of the pedals, a heart at work, or a press. One that was
/// left going is taken to have ended half an hour after that, as a lift is after
/// its last set. A pause is no silence, because the player said so.
public struct OutingSigns: Codable, Sendable, Equatable {
    /// As the lifts have them.
    public static let longestTail = LiveWorkout.longestTail
    public static let longest: TimeInterval = LoggedWorkoutLimits.length

    /// Metres are looked at so many at a time, and slower than this nobody is on
    /// their way: it is GPS wandering in a room, or a walk to the kitchen.
    private static let leg = 50.0, slowest = 0.25
    /// Once it has been silent for longer than the tail it goes on only when it
    /// has been seen to for this long, with no gap longer than that. Otherwise
    /// the first steps of the next morning would make a night of it.
    private static let backAfter: TimeInterval = 600, longestGap: TimeInterval = 300

    /// Nil while nothing has measured anything, and then nobody can say that it stopped.
    public private(set) var last: Date?
    private var metres = 0.0
    private var at: Date
    private var backSince: Date?
    private var backUntil: Date?

    public init(startedAt: Date) { at = startedAt }

    /// The total as it stands.
    mutating func reach(_ total: Double, at now: Date) {
        let gain = total - metres
        guard gain >= Self.leg else { return }
        if gain >= now.timeIntervalSince(at) * Self.slowest {
            // All of it was on the way, also what comes at once after the app was closed.
            saw(from: at, to: now)
        } else {
            // Some of it was. Nobody knows when, so it is taken to have come first.
            last = min(now, (last ?? at).addingTimeInterval(gain / Self.slowest))
        }
        (metres, at) = (total, now)
    }

    /// Pedals that turn, or a heart at work.
    mutating func saw(at now: Date) { saw(from: now, to: now) }

    /// A press says that the player is there, and nothing of whether anything measures them.
    mutating func pressed(at now: Date) { if last != nil { saw(at: now) } }

    private mutating func saw(from: Date, to now: Date) {
        guard let last, from.timeIntervalSince(last) > Self.longestTail else {
            self.last = max(last ?? now, now)
            (backSince, backUntil) = (nil, nil)
            return
        }
        let since = backUntil.flatMap { from.timeIntervalSince($0) <= Self.longestGap ? backSince : nil } ?? from
        (backSince, backUntil) = (since, now)
        guard now.timeIntervalSince(since) >= Self.backAfter else { return }
        self.last = now
        (backSince, backUntil) = (nil, nil)
    }

    /// A pause has ended, and none of it counts.
    mutating func waited(from pausedAt: Date, to now: Date) {
        let pause = max(0, now.timeIntervalSince(pausedAt))
        last = last?.addingTimeInterval(pause)
        (backSince, backUntil) = (nil, nil)
        at = now
    }

    /// The player says that they were at it all along.
    mutating func wentOn(until now: Date) {
        if last != nil { last = now }
        (backSince, backUntil, at) = (nil, nil, now)
    }

    /// When it ended, with Finish pressed at `now` and the last known of it at `last`.
    static func end(after last: Date?, startedAt: Date, finishedAt now: Date) -> Date {
        min(now, startedAt.addingTimeInterval(longest), last?.addingTimeInterval(longestTail) ?? now)
    }
}

/// Finish was pressed long after a run was over. What was there then is kept, so
/// that the time can be put right, and Keep going loses nothing.
public struct LeftGoing: Codable, Sendable, Equatable {
    public enum Reason: String, Codable, Sendable {
        /// Half an hour after the last thing measured.
        case silent
        /// No outing is longer than a day.
        case aDay
        /// Nothing ever measured it, so it is as long as it says, and that is very long.
        case neverMeasured
        /// Only a pause was cut short, and there is nothing to say.
        case paused
    }

    /// Longer than this, with nothing to show for it, and the player is asked.
    static let longUnmeasured: TimeInterval = 10_800
    /// Less is no matter.
    static let least: TimeInterval = 60

    public let reason: Reason
    /// When it was last known to go on.
    public let last: Date?
    let pressedAt: Date
    /// As it stood at the press.
    var clock: ActiveClock
}

extension RunBody {
    /// What tells that it goes on. Its metres tell it too, by themselves (`reach`).
    public enum Sign: Sendable {
        /// Pedals turned, or a heart was at work.
        case atWork(Date)
        /// A button was pressed.
        case pressed(Date)
        /// A pause ended.
        case waited(from: Date, to: Date)
    }

    public mutating func saw(_ sign: Sign) {
        switch sign {
        case .atWork(let now): signs?.saw(at: now)
        case .pressed(let now): signs?.pressed(at: now)
        case .waited(let pausedAt, let now): signs?.waited(from: pausedAt, to: now)
        }
    }

    /// Finish. One that was left going ended before it.
    public mutating func finish(at now: Date) {
        clock.pause(at: now)
        finishPressedAt = now
        // One that an older build began ends when Finish is pressed, as it always did.
        guard let signs else { return }
        // A stretch ends by itself, so only a pause of it can be left, and that says when it began.
        let whole = clock, last = stretches == nil ? signs.last : whole.pausedAt
        let seconds = whole.activeSeconds(at: now), end = OutingSigns.end(after: last, startedAt: clock.startedAt, finishedAt: now)
        guard end < now else {
            if last == nil, seconds >= LeftGoing.longUnmeasured {
                leftGoing = LeftGoing(reason: .neverMeasured, last: nil, pressedAt: now, clock: whole)
            }
            return
        }
        clock = whole.stopped(at: end)
        finishPressedAt = end
        let reason: LeftGoing.Reason = seconds - clock.activeSeconds(at: end) < LeftGoing.least ? .paused
            : last == nil || end >= clock.startedAt.addingTimeInterval(OutingSigns.longest) ? .aDay : .silent
        leftGoing = LeftGoing(reason: reason, last: last, pressedAt: now, clock: whole)
    }

    /// Whether the finish says that it ended by itself, or may have, and lets the time be put right.
    public var asksHowLong: Bool { leftGoing.map { $0.reason != .paused } ?? false }

    /// The longest that it can have been: until Finish was pressed, and never over a day.
    public var longestActiveSeconds: Double {
        guard let left = leftGoing else { return clock.activeSeconds(at: finishPressedAt ?? clock.startedAt) }
        return left.clock.stopped(at: min(left.pressedAt, clock.startedAt.addingTimeInterval(OutingSigns.longest))).activeSeconds(at: clock.startedAt)
    }

    /// The time it took, from the player.
    public mutating func put(activeSeconds: Double) {
        guard asksHowLong, let left = leftGoing, activeSeconds.isFinite, activeSeconds >= 1 else { return }
        let end = left.clock.instant(ofActive: min(activeSeconds, longestActiveSeconds))
        clock = left.clock.stopped(at: end)
        finishPressedAt = end
    }

    /// Keep going: they were at it all along, and it had not ended.
    public mutating func takeBackTheEnd() {
        guard let left = leftGoing else { return }
        (clock, finishPressedAt, leftGoing) = (left.clock, left.pressedAt, nil)
        signs?.wentOn(until: left.pressedAt)
    }

    /// Save. What came after it had ended does not go with it.
    public mutating func cutToItsEnd() {
        guard leftGoing != nil, let end = finishPressedAt else { return }
        track = Array(track.prefix(Int(clock.raceSeconds(at: end) / Double(ActivityTrackSubmission.stepSeconds))))
        zones.cut(to: clock.activeSeconds(at: end))
        power?.cut(to: end)
    }
}
