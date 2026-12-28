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
    /// The run has an end that was chosen.
    public let hasFlag: Bool

    public init(you: Double, ghosts: [JourneyGhost] = [], plannedMetres: Double?, stones: LevelStones, every: Double = 1_000) {
        let end = max(plannedMetres ?? stones.end, you, 1)
        self.end = end
        self.you = you / end
        func at(_ ghost: JourneyGhost) -> Double { min(max(ghost.metres / end, 0), 1) }
        self.ghost = ghosts.first { $0.medal == nil }.map(at)
        medals = ghosts.compactMap { ghost in ghost.medal.map { Pacer(medal: $0, at: at(ghost), gap: you - ghost.metres) } }
        kilometres = stride(from: every, to: end, by: every).map { $0 / end }
        levels = stones.passed.map { Level(skill: $0.skill, level: $0.level, at: $0.atMetres / end, isPassed: true) }
            + stones.ahead.filter { $0.atMetres <= end }
            .map { Level(skill: $0.skill, level: $0.level, at: $0.atMetres / end, isPassed: false) }
        hasFlag = plannedMetres != nil
    }

    /// The line and the flag alone, filled so far, where nothing measures the way.
    public static func line(_ share: Double) -> RunStrip {
        RunStrip(you: min(max(share, 0), 1), plannedMetres: 1, stones: LevelStones(levels: [:]))
    }

    /// Where the medals stand on a line this long, kept off each other, off you
    /// and off the ghost by going up or down and never along. The wrist has less room above and below.
    public func places(width: Double, first: Double = 12, each: Double = 6) -> [PlacedMarker<Medal?>] {
        var markers = medals.map { StripMarker<Medal?>(id: $0.medal, x: width * $0.at, gap: $0.gap) }
        if let ghost { markers.append(StripMarker(id: nil, x: width * ghost, gap: (you - ghost) * end)) }
        return MarkerStack.place(markers, you: width * you, width: width, touching: 17, first: first, each: each).filter { $0.id != nil }
    }
}
