import Foundation

/// Who leads, and the moment you go past. Distance from the sky wanders by a
/// metre or two, so a lead only changes hands once somebody has been three
/// metres clear. The gap is you minus the ghost.
public struct GhostGap: Codable, Sendable, Equatable {
    public enum Event: Sendable, Equatable { case passed }

    public static let clear = 3.0
    /// Everybody is together at START, so nobody leads yet.
    public static let settles = 10.0

    /// The gap as it was last told.
    public private(set) var gap = 0.0
    /// Nil until somebody has led.
    public private(set) var isInFront: Bool?

    public init() {}

    public mutating func update(gap: Double, raceSeconds: Double) -> Event? {
        self.gap = gap
        guard raceSeconds >= Self.settles else { return nil }
        if gap <= -Self.clear {
            isInFront = false
        } else if isInFront == nil, gap >= Self.clear {
            isInFront = true
        } else if isInFront == false, gap >= 0 {
            isInFront = true
            return .passed
        }
        return nil
    }

    /// Another ghost was put down in front of you, or taken back to its own place.
    public mutating func changed(to gap: Double) {
        self.gap = gap
        isInFront = gap >= 0
    }
}

/// Who has just gone past whom.
public enum GhostTurn: Sendable, Equatable { case youPassed, itPassed }

public struct GapPoint: Sendable, Equatable {
    public let raceSeconds: Double
    /// Above nothing when you were in front, or quicker than your average.
    public let value: Double

    public init(raceSeconds: Double, value: Double) {
        self.raceSeconds = raceSeconds
        self.value = value
    }
}

/// A medal's own line in that chart, above nothing where it was in front of the ghost.
public struct MedalLine: Sendable, Equatable {
    public let medal: Medal
    public let points: [GapPoint]
}

/// The line under the figures: how the race has gone.
public enum GapChart {
    public static let mostPoints = 120

    /// The gap at every ten seconds and now, by whichever ghost you ran with then.
    public static func points(yours: [Double], you: Double, raceSeconds: Double, race: GhostRace) -> [GapPoint] {
        line(yours: yours, you: you, raceSeconds: raceSeconds) { seconds, metres in
            race.metres(atRaceSeconds: seconds, you: metres).map { metres - $0 }
        }
    }

    /// The same moments for another runner, so you are above its line where you are in front of it.
    public static func points(of medal: Ghost, yours: [Double], you: Double, raceSeconds: Double, race: GhostRace) -> [GapPoint] {
        line(yours: yours, you: you, raceSeconds: raceSeconds) { seconds, metres in
            race.metres(atRaceSeconds: seconds, you: metres).map { medal.metres(atRaceSeconds: seconds, you: metres) - $0 }
        }
    }

    private static func line(yours: [Double], you: Double, raceSeconds: Double, _ value: (_ seconds: Double, _ metres: Double) -> Double?) -> [GapPoint] {
        let step = Double(ActivityTrackSubmission.stepSeconds)
        var points = yours.enumerated().map { (Double($0.offset + 1) * step, $0.element) }.filter { $0.0 < raceSeconds }
        points.insert((0, 0), at: 0)
        points.append((raceSeconds, you))
        return thinned(points.compactMap { seconds, metres in value(seconds, metres).map { GapPoint(raceSeconds: seconds, value: $0) } })
    }

    /// Marks at the ends of lines, moved up or down until none hides another.
    public static func apart(_ places: [Double], by room: Double, within: ClosedRange<Double>) -> [Double] {
        var moved = places.enumerated().sorted { $0.element < $1.element }.map { (index: $0.offset, at: min(max($0.element, within.lowerBound), within.upperBound)) }
        for index in moved.indices.dropFirst() { moved[index].at = max(moved[index].at, moved[index - 1].at + room) }
        var most = within.upperBound
        for index in moved.indices.reversed() {
            moved[index].at = min(moved[index].at, most)
            most = moved[index].at - room
        }
        return moved.sorted { $0.index < $1.index }.map(\.at)
    }

    /// With nobody to race: seconds a kilometre better than your average, by
    /// the thirty seconds before each point. Standing still keeps the last one.
    public static func paces(yours: [Double], raceSeconds: Double, average: Double) -> [GapPoint] {
        let step = Double(ActivityTrackSubmission.stepSeconds), window = 3
        var last = 0.0
        return thinned([GapPoint(raceSeconds: 0, value: 0)] + yours.indices.dropFirst(window - 1).compactMap { index in
            let seconds = Double(index + 1) * step
            guard seconds <= raceSeconds else { return nil }
            let covered = yours[index] - (index >= window ? yours[index - window] : 0)
            if covered >= 15 { last = min(max(average - Double(window) * step / covered * 1_000, -120), 120) }
            return GapPoint(raceSeconds: seconds, value: last)
        })
    }

    /// Half its height: in metres, or in seconds a kilometre where the line is your pace. `least`
    /// is for a line that hardly moves, which is to look like one.
    public static func scale(_ values: [Double], least: Double = 20) -> Double {
        let most = values.map(abs).max() ?? 0
        return max(least, (1.2 * most / 10).rounded(.up) * 10)
    }

    private static func thinned(_ points: [GapPoint]) -> [GapPoint] {
        guard points.count > mostPoints, let last = points.last else { return points }
        // In steps: the server's compiler gives up on it as one expression.
        let steps: Int = mostPoints - 1, end: Int = points.count - 1
        var kept: [GapPoint] = (0..<steps).map { step in points[step * end / steps] }
        kept.append(last)
        return kept
    }
}
