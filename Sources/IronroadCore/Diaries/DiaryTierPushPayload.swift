import Foundation

/// The custom data a diary-tier push notification carries (nt-diary-notices,
/// server branch `claude/diary-notices`): `"ironroad": {"kind": "diaryTier",
/// "diary": "<diary id>", "tier": "easy|medium|hard|elite", "diaryComplete":
/// true|false}`, alongside the ordinary `aps` alert. Defined here so both
/// the phone and the Watch decode the same shape; if `IronroadServer`/
/// `APNsKit` have not yet landed their own copy of this type when this
/// builds, this is that shared type, not a stand-in for it.
public struct DiaryTierPushPayload: Codable, Sendable, Equatable {
    public static let kind = "diaryTier"

    public let diary: DiaryID
    public let tier: DiaryTier
    public let diaryComplete: Bool

    public init(diary: DiaryID, tier: DiaryTier, diaryComplete: Bool) {
        self.diary = diary
        self.tier = tier
        self.diaryComplete = diaryComplete
    }

    private enum CodingKeys: String, CodingKey {
        case kind, diary, tier, diaryComplete
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard try container.decode(String.self, forKey: .kind) == Self.kind else {
            throw DecodingError.dataCorruptedError(
                forKey: .kind, in: container, debugDescription: "Not a diaryTier push")
        }
        diary = try container.decode(DiaryID.self, forKey: .diary)
        tier = try container.decode(DiaryTier.self, forKey: .tier)
        diaryComplete = try container.decode(Bool.self, forKey: .diaryComplete)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(Self.kind, forKey: .kind)
        try container.encode(diary, forKey: .diary)
        try container.encode(tier, forKey: .tier)
        try container.encode(diaryComplete, forKey: .diaryComplete)
    }

    /// Reads the `"ironroad"` dictionary out of a raw remote-notification
    /// `userInfo`, as delivered to `UNUserNotificationCenterDelegate` /
    /// `WKExtensionDelegate`. Returns nil for any other push (a workout
    /// outcome, a level-up, ...) rather than throwing, so a caller can try
    /// this decode unconditionally.
    public static func from(userInfo: [AnyHashable: Any]) -> Self? {
        guard let ironroad = userInfo["ironroad"] as? [String: Any] else { return nil }
        guard JSONSerialization.isValidJSONObject(ironroad),
              let data = try? JSONSerialization.data(withJSONObject: ironroad) else { return nil }
        return try? JSONDecoder().decode(Self.self, from: data)
    }
}
