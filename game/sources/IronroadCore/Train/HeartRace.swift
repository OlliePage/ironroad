import Foundation

/// An earlier workout whose heart is raced. It says which one, and holds no heart
/// rate, so it may be kept with the run in hand.
public struct HeartRider: Codable, Sendable, Equatable {
    /// Where its readings are.
    public enum Place: Codable, Sendable, Equatable {
        /// On this iPhone, kept by Ironroad.
        case kept(UUID)
        /// In Apple Health, which is asked again each time and nothing of it is kept.
        case health(UUID)
    }

    public let place: Place
    public let kind: GhostKind
    public let name: String
    public let startedAt: Date

    public init(place: Place, kind: GhostKind, name: String, startedAt: Date) {
        self.place = place
        self.kind = kind
        self.name = name
        self.startedAt = startedAt
    }
}

/// The same with its heart, ready to race.
public struct HeartRival: Sendable, Equatable {
    public let rider: HeartRider
    public let trace: HeartTrace

    public init(rider: HeartRider, trace: HeartTrace) {
        self.rider = rider
        self.trace = trace
    }
}

/// A machine that says nothing of how far it went is run on your heart rate: your
/// heart moves you, and the heart of an earlier workout moves the ghost. The race
/// asks who worked harder, and never who went further. With nobody to race, your
/// heart still moves you (Ollie, 2 January 2027).
///
/// Its metres are for the drawing alone. It stands beside the run and is no part
/// of `RunBody`, so nothing that saves, sends, pays or ranks a run can find them
/// there, nor the heart rate. A closed app makes it again from the readings.
public struct HeartRace: Sendable, Equatable {
    /// Without a reading for so long after START it is an ordinary ride.
    public static let waits = 60.0
    /// How much of the race's time a win takes. It is about three beats a minute,
    /// because the same work is a few beats more on one day than on another (Ollie, 29 December 2026).
    public static let margin = 0.03
    /// How far off a whole bicycle is still on an iPhone's road, in `GhostScale`'s metres.
    private static let roadHolds = 27.0

    /// Nil with nobody to race.
    public let rider: HeartRider?
    /// The road, for the picture.
    public private(set) var state: RaceState
    /// How long until the ghost is where you are, or below nothing, how long since it was. It is
    /// as it was last told while no reading comes. Nought with nobody to race.
    public private(set) var gapSeconds = 0.0
    public private(set) var yours = HeartTrace()

    /// The earlier workout, by the maximum and the resting rate of today.
    private struct Other: Sendable, Equatable {
        let road: HeartTrace.Road
        let beats: Double
        let ghost: Ghost
    }

    private let other: Other?
    private let reference: CardioXP.HeartRateReference
    private let constants: CardioXP.Constants
    private let usual: Double
    private let plannedSeconds: Double?

    /// Nil when nobody can be raced on that ride.
    public init?(against rival: HeartRival, reference: CardioXP.HeartRateReference, constants: CardioXP.Constants, activity: ActivityType,
                 plannedSeconds: Double? = nil) {
        let kit = JourneyKit.kit(for: activity), usual = kit.usualSpeed
        let road = rival.trace.road(reference: reference, constants: constants, usual: usual)
        guard rival.trace.canBeRaced, let beats = rival.trace.averageBeats, road.metres > 0 else { return nil }
        rider = rival.rider
        (self.reference, self.constants, self.usual) = (reference, constants, usual)
        let ghost = Ghost(kind: rival.rider.kind, name: rival.rider.name, track: road.track, stepSeconds: 1, raceSeconds: rival.trace.raceSeconds,
                          distanceMetres: road.metres, headStartMetres: 0)
        other = Other(road: road, beats: beats, ghost: ghost)
        self.plannedSeconds = plannedSeconds
        state = RaceState(activity: activity, plannedMetres: nil, ghost: ghost)
        // A lead that wins is most of half a kilometre, and the road of an iPhone holds a fifth of one. So it is
        // drawn closer, and the ghost leaves the road about where you win.
        let win = Self.needs(for: plannedSeconds ?? rival.trace.raceSeconds) * usual
        state.gapScale = min(1, Self.roadHolds * kit.metresToOne / win)
    }

    /// Nobody to race: it is the first of its kind, or nobody was chosen.
    public init(alone activity: ActivityType, reference: CardioXP.HeartRateReference, constants: CardioXP.Constants) {
        (rider, other, plannedSeconds) = (nil, nil, nil)
        (self.reference, self.constants, usual) = (reference, constants, JourneyKit.kit(for: activity).usualSpeed)
        state = RaceState(activity: activity, plannedMetres: nil, ghost: nil)
    }

    // MARK: - As it is ridden

    public mutating func hear(_ reading: HeartRateReading, startedAt: Date) { yours.hear(reading, startedAt: startedAt) }

    /// All that was heard before the app was closed.
    public mutating func take(_ readings: [HeartTrace.Reading]) {
        let later = yours.readings
        yours = HeartTrace(readings: readings + later, pauses: yours.pauses, raceSeconds: yours.raceSeconds)
    }

    /// Nothing was heard in time, so nobody is raced. Alone there is nobody to be late for.
    public func isOff(at raceSeconds: Double) -> Bool {
        guard let first = yours.readings.first?.raceSeconds else { return raceSeconds > Self.waits }
        return other != nil && first > Self.waits
    }

    /// Once a second, and at every press.
    public mutating func move(_ clock: ActiveClock, at now: Date) {
        let seconds = clock.raceSeconds(at: now)
        if !clock.isPaused, state.isPaused { state.resume(atRaceSeconds: seconds) }
        defer { if clock.isPaused, !state.isPaused { state.pause(atRaceSeconds: seconds) } }
        guard let last = yours.readings.last else { return }
        // Nobody knows how hard you work, so nobody gets away. A pause earns nothing, and that is known without a reading.
        guard clock.isPaused || seconds - last.raceSeconds <= HeartRateReading.freshSeconds else { return state.cutOff() }
        yours.follow(clock, until: now)
        let metres = road(yours).metres
        state.read(metres: metres, raceSeconds: seconds, activeSeconds: clock.activeSeconds(at: now),
                   speed: HeartRoad.speed(beats: last.beats, reference: reference, constants: constants, usual: usual))
        guard let other else { return }
        gapSeconds = Self.apart(metres, from: other, at: seconds)
        (state.gapSeconds, state.winsAt) = (gapSeconds, winsAt(seconds))
    }

    /// How far in front wins a race of so long.
    public static func needs(for raceSeconds: Double) -> Double { raceSeconds * margin }
    /// As it stands after so long, or at the end of the time that was set.
    public func winsAt(_ raceSeconds: Double) -> Double { Self.needs(for: plannedSeconds ?? raceSeconds) }
    /// Of the whole of the earlier workout. Nil with nobody to race.
    public var itsAverage: Double? { other?.beats }
    public var yourAverage: Double? { yours.averageBeats }
    /// Something has been heard, so there is a race to see.
    public var isHeard: Bool { !yours.readings.isEmpty }

    // MARK: - As it ended

    /// Your road worked out again from every reading, by the sum that drew it, so that the finish
    /// and the picture cannot tell of two winners. Nil when it was no race: there was nobody, too little
    /// of it was heard, or it was shorter than five minutes with no time set.
    public func result(_ clock: ActiveClock, until end: Date, plannedSeconds: Double?) -> RaceResult? {
        guard let other else { return nil }
        var yours = yours
        yours.follow(clock, until: end)
        guard yours.heard >= HeartTrace.leastHeard, let beats = yours.averageBeats else { return nil }
        let metres = road(yours).metres, active = clock.activeSeconds(at: end), seconds = yours.raceSeconds
        var stop: RaceResult.Stop?
        // What a clock rounds off is nobody's stop.
        if let planned = plannedSeconds, planned > 0, active + 0.5 < planned {
            stop = .init(metres: 0, activeSeconds: active, target: .seconds(planned), share: active / planned)
        }
        guard stop != nil || yours.canBeRaced else { return nil }
        return RaceResult(ghost: other.ghost, gapSeconds: Self.apart(metres, from: other, at: seconds),
                          gapMetres: metres - other.ghost.metres(atRaceSeconds: seconds, you: metres), raceSeconds: seconds, stop: stop,
                          heart: .init(needsSeconds: Self.needs(for: seconds), yourBeats: beats, itsBeats: other.beats))
    }

    private func road(_ trace: HeartTrace) -> HeartTrace.Road { trace.road(reference: reference, constants: constants, usual: usual) }

    /// It may have stood where you are, and then the moment nearest to now is the one: two
    /// who have yet to set off are level.
    private static func apart(_ you: Double, from other: Other, at seconds: Double) -> Double {
        let its = other.road, ghost = other.ghost, there = ghost.metres(atRaceSeconds: seconds, you: you)
        if abs(you - there) < 0.01 { return 0 }
        guard you < its.metres else { return you * ghost.raceSeconds / its.metres - seconds }
        // The first second that ended as far as this, or, of one in front of you, further.
        let isInFront = you > there
        var low = 0, high = its.track.count
        while low < high {
            let middle = (low + high) / 2
            if isInFront ? its.track[middle] < you : its.track[middle] <= you { low = middle + 1 } else { high = middle }
        }
        let from = low == 0 ? 0 : its.track[low - 1], isLast = low == its.track.count
        let to = isLast ? its.metres : its.track[low], length = isLast ? ghost.raceSeconds - Double(low) : 1
        return Double(low) + length * min(max((you - from) / max(to - from, 0.000_1), 0), 1) - seconds
    }
}

extension WorkoutRecordingKind {
    /// Moved by heart rate where nothing says how far: every gym machine there is a road for (Ollie, 2 January 2027).
    /// What the machine says of its distance, and the steps of a run indoors, come first.
    public var racesHeart: Bool { keepsHeart }
}
