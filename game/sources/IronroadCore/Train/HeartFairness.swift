import Foundation

/// Every ride of a list raced against each one before it, by heart rate, to see whether
/// rides that felt the same come out the same. It tells of nothing but who would have won:
/// it is looked at on the player's own iPhone, and nothing of it is kept or sent.
public struct HeartFairness: Sendable, Equatable {
    public struct Ride: Sendable, Equatable, Identifiable {
        public let id: UUID
        public let startedAt: Date
        public let trace: HeartTrace

        public init(id: UUID, startedAt: Date, trace: HeartTrace) {
            self.id = id
            self.startedAt = startedAt
            self.trace = trace
        }
    }

    public struct Race: Sendable, Equatable {
        /// The later ride, which is you, and the one before it, which is the ghost.
        public let later: Date
        public let earlier: Date
        public let result: RaceResult

        /// Of the race's time, above nothing where the later ride was in front.
        public var share: Double { result.gapSeconds / result.raceSeconds }
    }

    /// The newest first.
    public let races: [Race]

    public init(_ rides: [Ride], reference: CardioXP.HeartRateReference, constants: CardioXP.Constants, activity: ActivityType) {
        let rides = rides.sorted { $0.startedAt > $1.startedAt }
        races = rides.enumerated().flatMap { index, later in
            rides.dropFirst(index + 1).compactMap { earlier in
                let rival = HeartRival(rider: .init(place: .health(earlier.id), kind: .past(id: earlier.id.uuidString), name: "", startedAt: earlier.startedAt),
                                       trace: earlier.trace)
                var race = HeartRace(against: rival, reference: reference, constants: constants, activity: activity)
                race?.take(later.trace.readings)
                return race?.result(Self.clock(of: later), until: later.startedAt.addingTimeInterval(later.trace.raceSeconds), plannedSeconds: nil)
                    .map { Race(later: later.startedAt, earlier: earlier.startedAt, result: $0) }
            }
        }
    }

    public var ties: Int { races.count(where: \.result.isTie) }

    private static func clock(of ride: Ride) -> ActiveClock {
        var clock = ActiveClock(startedAt: ride.startedAt)
        for pause in ride.trace.pauses.sorted(by: { $0.lowerBound < $1.lowerBound }) {
            clock.pause(at: ride.startedAt.addingTimeInterval(pause.lowerBound))
            clock.resume(at: ride.startedAt.addingTimeInterval(pause.upperBound))
        }
        return clock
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
