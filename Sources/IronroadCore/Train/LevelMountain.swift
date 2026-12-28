import Foundation

/// The red mountain on a run's map for one skill that gains levels on it: one for each skill, however many levels
/// (Ollie, 28 December 2026). A run that gains none has none.
public struct LevelMountain: Equatable, Sendable {
    public let skill: Skill
    /// The level it had at START, and the one it has by the end.
    public let from: Int
    public let to: Int
    /// Where the first of them comes.
    public let atMetres: Double

    static let lowest = 46.0, forEachRoot = 30.0, highest = 150.0
    /// Room for the widest name there can be, from the start: "Conditioning" over "118 to 120".
    static let nameWidth = 168.0

    /// The skill with most levels first, because it is given its place first. `start` is each skill's level at START. A jump over
    /// two levels is told only by its last, so the levels are not counted but measured from there.
    public static func all(start: [Skill: Int], passed: [LevelPassed], ahead: [LevelAhead] = []) -> [LevelMountain] {
        let coming = ahead.map { LevelPassed(skill: $0.skill, level: $0.level, atMetres: $0.atMetres) }
        let levels = passed + coming
        let mountains = Skill.allCases.compactMap { skill -> LevelMountain? in
            let own = levels.filter { $0.skill == skill }
            guard let lowest = own.map(\.level).min(), let top = own.map(\.level).max() else { return nil }
            let from = start[skill] ?? lowest - 1
            guard top > from else { return nil }
            return LevelMountain(skill: skill, from: from, to: top, atMetres: own.map(\.atMetres).min() ?? 0)
        }
        return mountains.sorted { one, other in
            if one.gained != other.gained { return one.gained > other.gained }
            if one.atMetres != other.atMetres { return one.atMetres < other.atMetres }
            return one.skill.rawValue < other.skill.rawValue
        }
    }

    public var gained: Int { to - from }

    /// Higher the more levels, but by less for each one more.
    public var tall: Double { min(Self.highest, Self.lowest + Self.forEachRoot * Double(gained).squareRoot()) }

    /// What the land has to make room for.
    public var peak: MapPeak { MapPeak(id: skill.rawValue, atMetres: atMetres, tall: tall, nameWidth: Self.nameWidth) }

    /// Whether it is red: the skill, which now stands at this level, has gained one.
    public func isReached(at level: Int) -> Bool { level > from }

    /// The words under the skill's name. While it waits they are the next level, then the level reached, then "47 to 49".
    public func levels(at level: Int) -> String {
        level > from + 1 ? "\(from) to \(level)" : "\(from + 1)"
    }
}
