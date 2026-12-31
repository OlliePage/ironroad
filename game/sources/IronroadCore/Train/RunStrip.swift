import Foundation

/// The line above the figures: the whole run, with you, your ghost and the
/// levels on it. Places are from 0 to 1.
public struct RunStrip: Sendable, Equatable {
    public struct Level: Sendable, Equatable, Identifiable {
        public let skill: Skill
        public let level: Int
        public let at: Double
        public let isPassed: Bool
        public var id: String { "\(skill.rawValue)-\(level)" }
    }

    public struct Pacer: Sendable, Equatable {
        public let medal: Medal
        public let at: Double
        /// You minus it, in metres.
        public let gap: Double
    }

    public let end: Double
    public let you: Double
    /// Whoever you run with. Nil too when that one holds a medal, which is then in its place.
    public let ghost: Double?
    public let medals: [Pacer]
    /// Every whole kilometre, or every fifth of a ride.
    public let kilometres: [Double]
    public let levels: [Level]
    /// A road encounter keeps the chosen distance but ends the strip with a plain line.
    public internal(set) var hasFlag: Bool

    /// `done`: how much of the time that was set has gone. You stand there, whatever the pace, so that the line fills as the
    /// clock does. What is behind you is spread over the part that is done, and what is ahead over the rest.
    public init(you: Double, ghosts: [JourneyGhost] = [], plannedMetres: Double?, done: Double? = nil, stones: LevelStones, every: Double = 1_000) {
        let end = max(plannedMetres ?? stones.end, you, 1)
        func place(_ metres: Double) -> Double {
            guard let done, plannedMetres != nil, you > 0, end > you else { return metres / end }
            return metres <= you ? metres / you * done : done + (metres - you) / (end - you) * (1 - done)
        }
        self.end = end
        self.you = place(you)
        func at(_ ghost: JourneyGhost) -> Double { min(max(place(ghost.metres), 0), 1) }
        self.ghost = ghosts.first { $0.medal == nil }.map(at)
        medals = ghosts.compactMap { ghost in ghost.medal.map { Pacer(medal: $0, at: at(ghost), gap: you - ghost.metres) } }
        kilometres = stride(from: every, to: end, by: every).map(place)
        levels = stones.passed.map { Level(skill: $0.skill, level: $0.level, at: place($0.atMetres), isPassed: true) }
            + stones.ahead.filter { $0.atMetres <= end }
            .map { Level(skill: $0.skill, level: $0.level, at: place($0.atMetres), isPassed: false) }
        hasFlag = plannedMetres != nil
    }

    /// The line and the flag alone, filled so far, where nothing measures the way.
    public static func line(_ share: Double) -> RunStrip {
        RunStrip(you: min(max(share, 0), 1), plannedMetres: 1, stones: LevelStones(levels: [:]))
    }

    /// Where the medals stand on a line this long, kept off each other, off you
    /// and off the ghost by going up or down and never along. The wrist has less room above and below.
    public func places(width: Double, by steps: MarkerStack.Steps = .strip) -> [PlacedMarker<Medal?>] {
        var markers = medals.map { StripMarker<Medal?>(id: $0.medal, x: width * $0.at, gap: $0.gap) }
        if let ghost { markers.append(StripMarker(id: nil, x: width * ghost, gap: (you - ghost) * end)) }
        return MarkerStack.place(markers, you: width * you, width: width, by: steps).filter { $0.id != nil }
    }
}
