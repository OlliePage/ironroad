import Foundation

/// One skill in the wire format returned by `GET /skills`.
///
/// `skill` deliberately remains a string so a server that learns a new skill
/// cannot make an older app reject all of the skills it still understands.
public struct SkillPayload: Codable, Sendable, Equatable {
    public let skill: String
    public let displayName: String
    public let level: Int
    public let earnedXP: Double
    public let grantedXP: Double
    public let totalXP: Double
    /// Nil when the skill has reached level 99.
    public let xpToNextLevel: Int?
    public let progress: Double

    public init(
        skill: String,
        displayName: String,
        level: Int,
        earnedXP: Double,
        grantedXP: Double,
        totalXP: Double,
        xpToNextLevel: Int?,
        progress: Double
    ) {
        self.skill = skill
        self.displayName = displayName
        self.level = level
        self.earnedXP = earnedXP
        self.grantedXP = grantedXP
        self.totalXP = totalXP
        self.xpToNextLevel = xpToNextLevel
        self.progress = progress
    }

    public var resolvedSkill: Skill? { Skill(rawValue: skill) }
}

/// The shared wire format returned by `GET /skills`.
public struct SkillsPayload: Codable, Sendable, Equatable {
    public let skills: [SkillPayload]
    public let totalLevel: Int

    public init(skills: [SkillPayload], totalLevel: Int) {
        self.skills = skills
        self.totalLevel = totalLevel
    }
}
