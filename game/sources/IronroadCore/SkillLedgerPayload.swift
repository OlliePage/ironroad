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

/// The `kind` string a nightly Atrophy row carries (`nt-decay-warning-ux`,
/// decision D3). Kept as a named constant rather than a third `XPKind` case:
/// `XPKind` is `xp_event`/`Projection`'s own closed domain (earned or
/// granted, exhaustively switched on elsewhere), while a ledger entry's
/// `kind` is deliberately a forward-compatible free string so an older
/// client that has never heard of "decay" still decodes the row instead of
/// rejecting the page.
public enum SkillLedgerEntryKind {
    public static let decay = "decay"
    public static let energyCheck = "energy_check"
    public static let muscleMemory = "muscle_memory"
    public static let projectionAdjustment = "projection_adjustment"
    public static let awardAdjustment = "award_adjustment"
    public static let decayAdjustment = "decay_adjustment"
    public static let balanceAdjustment = "balance_adjustment"
}

/// One row in a skill's reverse-chronological XP ledger.
///
/// New earned awards are split into their original exercise occurrences. An
/// award without an immutable trace remains an aggregate row: its exercise
/// fields are nil, `setCount` is zero and `detailsAvailable` is false. This is
/// how legacy and granted XP stay visible without fabricating their source.
///
/// Cached Energy history keeps each original source and its dated signed changes.
/// A complete traversal including decay reconciles to the current skill total.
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
    /// Stage 5: set for an `activity-` entry that holds a Hevy record, so
    /// the skill history names and opens the workout, not a separate
    /// activity entry (owner decision 6). `nil` for every other entry.
    public let parentWorkoutID: String?
    public let parentWorkoutTitle: String?
    public let frozenOriginal: Bool?
    public let sourceRemoved: Bool?
    public let energyCheck: RecoveryEnergyCheckPayload?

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
        detailsAvailable: Bool,
        parentWorkoutID: String? = nil,
        parentWorkoutTitle: String? = nil,
        frozenOriginal: Bool? = nil,
        sourceRemoved: Bool? = nil,
        energyCheck: RecoveryEnergyCheckPayload? = nil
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
        self.parentWorkoutID = parentWorkoutID
        self.parentWorkoutTitle = parentWorkoutTitle
        self.frozenOriginal = frozenOriginal
        self.sourceRemoved = sourceRemoved
        self.energyCheck = energyCheck
    }
}

/// The authenticated wire contract returned by `GET /skills/{skill}/ledger`.
public struct SkillLedgerPayload: Codable, Sendable, Equatable {
    public let skill: String
    public let displayName: String
    public let activeEffects: [SkillActiveEffectPayload]
    public let entries: [SkillLedgerEntryPayload]
    /// More logical groups remain. Resume with nextCursor when supplied.
    public let hasMore: Bool
    public let nextCursor: String?
    /// Full twelve-week training history, independent of this ledger page.
    /// nil means an older server did not supply the history.
    public let weeklyXP: [WeeklyXPPayload]?
    /// Training XP of the London calendar day that held the server's clock,
    /// from the same awards as `weeklyXP`. nil means an older server did not
    /// supply it; a day without training is a known zero.
    public let todayXP: Double?

    public init(
        skill: String,
        displayName: String,
        activeEffects: [SkillActiveEffectPayload],
        entries: [SkillLedgerEntryPayload],
        hasMore: Bool,
        nextCursor: String? = nil,
        weeklyXP: [WeeklyXPPayload]? = nil,
        todayXP: Double? = nil
    ) {
        self.skill = skill
        self.displayName = displayName
        self.activeEffects = activeEffects
        self.entries = entries
        self.hasMore = hasMore
        self.nextCursor = nextCursor
        self.weeklyXP = weeklyXP
        self.todayXP = todayXP
    }
}
