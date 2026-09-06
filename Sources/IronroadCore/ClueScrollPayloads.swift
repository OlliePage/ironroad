import Foundation

/// `GET /quests`: one clue scroll, wherever it sits — active, completed or
/// perished. `progress` is computed live (Decision 6): the best session's
/// count in `[issuedAt, min(now, expiresAt)]`, never the single session that
/// happened to be judged when it last changed.
public struct ClueScrollPayload: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let template: String
    public let conditionText: String
    public let skill: String?
    /// `untrained_skills`' full candidate set, display names (fixer pass
    /// H2): the condition names a count of these, not one fixed skill, so
    /// the phone needs the whole list to render what counts. `nil` for
    /// every other template.
    public let skills: [String]?
    public let target: Int
    public let progress: Int
    public let issuedAt: Date
    public let expiresAt: Date
    /// `ceil((expiresAt − now) / secondsPerDay)`, never negative.
    public let daysRemaining: Int
    public let completedAt: Date?
    public let completedWorkoutID: String?
    public let reward: [SessionDropItemPayload]

    public init(
        id: String,
        template: String,
        conditionText: String,
        skill: String?,
        skills: [String]? = nil,
        target: Int,
        progress: Int,
        issuedAt: Date,
        expiresAt: Date,
        daysRemaining: Int,
        completedAt: Date?,
        completedWorkoutID: String?,
        reward: [SessionDropItemPayload]
    ) {
        self.id = id
        self.template = template
        self.conditionText = conditionText
        self.skill = skill
        self.skills = skills
        self.target = target
        self.progress = progress
        self.issuedAt = issuedAt
        self.expiresAt = expiresAt
        self.daysRemaining = daysRemaining
        self.completedAt = completedAt
        self.completedWorkoutID = completedWorkoutID
        self.reward = reward
    }
}

/// `GET /quests`'s full response: scrolls never occupy a bag slot, so this
/// is their only home. `completed` and `perished` are bounded by
/// `ClueScrollConstants.maximumListed`, newest first; `active` is not
/// bounded here, only structurally by `ClueScrollRules.maximumActiveScrolls`.
public struct QuestsPayload: Codable, Sendable, Equatable {
    public let active: [ClueScrollPayload]
    public let completed: [ClueScrollPayload]
    public let perished: [ClueScrollPayload]

    public init(
        active: [ClueScrollPayload],
        completed: [ClueScrollPayload],
        perished: [ClueScrollPayload]
    ) {
        self.active = active
        self.completed = completed
        self.perished = perished
    }
}
