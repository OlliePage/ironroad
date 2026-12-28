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

    public let end: Double
    public let you: Double
    public let ghost: Double?
    public let kilometres: [Double]
    public let levels: [Level]
    /// The run has an end that was chosen.
    public let hasFlag: Bool

    public init(you: Double, ghost: Double?, plannedMetres: Double?, stones: LevelStones) {
        let end = max(plannedMetres ?? stones.end, you, 1)
        self.end = end
        self.you = you / end
        self.ghost = ghost.map { min(max($0 / end, 0), 1) }
        kilometres = stride(from: 1_000, to: end, by: 1_000).map { $0 / end }
        levels = stones.passed.map { Level(skill: $0.skill, level: $0.level, at: $0.atMetres / end, isPassed: true) }
            + stones.ahead.filter { $0.atMetres <= end }
            .map { Level(skill: $0.skill, level: $0.level, at: $0.atMetres / end, isPassed: false) }
        hasFlag = plannedMetres != nil
    }
}
