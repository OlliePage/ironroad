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
    /// Eligibility signal for the future neglect mechanic. The MVP UI does
    /// not present this as an active multiplier because ingest does not award
    /// that multiplier yet.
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
    public static func displayStates(
        from payload: SkillsPayload,
        laggingThreshold: Int = 10
    ) -> [SkillDisplayState] {
        var levels: [Skill: Int] = [:]
        var progress: [Skill: Double] = [:]

        for entry in payload.skills {
            guard let skill = entry.resolvedSkill else { continue }
            levels[skill] = min(
                max(entry.level, LevelCurve.minimumLevel),
                LevelCurve.maximumLevel
            )
            progress[skill] = min(max(entry.progress, 0), 1)
        }

        let liftingLevels = Skill.lifting.map {
            Double(levels[$0] ?? LevelCurve.minimumLevel)
        }
        let liftingAverage = liftingLevels.isEmpty
            ? 0
            : liftingLevels.reduce(0, +) / Double(liftingLevels.count)

        return Skill.allCases.map { skill in
            let level = levels[skill] ?? LevelCurve.minimumLevel
            return SkillDisplayState(
                skill: skill,
                level: level,
                progress: progress[skill] ?? 0,
                isLagging: skill.isLifting
                    && Double(level) < liftingAverage - Double(laggingThreshold)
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

/// The number every Home surface leads with, and the one it shows second.
///
/// The phone's Home, the Watch's Home and the Watch's headline complication
/// all read this one value, so they can never again lead with different
/// numbers (audit F03: the phone led with Power and the Watch with Total).
/// Power leads: it replaced the Fitness headline on phone, Watch and
/// complications (2026-09-19 amendment), it is the hero the approved native
/// Home was reviewed with, and it is the only one the complication can show.
/// Total level is the second line. The September 6 grill decision (and the
/// spec's "Headline placement" paragraph) still say Total leads Home; that
/// conflict is Ollie's to settle, and changing `leadMetric` is the one edit
/// that moves every surface together.
public struct HomeHeadline: Sendable, Equatable {
    public enum Metric: String, CaseIterable, Sendable {
        case power
        case total

        /// Player copy, sentence case. Callers upper-case it where their
        /// label style needs it.
        public var title: String {
            switch self {
            case .power: "Power level"
            case .total: "Total level"
            }
        }

        /// The word a cramped surface (the Watch, a complication) uses.
        public var shortTitle: String {
            switch self {
            case .power: "Power"
            case .total: "Total"
            }
        }
    }

    /// One metric and its current value.
    public struct Reading: Sendable, Equatable {
        public let metric: Metric
        public let value: Int

        public init(metric: Metric, value: Int) {
            self.metric = metric
            self.value = value
        }
    }

    public static let leadMetric: Metric = .power
    public static let secondaryMetric: Metric = .total

    public let powerLevel: Int
    public let totalLevel: Int

    public init(powerLevel: Int, totalLevel: Int) {
        self.powerLevel = powerLevel
        self.totalLevel = totalLevel
    }

    public init(levelsBySkill: [Skill: Int]) {
        self.init(
            powerLevel: HeadlineNumbers.powerLevel(levelsBySkill: levelsBySkill),
            totalLevel: HeadlineNumbers.totalLevel(levelsBySkill: levelsBySkill)
        )
    }

    public func value(of metric: Metric) -> Int {
        switch metric {
        case .power: powerLevel
        case .total: totalLevel
        }
    }

    public var lead: Reading { Reading(metric: Self.leadMetric, value: value(of: Self.leadMetric)) }
    public var secondary: Reading { Reading(metric: Self.secondaryMetric, value: value(of: Self.secondaryMetric)) }
}

/// What a skill's within-level progress bar says, on the Skills grid and on
/// the skill's own page. The bar is progress through the current level, not
/// towards 99, so it always names the level it is filling towards.
public enum SkillProgressCopy {
    /// Whole per cent through the level, rounded down so the bar never
    /// claims 100 before the level lands.
    public static func percent(_ progress: Double) -> Int {
        guard progress.isFinite else { return 0 }
        return Int((min(max(progress, 0), 1) * 100).rounded(.down))
    }

    /// "42 per cent to level 70", or "maximum level" at 99.
    public static func accessibilityValue(level: Int, progress: Double) -> String {
        guard let next = nextLevel(after: level) else { return "maximum level" }
        return "\(percent(progress)) per cent to level \(next)"
    }

    /// The visible label over a bar: "TO LEVEL 70". Nil at 99.
    public static func label(level: Int) -> String? {
        nextLevel(after: level).map { "TO LEVEL \($0)" }
    }

    private static func nextLevel(after level: Int) -> Int? {
        level >= LevelCurve.maximumLevel ? nil : max(level, LevelCurve.minimumLevel) + 1
    }
}
