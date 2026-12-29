import Foundation

/// Gold, silver and bronze: the three fastest at one distance.
public enum Medal: String, Codable, Sendable, CaseIterable { case gold, silver, bronze }

/// The kinds of workout that have medals of their own. An outdoor ride has hills
/// and wind and an indoor one has neither, so they never meet.
public enum MedalKind: String, Codable, Sendable, CaseIterable {
    case running, walking, rowing, swimming, outdoorCycling, indoorCycling

    /// Nil for a kind that has no medals. Indoor and outdoor runs share theirs.
    public init?(_ activity: ActivityType, isIndoor: Bool) {
        switch activity {
        case .running: self = .running
        case .walking: self = .walking
        case .rowing: self = .rowing
        case .swimming: self = .swimming
        case .cycling: self = isIndoor ? .indoorCycling : .outdoorCycling
        default: return nil
        }
    }

    /// The one distance an effort belongs to: a usual race distance when within
    /// 5 per cent of it, else the nearest half kilometre (100 m for a swim). Nil
    /// for an effort too short to count.
    public func distance(of metres: Double) -> Double? {
        guard metres.isFinite, metres >= shortest * 0.95 else { return nil }
        let usual = usualDistances.filter { abs(metres - $0) <= $0 * 0.05 }
        if let nearest = usual.min(by: { abs(metres - $0) < abs(metres - $1) }) { return nearest }
        let step = self == .swimming ? 100.0 : 500.0
        return max(shortest, (metres / step).rounded() * step)
    }

    private var usualDistances: [Double] {
        switch self {
        case .running, .walking: [1_000, 3_000, 5_000, 10_000, 21_097.5, 42_195]
        case .rowing: [500, 1_000, 2_000, 5_000, 6_000, 10_000, 21_097.5, 42_195]
        case .swimming: [400, 750, 1_500, 3_000]
        case .outdoorCycling, .indoorCycling: [5_000, 10_000, 20_000, 40_000, 100_000]
        }
    }

    fileprivate var shortest: Double {
        switch self {
        case .rowing: 500
        case .swimming: 200
        default: 1_000
        }
    }

    /// Metres a second that nobody keeps up. A quicker effort is a wrong
    /// distance or a wrong time, and would hold gold for ever.
    fileprivate var tooFast: Double {
        switch self {
        case .running: 1_000 / 150            // 2:30 a kilometre
        case .walking: 1_000 / 210            // 3:30 a kilometre
        case .rowing: 500 / 69                // 1:09 for 500 m
        case .swimming: 100 / 49              // 0:49 for 100 m
        case .outdoorCycling, .indoorCycling: 70 / 3.6
        }
    }
}

/// One stretch covered at one go. A workout may hold several, such as intervals.
public struct MedalEffort: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let workoutID: String
    public let startedAt: Date
    public let raceSeconds: Double
    public let metres: Double

    public init(id: String, workoutID: String, startedAt: Date, raceSeconds: Double, metres: Double) {
        self.id = id
        self.workoutID = workoutID
        self.startedAt = startedAt
        self.raceSeconds = raceSeconds
        self.metres = metres
    }

    /// Tenths of a second a kilometre, so that a tie is a tie whatever the last
    /// decimal says.
    var pace: Double { (raceSeconds / metres * 10_000).rounded() }
}

/// An effort with the medal it holds, and what it holds it at.
public struct MedalHolder: Codable, Sendable, Equatable {
    public let medal: Medal
    public let kind: MedalKind
    public let distance: Double
    public let effort: MedalEffort

    public init(medal: Medal, kind: MedalKind, distance: Double, effort: MedalEffort) {
        self.medal = medal
        self.kind = kind
        self.distance = distance
        self.effort = effort
    }
}

/// What can be raced before a workout: the quickest at one distance, and
/// whoever holds a medal there.
public struct MedalOffer: Sendable, Equatable {
    /// What to say when nobody holds a medal at any distance.
    public enum Prompt: Sendable, Equatable {
        case again(metres: Double)
        case anyTwice
    }

    public let distance: Double
    public let best: MedalEffort
    public let holders: [MedalHolder]
    /// These belong to another distance than the one set.
    public let isElsewhere: Bool
    public let prompt: Prompt?
}

/// Who holds which medal, for one kind of workout. It is worked out from the
/// efforts each time and never stored, so deleting one moves the others up.
public struct Medals: Sendable, Equatable {
    private let kind: MedalKind
    let places: [Double: [MedalEffort]]

    public init(_ efforts: [MedalEffort], kind: MedalKind) {
        self.kind = kind
        let real = efforts.filter {
            $0.metres.isFinite && $0.metres > 0 && $0.raceSeconds.isFinite && $0.raceSeconds > 0
                && $0.metres / $0.raceSeconds <= kind.tooFast
        }
        var found: [Double: [MedalEffort]] = [:]
        for effort in real {
            if let distance = kind.distance(of: effort.metres) { found[distance, default: []].append(effort) }
        }
        places = found.mapValues { efforts in
            var workouts = Set<String>()
            // A tie keeps the older one: to take a medal, beat it.
            return efforts.sorted { ($0.pace, $0.startedAt, $0.id) < ($1.pace, $1.startedAt, $1.id) }
                .filter { workouts.insert($0.workoutID).inserted }
        }
    }

    /// Quickest first, with one place for each workout.
    public func ranked(at distance: Double) -> [MedalEffort] { places[distance] ?? [] }

    /// Gold first. A medal has beaten something, so the slowest never has one.
    public func holders(at distance: Double) -> [MedalHolder] {
        holders(among: ranked(at: distance), at: distance)
    }

    func holders(among ranked: [MedalEffort], at distance: Double) -> [MedalHolder] {
        zip(Medal.allCases, ranked.dropLast()).map { MedalHolder(medal: $0, kind: kind, distance: distance, effort: $1) }
    }

    /// Every medal there is: the best first, and the longer distance first when two are the same.
    public var all: [MedalHolder] {
        places.keys.flatMap { holders(at: $0) }.sorted { ($0.medal.place, -$0.distance) < ($1.medal.place, -$1.distance) }
    }

    /// In the order of `all`.
    public func medals(ofWorkout id: String) -> [MedalHolder] { all.filter { $0.effort.workoutID == id } }

    /// The distance that a target stands for, or nil with none set. A time stands for the distance whose best
    /// finish lies nearest to it, the shorter when two are as near. With no best at all that is as far as the
    /// usual pace goes in the time, or else the shortest there is.
    public func distance(for target: WorkoutTarget, usualPace: Double? = nil) -> Double? {
        switch target {
        case .metres(let metres): return kind.distance(of: metres)
        case .none: return nil
        case .seconds(let seconds):
            func off(_ distance: Double) -> Double {
                places[distance]?.first.map { abs($0.raceSeconds / $0.metres * distance - seconds) } ?? .infinity
            }
            if let nearest = places.keys.min(by: { (off($0), $0) < (off($1), $1) }) { return nearest }
            return usualPace.flatMap { kind.distance(of: seconds / $0 * 1_000) } ?? kind.shortest
        }
    }

    /// The efforts at the distance the target stands for, or at the nearest one with a medal when
    /// it has none. Nil when nothing has been done yet.
    public func offer(for target: WorkoutTarget, usualPace: Double? = nil) -> MedalOffer? {
        let planned = self.distance(for: target, usualPace: usualPace)
        let withMedals = places.keys.filter { ranked(at: $0).count > 1 }
        let among = withMedals.isEmpty ? Array(places.keys) : withMedals
        guard let distance = planned.map({ nearest(to: $0, in: among) }) ?? mostDone(in: among),
              let best = ranked(at: distance).first else { return nil }
        let isHere = planned == nil || distance == planned
        return MedalOffer(distance: distance, best: best, holders: holders(at: distance), isElsewhere: !isHere,
                          prompt: withMedals.isEmpty ? (isHere ? .again(metres: distance) : .anyTwice) : nil)
    }

    /// The quickest at that distance, medal or none, or else at the nearest that anybody has done.
    /// With nothing set it is the one in `offer`.
    public func best(for target: WorkoutTarget, usualPace: Double? = nil) -> (distance: Double, effort: MedalEffort)? {
        guard let planned = distance(for: target, usualPace: usualPace) else { return offer(for: target).map { ($0.distance, $0.best) } }
        return nearest(to: planned, in: Array(places.keys)).flatMap { distance in ranked(at: distance).first.map { (distance, $0) } }
    }

    private func nearest(to metres: Double, in distances: [Double]) -> Double? {
        distances.min { (abs($0 - metres), $0) < (abs($1 - metres), $1) }
    }

    private func mostDone(in distances: [Double]) -> Double? {
        func rank(_ distance: Double) -> (Int, Date) {
            let efforts = ranked(at: distance)
            return (efforts.count, efforts.map(\.startedAt).max() ?? .distantPast)
        }
        return distances.max { rank($0) < rank($1) }
    }
}

extension Medal {
    /// 1 is gold.
    public var place: Int { Medal.allCases.firstIndex(of: self)! + 1 }
}
