import Foundation

/// A place on the ground, in metres from the first point of a course. Nothing here knows where in the world that is.
public struct GroundPoint: Codable, Equatable, Sendable {
    public let east: Double
    public let north: Double

    public init(east: Double, north: Double) { (self.east, self.north) = (east, north) }

    func distance(to other: GroundPoint) -> Double {
        let across = east - other.east, up = north - other.north
        return (across * across + up * up).squareRoot()
    }
}

/// How far round a course somebody is, by the metres they have covered.
public struct MapProgress: Equatable, Sendable {
    /// Where the mark stands, in metres along this lap.
    public let marker: Double
    /// The part of the way that is red.
    public let inked: ClosedRange<Double>
    /// 1 the first time round.
    public let lap: Int
}

/// What a map's way follows: the road really taken, the painted road, or the course on the lake.
public struct MapCourse: Equatable, Sendable {
    public enum Ground: String, Codable, Sendable { case route, paintedRoad, water }

    public let ground: Ground
    public let points: [GroundPoint]
    /// Metres along at each point, never falling. They end where the run does, whatever the points add up to.
    public let metres: [Double]
    public let lapMetres: Double
    public let repeats: Bool
    /// False while a new route is still growing.
    public let isWhole: Bool

    private init(ground: Ground, points: [GroundPoint], total: Double, repeats: Bool, isWhole: Bool) {
        var along = [0.0]
        for index in points.indices.dropFirst() { along.append(along[index - 1] + points[index - 1].distance(to: points[index])) }
        let length = along.last ?? 0
        self.ground = ground
        self.points = points
        metres = length > 0 ? along.map { $0 / length * total } : along
        lapMetres = total
        self.repeats = repeats
        self.isWhole = isWhole
    }

    // MARK: a road really taken

    static let worstAccuracy = 30.0, least = 10.0, tip = 3.0

    /// The road taken, by the fixes that were kept. A run that never moved has no road to draw, so a finished one is nil and a
    /// new one is the place where it stands.
    public static func route(_ fixes: [RouteFix], runMetres: Double, activity: ActivityType, isWhole: Bool) -> MapCourse? {
        let kept = clean(fixes, fastest: activity == .cycling ? 25 : RunDistanceFilter.fastest(activity))
        guard kept.count > 1 || (!isWhole && kept.count == 1) else { return nil }
        let points = kept.map { GroundPoint(east: $0.east, north: $0.north) }
        let total = runMetres.isFinite ? max(0, runMetres) : 0
        return MapCourse(ground: .route, points: points, total: total, repeats: false, isWhole: isWhole)
    }

    private static func clean(_ fixes: [RouteFix], fastest: Double) -> [RouteFix] {
        func isFeasible(_ a: RouteFix, _ b: RouteFix) -> Bool {
            a.distance(to: b) <= fastest * max(1, b.at.timeIntervalSince(a.at))
        }
        var good = fixes.filter { 0...worstAccuracy ~= $0.accuracy && $0.east.isFinite && $0.north.isFinite }
        // The first fix can be a street away. The three after it know better.
        while good.count > 3, isFeasible(good[1], good[2]), isFeasible(good[2], good[3]), !isFeasible(good[0], good[1]) {
            good.removeFirst()
        }
        var kept: [RouteFix] = []
        var waiting: RouteFix?
        for fix in good {
            guard let last = kept.last else {
                kept.append(fix)
                continue
            }
            guard isFeasible(last, fix) else { continue }
            if last.distance(to: fix) >= least {
                kept.append(fix)
                waiting = nil
            } else {
                waiting = fix
            }
        }
        // The road ends where the run does, and not up to ten metres short of it.
        if let waiting, let last = kept.last, last.distance(to: waiting) >= tip { kept.append(waiting) }
        return kept
    }

    // MARK: the painted country

    /// The road round the painted lake, from the flag and back to it, for a run or a ride that goes nowhere.
    public static func paintedRoad(lapMetres: Double, repeats: Bool) -> MapCourse {
        MapCourse(ground: .paintedRoad, points: loop(roadRound), total: max(1, lapMetres), repeats: repeats, isWhole: true)
    }

    /// The course on that lake, for a row.
    public static func water(lapMetres: Double, repeats: Bool) -> MapCourse {
        MapCourse(ground: .water, points: loop(courseAfloat), total: max(1, lapMetres), repeats: repeats, isWhole: true)
    }

    private static func loop(_ numbers: [Double]) -> [GroundPoint] {
        let round = stride(from: 0, to: numbers.count - 1, by: 2).map { GroundPoint(east: numbers[$0], north: numbers[$0 + 1]) }
        return round + round.prefix(1)
    }

    /// The road of the approved board, as metres east and north of the middle of its page.
    private static let roadRound: [Double] = [
        -104, -238, -133, -236, -161, -232, -187, -221, -212, -209, -239, -199, -266, -190, -293, -182, -321, -174, -348, -165,
        -375, -158, -403, -154, -431, -150, -456, -135, -473, -113, -474, -86, -456, -65, -428, -62, -400, -68, -375, -58,
        -352, -41, -330, -22, -306, -7, -279, 0, -254, 12, -242, 38, -221, 54, -193, 57, -165, 62, -150, 78,
        -170, 98, -171, 124, -148, 140, -121, 147, -102, 167, -88, 191, -65, 207, -38, 216, -10, 212, 16, 200,
        43, 193, 71, 190, 99, 186, 128, 182, 156, 181, 184, 185, 212, 190, 240, 194, 268, 196, 296, 191,
        324, 183, 350, 174, 375, 161, 396, 141, 404, 116, 385, 95, 382, 69, 390, 43, 375, 19, 352, 4,
        324, -4, 300, -19, 285, -43, 289, -70, 296, -97, 290, -125, 275, -148, 251, -164, 226, -176, 199, -186,
        172, -196, 146, -206, 119, -216, 93, -226, 65, -233, 37, -238, 9, -241, -19, -242, -48, -242, -76, -240,
    ]

    private static let courseAfloat: [Double] = [
        -37, -167, -45, -168, -54, -169, -63, -169, -74, -169, -88, -168, -105, -165, -126, -159, -151, -146, -168, -125,
        -171, -100, -163, -76, -150, -55, -129, -41, -103, -38, -77, -47, -59, -57, -45, -61, -32, -61, -18, -59,
        -1, -59, 19, -61, 43, -66, 73, -76, 106, -95, 121, -125, 103, -155, 65, -170, 27, -173, -1, -169,
        -18, -165, -28, -165,
    ]

    // MARK: how far

    public func progress(metres covered: Double) -> MapProgress {
        let covered = covered.isFinite ? max(0, covered) : 0
        guard repeats, lapMetres > 0, covered > lapMetres else {
            let marker = min(covered, lapMetres)
            return MapProgress(marker: marker, inked: 0...marker, lap: 1)
        }
        let lap = (covered / lapMetres).rounded(.up)
        let marker = min(lapMetres, max(0, covered - (lap - 1) * lapMetres))
        return MapProgress(marker: marker, inked: 0...marker, lap: Int(min(lap, 1e9)))
    }
}

/// How long a lap of the painted country is.
public enum MapLap {
    /// A planned distance is one lap and does not come round again.
    public static func metres(activity: ActivityType, planned: Double?) -> Double {
        if let planned, planned > 0, planned.isFinite { return planned }
        switch activity {
        case .rowing: return 2_000
        case .cycling: return 20_000
        default: return 5_000
        }
    }
}
