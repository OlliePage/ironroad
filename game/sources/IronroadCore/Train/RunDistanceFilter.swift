import Foundation

/// A place on the ground, in metres east and north of the run's first fix. The
/// adapter turns degrees into these, so nothing here knows where in the world it is.
public struct RouteFix: Codable, Sendable, Equatable {
    public let at: Date
    public let east: Double
    public let north: Double
    /// How far out it may be, in metres.
    public let accuracy: Double
    /// Metres a second, when the device says.
    public let speed: Double?
    /// How far the run had gone with this fix counted. A route written before it was kept has none.
    public var metres: Double?

    public init(at: Date, east: Double, north: Double, accuracy: Double, speed: Double?) {
        self.at = at
        self.east = east
        self.north = north
        self.accuracy = accuracy
        self.speed = speed
    }

    func distance(to other: RouteFix) -> Double { hypot(east - other.east, north - other.north) }
}

/// Distance from GPS that adds nothing while the player stands still, and does
/// not jump. Adding up the step between every two fixes counts their wander as
/// running; this measures straight lines of twenty metres between places that
/// are each the middle of five fixes.
public struct RunDistanceFilter: Sendable, Equatable {
    public static let worstAccuracy = 20.0
    public static let oldestSeconds = 10.0
    /// Faster than anybody goes that way: a bike down a hill passes 20 metres a second, and a run never 12.
    static func fastest(_ activity: ActivityType) -> Double {
        switch activity {
        case .cycling: 30
        case .rowing: 8
        default: 12
        }
    }
    public static let legMetres = 20.0
    public static let slowest = 0.5
    public static let lostAfterSeconds = 15.0
    private static let places = 5

    private struct Place: Sendable, Equatable {
        let east: Double
        let north: Double
    }

    /// The straight lines so far.
    private var legs: Double
    public private(set) var metres: Double
    private var anchor: Place?
    private var recent: [RouteFix] = []
    /// The last fix used. Nil until two in a row have agreed.
    private var last: RouteFix?
    /// One good fix that no other has agreed with yet.
    private var candidate: RouteFix?
    private var hasBeenFound = false
    private var heardAt: Date?
    private var isPaused = false
    private let fastest: Double

    public init(activity: ActivityType = .running) {
        (legs, metres) = (0, 0)
        fastest = Self.fastest(activity)
    }

    /// A run taken up again after the app was closed: the way since `from`
    /// counts as a straight line. The run is saved every ten seconds and its
    /// route at every fix, so either can be the further on: counting goes on
    /// from the fix's own total, and what is shown never falls.
    public init(metres: Double, from: RouteFix?, activity: ActivityType = .running) {
        legs = from?.metres ?? metres
        self.metres = max(metres, legs)
        fastest = Self.fastest(activity)
        guard let from else { return }
        anchor = Place(east: from.east, north: from.north)
        last = from
        heardAt = from.at
        hasBeenFound = true
    }

    /// Whether the last fix given was used, and so belongs to the route.
    public private(set) var usedLast = false

    /// - Parameter heardAt: when it reached the app. A fix can be an old one the device kept.
    public mutating func take(_ fix: RouteFix, heardAt now: Date? = nil) -> DistanceReading {
        let now = now ?? fix.at
        usedLast = false
        guard !isPaused, (0...Self.worstAccuracy).contains(fix.accuracy), now.timeIntervalSince(fix.at) <= Self.oldestSeconds,
              fix.at >= last?.at ?? .distantPast else { return reading(at: now) }
        guard let last else {
            if let candidate, candidate.distance(to: fix) <= max(candidate.accuracy + fix.accuracy, reach(candidate, fix)) {
                use(candidate)
                use(fix)
                self.candidate = nil
            } else {
                candidate = fix
            }
            return reading(at: now)
        }
        guard last.distance(to: fix) <= reach(last, fix) + last.accuracy + fix.accuracy else { return reading(at: now) }
        if fix.at.timeIntervalSince(last.at) >= Self.lostAfterSeconds { recent = [] }
        use(fix)
        return reading(at: now)
    }

    private func reach(_ a: RouteFix, _ b: RouteFix) -> Double { fastest * max(0, b.at.timeIntervalSince(a.at)) }

    private mutating func use(_ fix: RouteFix) {
        usedLast = true
        hasBeenFound = true
        last = fix
        heardAt = fix.at
        recent = recent.suffix(Self.places - 1) + [fix]
        let count = Double(recent.count)
        let place = Place(east: recent.reduce(0) { $0 + $1.east } / count, north: recent.reduce(0) { $0 + $1.north } / count)
        guard let anchor else {
            self.anchor = place
            return
        }
        if let speed = fix.speed, speed < Self.slowest { return }
        let line = hypot(place.east - anchor.east, place.north - anchor.north)
        if line >= Self.legMetres {
            legs += line
            self.anchor = place
            metres = max(metres, legs)
        } else if fix.speed != nil, recent.count == Self.places {
            // Fewer than five are not yet a middle, and a start would jump.
            metres = max(metres, legs + line)
        }
    }

    /// The total as it stands, also when no fix comes.
    public func reading(at now: Date) -> DistanceReading {
        let signal: DistanceReading.Signal = !hasBeenFound ? .looking
            : now.timeIntervalSince(heardAt ?? now) >= Self.lostAfterSeconds && !isPaused ? .lost : .good
        return DistanceReading(metres: metres, at: now, signal: signal)
    }

    /// Where the player goes in a pause adds nothing.
    public mutating func pause() {
        isPaused = true
        legs = metres
        (anchor, last, candidate, recent) = (nil, nil, nil, [])
    }

    public mutating func resume(at now: Date) {
        isPaused = false
        heardAt = now
    }
}
