import Foundation

/// The time of a run, as dates and never as a counter, so that it is right
/// again after the app was asleep or closed.
///
/// It gives two times. The time shown, and paid, leaves pauses out. The race
/// runs from START and never stops (Ollie, 28 December 2026), so a ghost, a
/// medal and the ten-second track all go by `raceSeconds`.
public struct ActiveClock: Codable, Sendable, Equatable {
    public let startedAt: Date
    /// Active time up to the pause or resume before now.
    private var before = 0.0
    /// Nil while paused.
    private var runningSince: Date?
    /// Nil while running.
    public private(set) var pausedAt: Date?
    private var ended: [DateInterval] = []
    /// The latest instant it has been told of. A phone whose clock is put back
    /// during a run waits here until the time has come round again.
    private var latest: Date

    public init(startedAt: Date) {
        self.startedAt = startedAt
        runningSince = startedAt
        latest = startedAt
    }

    public var isPaused: Bool { runningSince == nil }

    /// Tells it what time it is, so that neither time ever goes back.
    public mutating func reach(_ at: Date) { latest = max(latest, at) }

    public mutating func pause(at: Date) {
        reach(at)
        guard let since = runningSince else { return }
        before += latest.timeIntervalSince(since)
        (runningSince, pausedAt) = (nil, latest)
    }

    public mutating func resume(at: Date) {
        reach(at)
        guard let pausedAt else { return }
        if latest > pausedAt { ended.append(DateInterval(start: pausedAt, end: latest)) }
        (runningSince, self.pausedAt) = (latest, nil)
    }

    /// The time since then was no pause after all, as far as the pause it is in goes.
    public mutating func countAfterAll(from: Date) {
        if let pausedAt, from >= pausedAt {
            reach(from)
            if from > pausedAt { ended.append(DateInterval(start: pausedAt, end: from)) }
            (runningSince, self.pausedAt) = (from, nil)
        } else if let index = ended.lastIndex(where: { $0.start <= from && from < $0.end }) {
            let pause = ended.remove(at: index)
            before += pause.end.timeIntervalSince(from)
            if from > pause.start { ended.insert(DateInterval(start: pause.start, end: from), at: index) }
        }
    }

    /// This pause ended then, and another began: Finish was pressed over it.
    public mutating func pauseAfresh(from: Date) {
        guard let pausedAt, from > pausedAt else { return }
        ended.append(DateInterval(start: pausedAt, end: from))
        self.pausedAt = from
    }

    /// The same clock as it stood at an instant that may be long past, and
    /// stopped there. Within a pause it had stopped already.
    public func stopped(at end: Date) -> ActiveClock {
        var clock = self
        clock.latest = max(startedAt, end)
        clock.ended = ended.filter { $0.end <= clock.latest }
        let pause = ended.first { $0.start < clock.latest && clock.latest < $0.end }?.start ?? pausedAt
        let stop = min(clock.latest, pause ?? clock.latest)
        clock.before = stop.timeIntervalSince(startedAt) - clock.ended.reduce(0) { $0 + $1.duration }
        (clock.runningSince, clock.pausedAt) = (nil, stop)
        return clock
    }

    /// When so much active time had gone by.
    public func instant(ofActive seconds: Double) -> Date {
        var at = startedAt.addingTimeInterval(seconds)
        for pause in ended where pause.start < at { at.addTimeInterval(pause.duration) }
        return at
    }

    /// Every pause up to an instant, for Apple Health to leave out.
    public func pauses(until end: Date) -> [DateInterval] {
        let all = ended + (pausedAt.map { $0 < end ? [DateInterval(start: $0, end: end)] : [] } ?? [])
        return all.filter { $0.end <= end }
    }

    public func activeSeconds(at: Date) -> Double {
        before + (runningSince.map { max(latest, at).timeIntervalSince($0) } ?? 0)
    }

    /// From START, pauses and all.
    public func raceSeconds(at: Date) -> Double { max(latest, at).timeIntervalSince(startedAt) }

    /// The time shown is the time since this instant, for as long as the clock
    /// runs. It stands still until a pause has ended, and then it has moved on.
    public var countsFrom: Date { (runningSince ?? pausedAt ?? startedAt).addingTimeInterval(-before) }

    /// How long this pause has lasted. Nil while running.
    public func pausedFor(at: Date) -> Double? {
        pausedAt.map { max(latest, at).timeIntervalSince($0) }
    }
}
