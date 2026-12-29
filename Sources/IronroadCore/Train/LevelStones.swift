import Foundation

/// A level the run would reach at this pace, and how far from START.
public struct LevelAhead: Codable, Sendable, Equatable {
    public let skill: Skill
    public let level: Int
    public let atMetres: Double

    public init(skill: Skill, level: Int, atMetres: Double) {
        self.skill = skill
        self.level = level
        self.atMetres = atMetres
    }
}

/// A level this run has reached. It is given for good only once the run is saved.
public struct LevelPassed: Codable, Sendable, Equatable {
    public let skill: Skill
    public let level: Int
    public let atMetres: Double

    public init(skill: Skill, level: Int, atMetres: Double) {
        self.skill = skill
        self.level = level
        self.atMetres = atMetres
    }
}

/// The milestones of a run: each level comes up the road once. One whose XP is
/// lost again, because the player slowed, is ahead of them once more.
public struct LevelStones: Codable, Sendable, Equatable {
    public private(set) var passed: [LevelPassed] = []
    /// The nearest first. None is ever behind you.
    public private(set) var ahead: [LevelAhead] = []
    /// Where the strip ends when no distance is set.
    public private(set) var end = 1_000.0
    private var levels: [Skill: Int]
    /// How much further the strip goes on each time. Nil for a kilometre, as in a run that an older app began.
    private var stretch: Double?

    /// The levels at START.
    public init(levels: [Skill: Int], stretch: Double = 1_000) {
        self.levels = levels
        end = stretch
        self.stretch = stretch == 1_000 ? nil : stretch
    }

    /// As another device tells them, which has done the counting.
    init(passed: [LevelPassed], ahead: [LevelAhead], end: Double) {
        self.init(levels: [:])
        (self.passed, self.ahead, self.end) = (passed, ahead, end)
    }

    /// `reached` is the level each skill stands at by the XP on screen, in the
    /// order they are shown. A jump over two levels of one skill names the last.
    public mutating func update(metres: Double, ahead: [LevelAhead], reached: [(skill: Skill, level: Int)]) -> [LevelPassed] {
        for (skill, level) in reached where level < levels[skill] ?? 0 {
            levels[skill] = level
            passed.removeAll { $0.skill == skill && $0.level > level }
        }
        let new = reached.compactMap { skill, level -> LevelPassed? in
            guard let before = levels[skill] else {
                levels[skill] = level
                return nil
            }
            guard level > before else { return nil }
            levels[skill] = level
            // As you slow, the place it was going to be at slides on. It is here.
            return LevelPassed(skill: skill, level: level, atMetres: metres)
        }
        passed += new
        self.ahead = ahead.filter { $0.level > levels[$0.skill] ?? 0 }
            .map { LevelAhead(skill: $0.skill, level: $0.level, atMetres: max($0.atMetres, metres)) }
            .sorted { $0.atMetres < $1.atMetres }
        let next = self.ahead.first?.atMetres ?? 0
        if !new.isEmpty || metres >= end {
            end = max(metres + (stretch ?? 1_000), next)
        } else if next > end * 1.1 {
            // A guess that only wavers does not redraw the strip.
            end = next
        }
        return new
    }
}
