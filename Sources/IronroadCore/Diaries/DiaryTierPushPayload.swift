import Foundation

/// The APNs custom `"ironroad"` payload key for a diary tier or whole-diary
/// completion push (`nt-diary-notices`). Both the server
/// (`APNsPushProvider.makeRequest`) and the app decode this exact shape
/// alongside the ordinary `aps` alert — it carries the structured facts a
/// tap needs to open the right celebration, never the display copy itself.
///
/// The wire contract is fixed by the builder brief and must never change
/// without a coordinated version bump: `kind` is always the literal
/// `"diaryTier"`, `diary` is the diary id string, `tier` is one of
/// `"easy"`, `"medium"`, `"hard"`, `"elite"`, and `diaryComplete` is true
/// only when this event finished the whole diary (all four tiers), in which
/// case the notification is for the diary, not for `tier` alone.
public struct DiaryTierPushPayload: Codable, Sendable, Equatable {
    public let kind: String
    public let diary: String
    public let tier: String
    public let diaryComplete: Bool

    public init(diary: DiaryID, tier: DiaryTier, diaryComplete: Bool) {
        self.kind = "diaryTier"
        self.diary = diary.rawValue
        self.tier = tier.rawValue
        self.diaryComplete = diaryComplete
    }
}
