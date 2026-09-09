import CoreFoundation
import Foundation

/// Bounded artwork and text for a native notification. This is a preview of
/// stored copy, never an XP ledger, level calculation or seen receipt.
public struct LevelUpNotificationPreview: Sendable, Equatable {
    public let eventID: String
    public let skill: Skill
    public let title: String
    public let body: String

    public static func parse(
        userInfo: [AnyHashable: Any],
        title: String,
        body: String,
        categoryIdentifier: String
    ) -> Self? {
        // Foundation bridges JSON `true` to NSNumber, which can also cast to
        // Int(1). A boolean must never opt a notification into this schema.
        guard let schema = userInfo["schema_version"] as? NSNumber,
              CFGetTypeID(schema) != CFBooleanGetTypeID(),
              userInfo["schema_version"] as? Int == 1,
              userInfo["route"] as? String == WorkoutOutcomePresentationRouteToken.workoutOutcome.rawValue,
              let eventID = userInfo["event_id"] as? String,
              WorkoutOutcomeIdentifiers.isValidEventID(eventID),
              categoryIdentifier == WorkoutOutcomeCategoryIdentifier.levelUp.rawValue,
              let rawIcon = userInfo["icon_token"] as? String,
              let icon = try? WorkoutOutcomeIconToken(rawValue: rawIcon),
              case .skill(let skill) = icon,
              !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        do {
            try validateOutcomePlainText(title, bytes: 1...128)
            try validateOutcomePlainText(body, bytes: 1...512)
        } catch {
            return nil
        }
        // Keep the provided content byte-for-value; never infer a skill or
        // progression from words or extra numeric fields in the push payload.
        return Self(eventID: eventID, skill: skill, title: title, body: body)
    }
}
