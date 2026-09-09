import CoreFoundation
import Foundation

/// Bounded artwork and one final-level notification. `eventID` routes to the
/// canonical workout; `notificationID` distinguishes its per-skill messages.
/// The final level is a frozen preview, never a Stats update or seen receipt.
public struct LevelUpNotificationPreview: Sendable, Equatable {
    public let eventID: String
    public let notificationID: String
    public let skill: Skill
    public let finalLevel: Int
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
        guard integer(userInfo["schema_version"], in: 1...1) != nil,
              integer(userInfo["level_up_version"], in: 1...1) != nil,
              userInfo["route"] as? String == WorkoutOutcomePresentationRouteToken.workoutOutcome.rawValue,
              let eventID = userInfo["event_id"] as? String,
              WorkoutOutcomeIdentifiers.isValidEventID(eventID),
              categoryIdentifier == WorkoutOutcomeCategoryIdentifier.levelUp.rawValue,
              let rawIcon = userInfo["icon_token"] as? String,
              let icon = try? WorkoutOutcomeIconToken(rawValue: rawIcon),
              case .skill(let skill) = icon,
              let notificationID = userInfo["notification_id"] as? String,
              notificationID == LevelUpNotificationContent.identifier(eventID: eventID, skill: skill),
              let finalLevel = integer(userInfo["final_level"], in: LevelCurve.minimumLevel...LevelCurve.maximumLevel),
              !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        do {
            try validateOutcomePlainText(title, bytes: 1...128)
            try validateOutcomePlainText(body, bytes: 1...512)
        } catch {
            return nil
        }
        // Keep provided copy verbatim, including older frozen wording. The
        // explicit version/identity distinguish it from a legacy aggregate.
        return Self(eventID: eventID, notificationID: notificationID, skill: skill,
                    finalLevel: finalLevel, title: title, body: body)
    }

    private static func integer(_ value: Any?, in range: ClosedRange<Int>) -> Int? {
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
              let integer = value as? Int, range.contains(integer) else { return nil }
        return integer
    }
}
