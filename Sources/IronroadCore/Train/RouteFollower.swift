import Foundation

/// Tells whether a run is following a route that is already known, such as the one a ghost ran, and how far along it has got.
/// Both are measured from the same place.
public struct RouteFollower: Sendable {
    public enum State: Equatable, Sendable { case deciding, following(metresAlong: Double), newRoute }

    /// How near the start of the known route a run has to begin.
    static let nearStart = 100.0
    /// How far it has to keep close to it, and how close, before it is said to follow it.
    static let provesItself = 200.0, close = 60.0
    /// Further off than this for longer than that, and it is a route of its own for good.
    static let away = 100.0, awaySeconds = 30.0
    /// Its place is looked for only a little behind and ahead of the last, so an out-and-back keeps to its own leg.
    static let behind = 50.0, ahead = 200.0

    private let points: [GroundPoint]
    private let metres: [Double]
    private var along = 0.0
    private var last: RouteFix?
    private var awaySince: Date?
    public private(set) var state = State.deciding

    public init(known: MapCourse) {
        (points, metres) = (known.points, known.metres)
        if points.count < 2 || (metres.last ?? 0) <= 0 { state = .newRoute }
    }

    public mutating func take(_ fix: RouteFix) -> State {
        guard state != .newRoute, 0...MapCourse.worstAccuracy ~= fix.accuracy, fix.at >= last?.at ?? .distantPast else { return state }
        let here = GroundPoint(east: fix.east, north: fix.north)
        guard let before = last else {
            last = fix
            if here.distance(to: points[0]) > Self.nearStart { state = .newRoute }
            return state
        }
        last = fix
        let moved = before.distance(to: fix)
        if state == .deciding { decide(here, moved: moved) } else { follow(here, moved: moved, at: fix.at) }
        return state
    }

    /// It has to move along the route as fast as it moves at all, or running it backwards would look the same.
    private mutating func decide(_ here: GroundPoint, moved: Double) {
        let found = nearest(to: here, from: along - Self.behind, to: along + 2 * moved + 20, expected: along + moved)
        guard found.gap <= max(Self.close, along < Self.close ? Self.nearStart : 0) else {
            state = .newRoute
            return
        }
        along = found.along
        if along >= min(Self.provesItself, (metres.last ?? 0) * 0.8) { state = .following(metresAlong: along) }
    }

    private mutating func follow(_ here: GroundPoint, moved: Double, at now: Date) {
        // After a tunnel the next place is further on than usual.
        let found = nearest(to: here, from: along - Self.behind, to: along + max(Self.ahead, 1.5 * moved), expected: along + moved)
        if found.gap <= Self.away {
            along = found.along
            awaySince = nil
            state = .following(metresAlong: along)
        } else if let awaySince {
            if now.timeIntervalSince(awaySince) > Self.awaySeconds { state = .newRoute }
        } else {
            awaySince = now
        }
    }

    /// The nearest place on this part of the route. Where two parts of it are as near, as at a turn, it is the one that the run
    /// should have got to.
    private func nearest(to here: GroundPoint, from: Double, to: Double, expected: Double) -> (gap: Double, along: Double) {
        var best = (score: Double.infinity, gap: Double.infinity, along: along)
        for index in points.indices.dropFirst() where metres[index] >= from && metres[index - 1] <= to {
            let a = points[index - 1], b = points[index]
            let east = b.east - a.east, north = b.north - a.north, square = east * east + north * north
            var share = square > 0 ? ((here.east - a.east) * east + (here.north - a.north) * north) / square : 0
            let span = metres[index] - metres[index - 1]
            if span > 0 { share = min((to - metres[index - 1]) / span, max((from - metres[index - 1]) / span, share)) }
            share = min(1, max(0, share))
            let place = GroundPoint(east: a.east + east * share, north: a.north + north * share)
            let gap = here.distance(to: place), reached = metres[index - 1] + span * share
            let score = gap + 0.1 * abs(reached - expected)
            if score < best.score { best = (score, gap, reached) }
        }
        return (best.gap, best.along)
    }
}
