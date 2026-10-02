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
}

/// One row in a skill's reverse-chronological XP ledger.
///
/// New earned awards are split into their original exercise occurrences. An
/// award without an immutable trace remains an aggregate row: its exercise
/// fields are nil, `setCount` is zero and `detailsAvailable` is false. This is
/// how legacy and granted XP stay visible without fabricating their source.
///
/// A nightly Atrophy event (`kind == SkillLedgerEntryKind.decay`) is the same
/// shape with `xp` negative — the amount that decay night removed — so a
/// plain sum of every entry's `xp` reconciles to `SkillTotals.total` when
/// that skill has never carried a muscle-memory bonus (decision D3). It
/// carries no exercise trace (`exerciseIndex`/`exerciseTitle` nil, `setCount`
/// zero, `detailsAvailable` false), the same shape an untraced legacy or
/// granted row already uses.
///
/// **Known gap (should-fix, second review):** `SkillTotals.total` is
/// `earned + granted + muscleMemory − decayed`, and this ledger has no row
/// for `muscle_memory_event` — the bonus XP a session pays over its base
/// while a skill climbs back to a level it has held (`v14-muscle-memory`'s
/// own migration comment: "nothing but the totals projection reads it").
/// Once a skill has any nonzero `muscleMemory`, the plain sum of its rows
/// undercounts `SkillTotals.total` by exactly that amount; the sum still
/// reconciles for `decayed` and for every skill that has never benefited
/// from muscle memory. Surfacing `muscle_memory_event` as its own ledger row
/// — the same pattern this decay row already established — is the fix, not
/// implemented on this branch; muscle memory's own visible marker on the
/// *workout result* screen is `sh-muscle-memory-tag`'s separate brief and
/// does not close this ledger gap.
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
        parentWorkoutTitle: String? = nil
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
    }
}

/// The authenticated wire contract returned by `GET /skills/{skill}/ledger`.
public struct SkillLedgerPayload: Codable, Sendable, Equatable {
    public let skill: String
    public let displayName: String
    public let activeEffects: [SkillActiveEffectPayload]
    public let entries: [SkillLedgerEntryPayload]
    /// True when older awards exist outside this bounded response, or when
    /// only decay rows were cut off to keep pace with a truncated award list
    /// (`nt-decay-warning-ux`, D3): trimming is one-directional, so decay
    /// rows older than the oldest shown award are dropped without setting
    /// this flag on their own. If more than 100 such rows are cut, a gap
    /// with no Atrophy rows can sit mid-list, between two award rows that
    /// are themselves shown in full — by design, documented in the spec's
    /// D3 limits, not a bug this flag is meant to surface.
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
