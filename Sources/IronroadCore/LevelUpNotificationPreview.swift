import CoreFoundation
import Foundation

/// What a level-up congratulations is about: one of the fifteen skills, or the
/// derived Fitness (combat) level. Fitness is a headline computed from the
/// skill levels (`HeadlineNumbers.fitnessLevel`); it never has XP of its own.
public enum LevelUpSubject: Sendable, Equatable, Hashable, Codable {
    case skill(Skill)
    case fitness

    /// Stats order for the fifteen skills, then Fitness. Notices, pushes and
    /// in-app cards all present in this order.
    public static let allCases: [LevelUpSubject] = Skill.allCases.map { .skill($0) } + [.fitness]

    /// Stable wire and storage token: the skill's raw value, or `fitness`.
    public var rawValue: String {
        switch self {
        case .skill(let skill): skill.rawValue
        case .fitness: "fitness"
        }
    }

    public init?(rawValue: String) {
        if rawValue == "fitness" {
            self = .fitness
        } else if let skill = Skill(rawValue: rawValue) {
            self = .skill(skill)
        } else {
            return nil
        }
    }

    public var displayName: String {
        switch self {
        case .skill(let skill): skill.displayName
        case .fitness: "Power"
        }
    }

    public var iconToken: WorkoutOutcomeIconToken {
        switch self {
        case .skill(let skill): .skill(skill)
        case .fitness: .fitness
        }
    }

    public init?(iconToken: WorkoutOutcomeIconToken) {
        switch iconToken {
        case .skill(let skill): self = .skill(skill)
        case .fitness: self = .fitness
        case .adventureLog: return nil
        }
    }

    /// The skill, when the subject is one; nil for Fitness.
    public var skill: Skill? {
        if case .skill(let skill) = self { return skill }
        return nil
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        guard let subject = LevelUpSubject(rawValue: raw) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unknown level-up subject '\(raw)'.")
        }
        self = subject
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

/// Bounded artwork and one final-level notification. `eventID` routes to the
/// canonical workout; `notificationID` distinguishes its per-subject messages.
/// The final level is a frozen preview, never a Stats update or seen receipt.
public struct LevelUpNotificationPreview: Sendable, Equatable {
    public let eventID: String
    public let notificationID: String
    public let subject: LevelUpSubject
    public let finalLevel: Int
    public let title: String
    public let body: String
    /// A level held before and climbed back to, which is a smaller moment than
    /// a new one. A push says it in its words alone.
    public var isRegained = false

    /// The same notice in other words.
    public func saying(title: String, body: String) -> Self {
        Self(eventID: eventID, notificationID: notificationID, subject: subject, finalLevel: finalLevel, title: title, body: body, isRegained: isRegained)
    }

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
              let subject = LevelUpSubject(iconToken: icon),
              let notificationID = userInfo["notification_id"] as? String,
              notificationID == LevelUpNotificationContent.identifier(eventID: eventID, subject: subject),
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
        return Self(eventID: eventID, notificationID: notificationID, subject: subject,
                    finalLevel: finalLevel, title: title, body: body)
    }

    private static func integer(_ value: Any?, in range: ClosedRange<Int>) -> Int? {
        pushUserInfoInteger(value, in: range)
    }
}

/// Whether a push carries bundled skill/Fitness art at all — the schema and
/// route a level-up notice and an Atrophy warning both share (`schema_version`,
/// `route`, `icon_token`), without the level-up-only fields
/// (`final_level`, `notification_id`, `level_up_version`) or a rich,
/// expandable layout.
///
/// Used only to decide whether the notification service extension should
/// attach `LevelUpNotificationThumbnail`'s bundled pixel art to the banner
/// (`nt-decay-warning-ux`, D2: the push names the skill(s) at risk "with
/// their pixel art" — Ollie, 22 and 24 September 2026). The rich, expandable
/// congratulations layout (`LevelUpNotificationContentController`) is
/// level-up-only and keeps using the stricter `LevelUpNotificationPreview
/// .parse`; a decay push's rich content extension remains out of scope for
/// this pass (item (d), deferred) — only its banner thumbnail is in scope.
public struct NotificationArtworkPreview: Sendable, Equatable {
    public let subject: LevelUpSubject

    /// Categories whose push both carries a skill/Fitness icon token and has
    /// been reviewed to be safe to show as bundled art without interpreting
    /// notification copy. Adding a category here is a deliberate decision,
    /// not a default: `parse` fails closed for everything else.
    static let artworkCategories: Set<WorkoutOutcomeCategoryIdentifier> = [.levelUp, .decayWarning]

    public static func parse(userInfo: [AnyHashable: Any], categoryIdentifier: String) -> Self? {
        guard pushUserInfoInteger(userInfo["schema_version"], in: 1...1) != nil,
              userInfo["route"] as? String == WorkoutOutcomePresentationRouteToken.workoutOutcome.rawValue,
              let category = WorkoutOutcomeCategoryIdentifier(rawValue: categoryIdentifier),
              artworkCategories.contains(category),
              let rawIcon = userInfo["icon_token"] as? String,
              let icon = try? WorkoutOutcomeIconToken(rawValue: rawIcon),
              let subject = LevelUpSubject(iconToken: icon)
        else { return nil }
        // A level-up push predates this per-skill schema — the old aggregate
        // alert covered several skills in one notice with no single subject
        // — exactly when it carries no `level_up_version`; that legacy shape
        // must keep its ordinary text, not borrow the first skill's art.
        // `.decayWarning` never carries this field and always names exactly
        // the one subject in `icon_token`, so it skips this check entirely.
        if category == .levelUp {
            guard pushUserInfoInteger(userInfo["level_up_version"], in: 1...1) != nil else { return nil }
        }
        return Self(subject: subject)
    }
}

/// Shared with `NotificationArtworkPreview`. Foundation bridges JSON `true`
/// to `NSNumber`, which can also cast to `Int(1)`; a boolean must never opt a
/// notification into either schema.
private func pushUserInfoInteger(_ value: Any?, in range: ClosedRange<Int>) -> Int? {
    guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
          let integer = value as? Int, range.contains(integer) else { return nil }
    return integer
}
