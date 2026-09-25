import Foundation

/// One authoritative effect currently changing the selected skill.
///
/// The kind fields deliberately remain strings. Equipment, events and other
/// progression systems can add new effect vocabulary without making an older
/// app reject the rest of the skill ledger.
public struct SkillActiveEffectPayload: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let title: String
    /// Authoritative user-facing effect summary, including its formatted
    /// magnitude. Clients must not infer units from `effectKind`.
    public let detail: String
    public let sourceKind: String
    public let effectKind: String
    public let expiresAt: Date?

    public init(
        id: String,
        title: String,
        detail: String,
        sourceKind: String,
        effectKind: String,
        expiresAt: Date?
    ) {
        self.id = id
        self.title = title
        self.detail = detail
        self.sourceKind = sourceKind
        self.effectKind = effectKind
        self.expiresAt = expiresAt
    }
}

/// One row in a skill's reverse-chronological XP ledger.
///
/// New earned awards are split into their original exercise occurrences. An
/// award without an immutable trace remains an aggregate row: its exercise
/// fields are nil, `setCount` is zero and `detailsAvailable` is false. This is
/// how legacy and granted XP stay visible without fabricating their source.
public struct SkillLedgerEntryPayload: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let workoutID: String
    public let workoutTitle: String
    public let occurredAt: Date
    public let exerciseIndex: Int?
    public let exerciseTitle: String?
    /// Hevy's exercise template ID, so a client can draw the exercise's
    /// picture. Optional on the wire: a server older than this field, a
    /// legacy row and a custom exercise with no template all omit it.
    public let exerciseTemplateID: String?
    public let setCount: Int
    public let xp: Double
    /// Forward-compatible award vocabulary. Currently `earned` or `granted`.
    public let kind: String
    public let detailsAvailable: Bool

    public init(
        id: String,
        workoutID: String,
        workoutTitle: String,
        occurredAt: Date,
        exerciseIndex: Int?,
        exerciseTitle: String?,
        exerciseTemplateID: String? = nil,
        setCount: Int,
        xp: Double,
        kind: String,
        detailsAvailable: Bool
    ) {
        self.id = id
        self.workoutID = workoutID
        self.workoutTitle = workoutTitle
        self.occurredAt = occurredAt
        self.exerciseIndex = exerciseIndex
        self.exerciseTitle = exerciseTitle
        self.exerciseTemplateID = exerciseTemplateID
        self.setCount = setCount
        self.xp = xp
        self.kind = kind
        self.detailsAvailable = detailsAvailable
    }
}

/// The authenticated wire contract returned by `GET /skills/{skill}/ledger`.
public struct SkillLedgerPayload: Codable, Sendable, Equatable {
    public let skill: String
    public let displayName: String
    public let activeEffects: [SkillActiveEffectPayload]
    public let entries: [SkillLedgerEntryPayload]
    /// True when older awards exist outside this bounded response.
    public let hasMore: Bool

    public init(
        skill: String,
        displayName: String,
        activeEffects: [SkillActiveEffectPayload],
        entries: [SkillLedgerEntryPayload],
        hasMore: Bool
    ) {
        self.skill = skill
        self.displayName = displayName
        self.activeEffects = activeEffects
        self.entries = entries
        self.hasMore = hasMore
    }
}
