import Foundation

/// The heart rate of one workout, every reading as it came, so that it can be
/// raced later second by second (Ollie, 29 December 2026). It keeps beats and no
/// speed: a race works both riders out by the maximum and the resting rate of today.
///
/// It is the player's heart. It stays on the device that heard it, out of the
/// backup and out of everything that is sent.
public struct HeartTrace: Codable, Sendable, Equatable {
    public struct Reading: Codable, Sendable, Equatable {
        /// From START, which goes on through a pause, to when it was measured and not to when it arrived.
        public let raceSeconds: Double
        public let beats: Double

        public init(raceSeconds: Double, beats: Double) {
            self.raceSeconds = raceSeconds
            self.beats = beats
        }

        public init(_ reading: HeartRateReading, startedAt: Date) {
            self.init(raceSeconds: reading.at.timeIntervalSince(startedAt), beats: reading.beats)
        }

        /// False before START, and for what is no heart rate.
        public var isOne: Bool { raceSeconds.isFinite && raceSeconds >= 0 && beats.isFinite && beats > 0 }
    }

    /// The way it went, for a ghost.
    public struct Road: Sendable, Equatable {
        /// The total at the end of every second of race time.
        public let track: [Double]
        /// At the very end, which may be part of a second later.
        public let metres: Double

        public init(track: [Double], metres: Double) {
            self.track = track
            self.metres = metres
        }
    }

    /// The nearest reading stands for this long before the first and after the last. Then nobody knows.
    static let holds = 60.0
    /// Less than this much of it heard, or shorter than this, is nobody to race.
    static let leastHeard = 0.8
    public static let leastSeconds = 300.0

    /// In the order they were measured.
    public private(set) var readings: [Reading] = []
    /// In race time.
    public private(set) var pauses: [ClosedRange<Double>] = []
    public private(set) var raceSeconds = 0.0

    public init() {}

    /// From the disk, where the readings are in the order they were heard.
    public init(readings: [Reading], pauses: [ClosedRange<Double>], raceSeconds: Double) {
        readings.forEach { hear($0) }
        self.pauses = pauses
        self.raceSeconds = raceSeconds
    }

    /// Takes in a reading. One that comes late goes to its own place, and one that was heard before is left out.
    public mutating func hear(_ reading: HeartRateReading, startedAt: Date) { hear(Reading(reading, startedAt: startedAt)) }

    private mutating func hear(_ reading: Reading) {
        guard reading.isOne else { return }
        let place = readings.lastIndex { $0.raceSeconds <= reading.raceSeconds }
        guard place.map({ readings[$0].raceSeconds < reading.raceSeconds }) ?? true else { return }
        readings.insert(reading, at: place.map { $0 + 1 } ?? 0)
    }

    /// Takes its length and its pauses from the workout's own clock, which may
    /// have changed its mind about one.
    public mutating func follow(_ clock: ActiveClock, until end: Date) {
        raceSeconds = max(0, end.timeIntervalSince(clock.startedAt))
        pauses = clock.pauses(until: end).map {
            max(0, $0.start.timeIntervalSince(clock.startedAt))...max(0, $0.end.timeIntervalSince(clock.startedAt))
        }
    }

    // MARK: - What it says

    /// The heart at one moment: in a straight line between two readings. Nil where nobody knows.
    public func beats(at seconds: Double) -> Double? {
        var place = 0
        return beats(at: seconds, from: &place)
    }

    public func road(reference: CardioXP.HeartRateReference, constants: CardioXP.Constants, usual: Double) -> Road {
        var track: [Double] = [], metres = 0.0
        eachSecond { second in
            if let beats = second.beats, second.active > 0 {
                metres += second.active * HeartRoad.speed(beats: beats, reference: reference, constants: constants, usual: usual)
            }
            if second.isWhole { track.append(metres) }
        }
        return Road(track: track, metres: metres)
    }

    /// Of the time without its pauses, how much had a reading no older than one may be to be shown. From 0 to 1.
    public var heard: Double {
        var active = 0.0, known = 0.0
        eachSecond { second in
            active += second.active
            if second.age.map({ $0 <= HeartRateReading.freshSeconds }) == true { known += second.active }
        }
        return active > 0 ? known / active : 0
    }

    /// Whether anybody can be raced on it.
    public var canBeRaced: Bool {
        raceSeconds - pauses.reduce(0) { $0 + $1.upperBound - $1.lowerBound } >= Self.leastSeconds && heard >= Self.leastHeard
    }

    /// Over the time without its pauses. Nil when nothing was heard.
    public var averageBeats: Double? {
        var seconds = 0.0, sum = 0.0
        eachSecond { second in
            guard let beats = second.beats else { return }
            seconds += second.active
            sum += second.active * beats
        }
        return seconds > 0 ? sum / seconds : nil
    }

    // MARK: - Second by second

    private struct Second {
        /// How much of it was no pause.
        let active: Double
        /// In the middle of it.
        let beats: Double?
        /// Since the reading before.
        let age: Double?
        /// False for the piece of one at the very end.
        let isWhole: Bool
    }

    private func eachSecond(_ take: (Second) -> Void) {
        var place = 0, from = 0.0
        while from < raceSeconds {
            let to = min(from + 1, raceSeconds), middle = (from + to) / 2
            let paused = pauses.reduce(0) { $0 + max(0, min($1.upperBound, to) - max($1.lowerBound, from)) }
            let beats = beats(at: middle, from: &place)
            let last = readings.indices.contains(place) && readings[place].raceSeconds <= middle ? readings[place] : nil
            take(Second(active: max(0, to - from - paused), beats: beats, age: last.map { middle - $0.raceSeconds }, isWhole: to - from == 1))
            from = to
        }
    }

    /// `place` is the last reading before the moment, and is where the next, later moment begins to look.
    private func beats(at seconds: Double, from place: inout Int) -> Double? {
        guard let first = readings.first, let last = readings.last else { return nil }
        if seconds <= first.raceSeconds { return first.raceSeconds - seconds <= Self.holds ? first.beats : nil }
        while place + 1 < readings.count, readings[place + 1].raceSeconds <= seconds { place += 1 }
        guard place + 1 < readings.count else { return seconds - last.raceSeconds <= Self.holds ? last.beats : nil }
        let before = readings[place], after = readings[place + 1]
        return before.beats + (after.beats - before.beats) * (seconds - before.raceSeconds) / (after.raceSeconds - before.raceSeconds)
    }
}

extension HeartTrace {
    /// Of a workout that another app recorded: its readings, and when it was paused and went on. A pause with no end
    /// lasts to the end of the workout.
    public init(startedAt: Date, endedAt: Date, readings: [HeartRateReading], turns: [(at: Date, isPause: Bool)]) {
        var clock = ActiveClock(startedAt: startedAt)
        for turn in turns.sorted(by: { $0.at < $1.at }) where turn.at >= startedAt && turn.at <= endedAt {
            if turn.isPause { clock.pause(at: turn.at) } else { clock.resume(at: turn.at) }
        }
        self.init()
        for reading in readings where reading.at <= endedAt { hear(reading, startedAt: startedAt) }
        follow(clock, until: endedAt)
    }
}

/// An older ride that only Apple Health has. It is held in memory, and kept and sent nowhere.
public struct HealthRide: Sendable, Equatable, Identifiable {
    public let id: UUID
    public let startedAt: Date
    public let trace: HeartTrace

    public init(id: UUID, startedAt: Date, trace: HeartTrace) {
        self.id = id
        self.startedAt = startedAt
        self.trace = trace
    }
}
