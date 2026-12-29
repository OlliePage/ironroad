import Foundation

/// The headline figures shown above the skill grid.
///
/// These live beside the level curve so the server and both apps use one
/// implementation of the maths.
public enum HeadlineNumbers {

    /// The sum of all fifteen skill levels. A missing skill is untrained and
    /// therefore starts at level 1 rather than level 0.
    public static func totalLevel(levelsBySkill: [Skill: Int]) -> Int {
        Skill.allCases.reduce(0) {
            $0 + (levelsBySkill[$1] ?? LevelCurve.minimumLevel)
        }
    }

    /// Version two replaces the review build's equal mean with the approved
    /// primary/ancillary weighting. Cached headline-only readings carry this version.
    public static let powerFormulaVersion = 2

    /// 70% of the seven primary skills' mean plus 30% of the eight ancillary
    /// skills' mean. Integer weights 8:3 give those shares without intermediate
    /// rounding. Missing skills start at one; clamp before arithmetic.
    public static func powerLevel(levelsBySkill: [Skill: Int]) -> Int {
        let sum = Skill.allCases.reduce(0) {
            $0 + $1.powerGroup.levelWeight * min(LevelCurve.maximumLevel, max(LevelCurve.minimumLevel,
                levelsBySkill[$1] ?? LevelCurve.minimumLevel))
        }
        let weight = Skill.allCases.reduce(0) { $0 + $1.powerGroup.levelWeight }
        return (sum + weight / 2) / weight
    }

    /// One entry of the XP records: what a skill was paid, or below nothing where it faded.
    public struct XPChange: Sendable, Equatable {
        public let at: Date
        public let skill: Skill
        public let xp: Double

        public init(at: Date, skill: Skill, xp: Double) {
            self.at = at
            self.skill = skill
            self.xp = xp
        }
    }

    /// The highest levels really stood at, each at one moment: what every screen, result and notice calls a best.
    /// `SkillTotals.peakLevel` is the other figure, for two rules only. It can be a level nobody ever stood at.
    public struct BestsHeld: Sendable, Equatable {
        /// The skills' own bests cannot say it: they were reached on different days.
        public let power: Int
        public let levels: [Skill: Int]

        public init(power: Int, levels: [Skill: Int]) {
            self.power = power
            self.levels = levels
        }

        /// Never under where the skill stands now, which adding in another order could make of a hair's breadth.
        public func level(of totals: SkillTotals) -> Int { max(totals.level, levels[totals.skill] ?? LevelCurve.minimumLevel) }
    }

    /// `changes` is every entry, by date; those of one moment count together.
    public static func bestsHeld(_ changes: [XPChange]) -> BestsHeld {
        var held: [Skill: Double] = [:], levels: [Skill: Int] = [:]
        var power = powerLevel(levelsBySkill: [:]), bests: [Skill: Int] = [:]
        for (index, change) in changes.enumerated() {
            held[change.skill, default: 0] += change.xp
            levels[change.skill] = SkillTotals.level(forTotal: held[change.skill] ?? 0)
            guard index + 1 == changes.count || changes[index + 1].at != change.at else { continue }
            power = max(power, powerLevel(levelsBySkill: levels))
            bests.merge(levels, uniquingKeysWith: max)
        }
        return BestsHeld(power: power, levels: bests)
    }

    /// The skill with the lowest current level. A missing skill is untrained,
    /// as in the total. Ties go to the earlier skill in the fixed grid order,
    /// never to in-level progress, so a display tracking it does not flicker
    /// between equal skills as small amounts of XP arrive.
    public static func lowestSkill(levelsBySkill: [Skill: Int]) -> Skill {
        func level(_ skill: Skill) -> Int { levelsBySkill[skill] ?? LevelCurve.minimumLevel }
        var lowest = Skill.allCases[0]
        for skill in Skill.allCases.dropFirst() where level(skill) < level(lowest) {
            lowest = skill
        }
        return lowest
    }

    /// Compatibility name for existing clients and receipt helpers. The public
    /// headline is Power; persisted `fitness` identifiers remain readable.
    public static func fitnessLevel(levelsBySkill: [Skill: Int]) -> Int {
        powerLevel(levelsBySkill: levelsBySkill)
    }

    /// Frozen combat v1 input. Power is a headline, not a combat rebalance.
    public static func legacyCombatLevel(levelsBySkill: [Skill: Int]) -> Int {
        func level(_ skill: Skill) -> Double {
            Double(levelsBySkill[skill] ?? LevelCurve.minimumLevel)
        }

        let lifting = Skill.lifting.map(level)
        guard !lifting.isEmpty else { return LevelCurve.minimumLevel }

        let mean = lifting.reduce(0, +) / Double(lifting.count)
        let base = (mean + (lifting.min() ?? Double(LevelCurve.minimumLevel))) / 2
        let cardio = (level(.endurance) + level(.conditioning)) / 2
        let passive = (level(.flexibility) + level(.prayer)) / 2

        return Int((0.5 * base + 0.4 * cardio + 0.1 * passive).rounded(.down))
    }
}

/// Platform-neutral state for one fixed-position grid tile.
public struct SkillDisplayState: Sendable, Equatable {
    public let skill: Skill
    public let level: Int
    public let progress: Double
    /// Whether the skill is far enough behind for the neglect bonus
    /// (`NeglectBonus.isNeglected`), by its own rule: levels earned, so neither
    /// a lamp nor Atrophy moves it. Not a sign that the bonus is being paid,
    /// which depends on the version the server scores under: the skill page's
    /// active effects say that. No screen draws it.
    public let isLagging: Bool

    public init(skill: Skill, level: Int, progress: Double, isLagging: Bool) {
        self.skill = skill
        self.level = level
        self.progress = progress
        self.isLagging = isLagging
    }
}

extension HeadlineNumbers {

    /// Maps a server payload into one state per known skill in fixed grid
    /// order. Missing skills remain visible at level 1; future unknown skills
    /// do not make an older app reject the complete response.
    public static func displayStates(from payload: SkillsPayload) -> [SkillDisplayState] {
        var levels: [Skill: Int] = [:]
        var progress: [Skill: Double] = [:]
        var totals: [Skill: SkillTotals] = [:]

        for entry in payload.skills {
            guard let skill = entry.resolvedSkill else { continue }
            levels[skill] = min(
                max(entry.level, LevelCurve.minimumLevel),
                LevelCurve.maximumLevel
            )
            progress[skill] = min(max(entry.progress, 0), 1)
            totals[skill] = SkillTotals(skill: skill, earned: entry.earnedXP, granted: entry.grantedXP)
        }

        let liftingAverage = NeglectBonus.liftingAverage(totals: totals)

        return Skill.allCases.map { skill in
            SkillDisplayState(
                skill: skill,
                level: levels[skill] ?? LevelCurve.minimumLevel,
                progress: progress[skill] ?? 0,
                isLagging: NeglectBonus.isNeglected(
                    skill, totals: totals, liftingAverage: liftingAverage, rules: .default
                )
            )
        }
    }
}

/// One recorded change of the derived Power level, read from a complete
/// current-Stats snapshot. Like the per-skill rows it is a frozen fact of the
/// receipt, never an input to XP.
public struct WorkoutOutcomeFitnessLevelChange: Sendable, Equatable {
    public let before: Int
    public let after: Int

    public init(before: Int, after: Int) {
        self.before = before
        self.after = after
    }

    public var change: Int { after - before }
}

extension WorkoutOutcomeProgressionSnapshot {
    /// Power before and after this update, computed from every skill's
    /// recorded levels with the same formula the grids use.
    public var fitnessLevelChange: WorkoutOutcomeFitnessLevelChange {
        var before: [Skill: Int] = [:]
        var after: [Skill: Int] = [:]
        for row in skills {
            before[row.skill] = row.levelBefore
            after[row.skill] = row.levelAfter
        }
        return WorkoutOutcomeFitnessLevelChange(
            before: HeadlineNumbers.powerLevel(levelsBySkill: before),
            after: HeadlineNumbers.powerLevel(levelsBySkill: after)
        )
    }

    /// The Power change only when this update raised it.
    public var fitnessLevelIncrease: WorkoutOutcomeFitnessLevelChange? {
        let change = fitnessLevelChange
        return change.after > change.before ? change : nil
    }
}

/// The two numbers the phone Home, the Watch Home and the complication lead
/// with. One model, so the surfaces cannot disagree about which comes first:
/// Power level is the headline (the OSRS combat-level analogue) and the total
/// is the footnote (audit finding F03).
public struct HomeHeadline: Equatable, Sendable {
    public let power: Int
    public let total: Int

    public init(power: Int, total: Int) {
        self.power = power
        self.total = total
    }

    public init(levelsBySkill: [Skill: Int]) {
        self.init(
            power: HeadlineNumbers.powerLevel(levelsBySkill: levelsBySkill),
            total: HeadlineNumbers.totalLevel(levelsBySkill: levelsBySkill)
        )
    }

    public static let primaryTitle = "Power level"
    public static let secondaryTitle = "Total level"
    /// The word a cramped surface (a complication) uses for the lead number.
    public static let primaryShortTitle = "Power"

    public var primaryValue: Int { power }
    public var secondaryValue: Int { total }
}
