import Foundation

public enum WorkoutOutcomePresentationCategory: String, Codable, Sendable, Equatable {
    case workoutSummary
    case levelUp
    case rewardReady
    case equipmentFound
    case decayWarning
    case correction
    /// `it-random-events-server`: a lifting visitor has arrived.
    case visitorArrival
    /// `nt-diary-notices`: a diary tier, or a whole diary, has newly
    /// completed. Never a single task — those never notify.
    case diaryTier
    /// `pr-xp-forecast-nudges`: a planner nudge from the XP forecast.
    case planNudge
    case bonusWeekend
}

public enum WorkoutOutcomeCategoryIdentifier: String, Codable, Sendable, Equatable {
    case workoutSummary = "IRONROAD_WORKOUT_SUMMARY_V1"
    case levelUp = "IRONROAD_LEVEL_UP_V1"
    case rewardReady = "IRONROAD_REWARD_READY_V1"
    case equipmentFound = "IRONROAD_EQUIPMENT_FOUND_V1"
    case decayWarning = "IRONROAD_DECAY_WARNING_V1"
    case correction = "IRONROAD_CORRECTION_V1"
    case visitorArrival = "IRONROAD_VISITOR_ARRIVAL_V1"
    case diaryTier = "IRONROAD_DIARY_TIER_V1"
    case planNudge = "IRONROAD_PLAN_NUDGE_V1"
    case bonusWeekend = "IRONROAD_BONUS_WEEKEND_V1"
}

public enum WorkoutOutcomeActionIdentifier: String, Codable, Sendable, Equatable {
    case viewWorkout = "VIEW_WORKOUT"
    case viewLevels = "VIEW_LEVELS"
    case openLoot = "OPEN_LOOT"
    case viewEquipment = "VIEW_EQUIPMENT"
    case viewSkill = "VIEW_SKILL"
    case viewVisitor = "VIEW_VISITOR"
    case viewDiary = "VIEW_DIARY"
    case viewPlan = "VIEW_PLAN"
    case viewBonusWeekend = "VIEW_BONUS_WEEKEND"
}

public enum WorkoutOutcomePresentationRouteToken: String, Codable, Sendable, Equatable {
    case workoutOutcome = "workout_outcome"
    /// `nt-diary-notices`: tapping the notification opens that tier's (or
    /// whole diary's) celebration, never the generic outcome inbox.
    case diaryTier = "diary_tier"
    /// `pr-xp-forecast-nudges`: tapping opens the forecast screen the
    /// nudge names, never the outcome inbox.
    case planNudge = "plan_nudge"
    case bonusWeekend = "bonus_weekend"
}

public enum WorkoutOutcomeIconToken: Sendable, Equatable, Hashable, Codable {
    case adventureLog
    case skill(Skill)
    /// The derived Fitness (combat) level's own artwork.
    case fitness

    public var rawValue: String {
        switch self {
        case .adventureLog: "adventureLog"
        case .skill(let skill): "skill.\(skill.rawValue)"
        case .fitness: "fitness"
        }
    }

    public init(rawValue: String) throws {
        if rawValue == "adventureLog" {
            self = .adventureLog
            return
        }
        if rawValue == "fitness" {
            self = .fitness
            return
        }
        guard rawValue.hasPrefix("skill."),
              let skill = Skill(rawValue: String(rawValue.dropFirst("skill.".count))) else {
            throw WorkoutOutcomeContentError.invalidIconToken
        }
        self = .skill(skill)
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        try self.init(rawValue: container.decode(String.self))
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

public struct WorkoutOutcomePresentationPayload: Codable, Sendable, Equatable {
    public let contentVersion: Int
    public let category: WorkoutOutcomePresentationCategory
    public let categoryIdentifier: WorkoutOutcomeCategoryIdentifier
    public let title: String
    public let body: String
    public let iconToken: WorkoutOutcomeIconToken
    public let actionIdentifier: WorkoutOutcomeActionIdentifier
    public let actionTitle: String
    public let route: WorkoutOutcomePresentationRouteToken

    public init(
        contentVersion: Int,
        category: WorkoutOutcomePresentationCategory,
        categoryIdentifier: WorkoutOutcomeCategoryIdentifier,
        title: String,
        body: String,
        iconToken: WorkoutOutcomeIconToken,
        actionIdentifier: WorkoutOutcomeActionIdentifier,
        actionTitle: String,
        route: WorkoutOutcomePresentationRouteToken
    ) {
        self.contentVersion = contentVersion
        self.category = category
        self.categoryIdentifier = categoryIdentifier
        self.title = title
        self.body = body
        self.iconToken = iconToken
        self.actionIdentifier = actionIdentifier
        self.actionTitle = actionTitle
        self.route = route
    }

    /// The words for a result whose loot box or clue casket has been opened.
    /// They are stored with the result while it is sealed, and say that it
    /// waits. A result that leads with something else keeps its own.
    public var withRewardOpened: Self {
        with(SealedRewardWords.opened(body), actionTitle: SealedRewardWords.openedAction)
    }

    /// The words for a result while there is no telling whether its loot box or
    /// clue casket still waits.
    public var withRewardUnknown: Self { with(SealedRewardWords.unknown(body), actionTitle: actionTitle) }

    private func with(_ body: String?, actionTitle: String) -> Self {
        guard category == .rewardReady, let body else { return self }
        return Self(contentVersion: contentVersion, category: category, categoryIdentifier: categoryIdentifier,
                    title: title, body: body, iconToken: iconToken, actionIdentifier: actionIdentifier,
                    actionTitle: actionTitle, route: route)
    }

    @discardableResult
    public func validated() throws -> Self {
        guard contentVersion > 0 else {
            throw WorkoutOutcomeContentError.invalidContentVersion
        }
        try validateOutcomePlainText(title, bytes: 1...128)
        try validateOutcomePlainText(body, bytes: 1...512)
        try validateOutcomePlainText(actionTitle, bytes: 1...64)

        switch category {
        case .workoutSummary:
            guard route == .workoutOutcome,
                  categoryIdentifier == .workoutSummary,
                  actionIdentifier == .viewWorkout else {
                throw WorkoutOutcomeContentError.inconsistentPresentation
            }
        case .levelUp:
            guard route == .workoutOutcome,
                  categoryIdentifier == .levelUp,
                  actionIdentifier == .viewLevels,
                  iconToken != .adventureLog else {
                throw WorkoutOutcomeContentError.inconsistentPresentation
            }
        case .rewardReady:
            guard route == .workoutOutcome,
                  categoryIdentifier == .rewardReady,
                  actionIdentifier == .openLoot else {
                throw WorkoutOutcomeContentError.inconsistentPresentation
            }
        case .equipmentFound:
            guard route == .workoutOutcome,
                  categoryIdentifier == .equipmentFound,
                  actionIdentifier == .viewEquipment else {
                throw WorkoutOutcomeContentError.inconsistentPresentation
            }
        case .decayWarning:
            guard route == .workoutOutcome,
                  categoryIdentifier == .decayWarning,
                  actionIdentifier == .viewSkill else {
                throw WorkoutOutcomeContentError.inconsistentPresentation
            }
        case .correction:
            guard route == .workoutOutcome,
                  categoryIdentifier == .correction, actionIdentifier == .viewLevels else {
                throw WorkoutOutcomeContentError.inconsistentPresentation
            }
        case .visitorArrival:
            guard route == .workoutOutcome,
                  categoryIdentifier == .visitorArrival, actionIdentifier == .viewVisitor else {
                throw WorkoutOutcomeContentError.inconsistentPresentation
            }
        case .diaryTier:
            guard route == .diaryTier,
                  categoryIdentifier == .diaryTier, actionIdentifier == .viewDiary else {
                throw WorkoutOutcomeContentError.inconsistentPresentation
            }
        case .bonusWeekend:
            guard route == .bonusWeekend, categoryIdentifier == .bonusWeekend, actionIdentifier == .viewBonusWeekend else {
                throw WorkoutOutcomeContentError.inconsistentPresentation
            }
        case .planNudge:
            guard route == .planNudge,
                  categoryIdentifier == .planNudge, actionIdentifier == .viewPlan else {
                throw WorkoutOutcomeContentError.inconsistentPresentation
            }
        }
        return self
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        contentVersion = try container.decode(Int.self, forKey: .contentVersion)
        category = try container.decode(WorkoutOutcomePresentationCategory.self, forKey: .category)
        categoryIdentifier = try container.decode(WorkoutOutcomeCategoryIdentifier.self, forKey: .categoryIdentifier)
        title = try container.decode(String.self, forKey: .title)
        body = try container.decode(String.self, forKey: .body)
        iconToken = try container.decode(WorkoutOutcomeIconToken.self, forKey: .iconToken)
        actionIdentifier = try container.decode(WorkoutOutcomeActionIdentifier.self, forKey: .actionIdentifier)
        actionTitle = try container.decode(String.self, forKey: .actionTitle)
        route = try container.decode(WorkoutOutcomePresentationRouteToken.self, forKey: .route)
        try validated()
    }
}

/// APNs is only a route hint. The app fetches the saved find before showing
/// facts or offering a write. This category must never enter outcome inbox.
public enum EquipmentDiscoveryNotificationRoute {
    public static func parse(schemaVersion: Int?, route: String?, category: String?, eventID: String?) -> String? {
        guard schemaVersion == 1,
              route == WorkoutOutcomePresentationRouteToken.workoutOutcome.rawValue,
              category == WorkoutOutcomeCategoryIdentifier.equipmentFound.rawValue,
              let eventID, WorkoutOutcomeIdentifiers.isValidEventID(eventID) else { return nil }
        return eventID
    }
}

public enum WorkoutOutcomeRoute: Sendable, Equatable {
    case workoutOutcome(eventID: String)
    case inbox

    public static func parse(_ url: URL) -> Self {
        guard url.scheme?.lowercased() == "ironroad",
              url.host?.lowercased() == "outcomes" else {
            return .inbox
        }
        let components = url.path.split(separator: "/", omittingEmptySubsequences: true)
        guard components.count == 1 else { return .inbox }
        let eventID = String(components[0])
        guard WorkoutOutcomeIdentifiers.isValidEventID(eventID) else { return .inbox }
        return .workoutOutcome(eventID: eventID)
    }

    public var url: URL? {
        switch self {
        case .workoutOutcome(let eventID):
            guard WorkoutOutcomeIdentifiers.isValidEventID(eventID) else { return nil }
            return URL(string: "ironroad://outcomes/\(eventID)")
        case .inbox:
            return URL(string: "ironroad://outcomes")
        }
    }
}
