import Foundation

/// What the recording behind an award measured, read from its stored record,
/// so an activity saved before this existed shows its figures too. Each app
/// records different things, hence the optionals.
public struct ActivityMeasurementsPayload: Codable, Sendable, Equatable {
    /// Nil for a Hevy row: its window is the whole workout's, not its own.
    public let startedAt: Date?
    public let endedAt: Date
    public let activeSeconds: Double?
    public let elapsedSeconds: Double?
    public let distanceMetres: Double?
    public let averageWatts: Double?

    public init(
        startedAt: Date?, endedAt: Date, activeSeconds: Double?, elapsedSeconds: Double?,
        distanceMetres: Double?, averageWatts: Double?
    ) {
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.activeSeconds = activeSeconds
        self.elapsedSeconds = elapsedSeconds
        self.distanceMetres = distanceMetres
        self.averageWatts = averageWatts
    }
}

/// One skill's part of an award: `baseXP × weekend × Energy × levelMultiplier`
/// is `earnedXP`, and muscle memory was added to that.
public struct ActivitySkillXPBasisPayload: Codable, Sendable, Equatable {
    /// `Skill.rawValue`, as `WorkoutXPAttributionPayload` carries it, so a
    /// skill this app does not know cannot stop the receipt decoding.
    public let skill: String
    /// How much of the activity's base XP this skill was paid.
    public let share: Double
    public let baseXP: Double
    /// The level held just before the activity. Nil when the rules give this
    /// skill no level multiplier.
    public let levelBefore: Int?
    public let levelMultiplier: Double
    public let earnedXP: Double
    public let muscleMemoryXP: Double

    public init(
        skill: String, share: Double, baseXP: Double, levelBefore: Int?, levelMultiplier: Double,
        earnedXP: Double, muscleMemoryXP: Double
    ) {
        self.skill = skill
        self.share = share
        self.baseXP = baseXP
        self.levelBefore = levelBefore
        self.levelMultiplier = levelMultiplier
        self.earnedXP = earnedXP
        self.muscleMemoryXP = muscleMemoryXP
    }
}

/// The sum behind an activity's XP. Where the rules priced its minutes,
/// `minuteXP × creditedMinutes × (paceFactor ?? 1) × (estimateShare ?? 1)`
/// is `baseXP`; an award scored from heart rate, or on the Flexibility curve,
/// carries `baseXP` alone.
public struct ActivityXPBasisPayload: Codable, Sendable, Equatable {
    /// The scoring version whose rules priced `baseXP`.
    public let scoringVersion: Int
    public let minuteXP: Double?
    public let referenceSpeedMetresPerSecond: Double?
    public let referenceWatts: Double?
    /// Minutes the distance takes at the reference speed, or the time itself
    /// when the activity was scored from power or from time alone.
    public let creditedMinutes: Double?
    /// `paceFactor` before the rules' lowest and highest limits.
    public let measuredPaceFactor: Double?
    /// What going faster or slower than the reference multiplied the minutes by.
    public let paceFactor: Double?
    /// The part of a measured activity's rate that a time-only estimate pays.
    public let estimateShare: Double?
    public let baseXP: Double
    public let weekendMultiplier: Double
    public let energyMultiplier: Double
    /// Every skill the activity paid, the one paid most first.
    public let skills: [ActivitySkillXPBasisPayload]

    public init(
        scoringVersion: Int, minuteXP: Double?, referenceSpeedMetresPerSecond: Double?, referenceWatts: Double?,
        creditedMinutes: Double?, measuredPaceFactor: Double?, paceFactor: Double?, estimateShare: Double?,
        baseXP: Double, weekendMultiplier: Double, energyMultiplier: Double, skills: [ActivitySkillXPBasisPayload]
    ) {
        self.scoringVersion = scoringVersion
        self.minuteXP = minuteXP
        self.referenceSpeedMetresPerSecond = referenceSpeedMetresPerSecond
        self.referenceWatts = referenceWatts
        self.creditedMinutes = creditedMinutes
        self.measuredPaceFactor = measuredPaceFactor
        self.paceFactor = paceFactor
        self.estimateShare = estimateShare
        self.baseXP = baseXP
        self.weekendMultiplier = weekendMultiplier
        self.energyMultiplier = energyMultiplier
        self.skills = skills
    }
}

extension ActivityXPBasisPayload {
    /// Works an award's sum back out of what was stored.
    public static func workingOut(
        record: ActivityRecord, method: ActivityScoreMethod, rules: ScoringVersion, grading: ScoringVersion,
        baseXP: [Skill: Double], earned: [Skill: Double], muscleMemory: [Skill: Double],
        weekendMultiplier: Double, energyMultiplier: Double
    ) -> ActivityXPBasisPayload? {
        nil
    }
}
