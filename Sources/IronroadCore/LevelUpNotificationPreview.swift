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
        case .fitness: "Fitness"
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
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
              let integer = value as? Int, range.contains(integer) else { return nil }
        return integer
    }
}
