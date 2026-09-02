import Foundation

public enum WorkoutOutcomeContentError: Error, Sendable, Equatable {
    case invalidContentVersion
    case invalidPlainText
    case invalidIconToken
    case invalidRoute
    case invalidFacts
    case inconsistentPresentation
    case unsupportedContentKey
}

public enum WorkoutOutcomeContentKey: Sendable, Equatable {
    case summary
    case zeroXP
    case singleLevel
    case multiLevel
    case sealedReward
    case decayWarning
    case bonusEvent
}

public struct WorkoutOutcomeContentArguments: Sendable, Equatable {
    public let workoutTitle: String
    public let wholeXP: Int
    public let skillAwards: [WorkoutOutcomeSkillAward]

    public init(
        workoutTitle: String,
        wholeXP: Int,
        skillAwards: [WorkoutOutcomeSkillAward]
    ) {
        self.workoutTitle = workoutTitle
        self.wholeXP = wholeXP
        self.skillAwards = skillAwards
    }
}

public struct WorkoutOutcomeContent: Sendable, Equatable {
    public let title: String
    public let body: String
    public let iconToken: WorkoutOutcomeIconToken
    public let actionIdentifier: WorkoutOutcomeActionIdentifier
    public let actionTitle: String

    public init(
        title: String,
        body: String,
        iconToken: WorkoutOutcomeIconToken,
        actionIdentifier: WorkoutOutcomeActionIdentifier,
        actionTitle: String
    ) {
        self.title = title
        self.body = body
        self.iconToken = iconToken
        self.actionIdentifier = actionIdentifier
        self.actionTitle = actionTitle
    }

    @discardableResult
    public func validated() throws -> Self {
        try validateOutcomePlainText(title, bytes: 1...128)
        try validateOutcomePlainText(body, bytes: 1...512)
        try validateOutcomePlainText(actionTitle, bytes: 1...64)
        return self
    }
}

public protocol WorkoutOutcomeContentProviding: Sendable {
    var contentVersion: Int { get }
    func content(
        for key: WorkoutOutcomeContentKey,
        arguments: WorkoutOutcomeContentArguments
    ) throws -> WorkoutOutcomeContent
}

public struct WorkoutOutcomePresentationFacts: Sendable, Equatable {
    public let workoutTitle: String
    public let totalXP: Double
    public let skillAwards: [WorkoutOutcomeSkillAward]
    public let reward: WorkoutOutcomeReward?

    public init(
        workoutTitle: String,
        totalXP: Double,
        skillAwards: [WorkoutOutcomeSkillAward],
        reward: WorkoutOutcomeReward?
    ) {
        self.workoutTitle = workoutTitle
        self.totalXP = totalXP
        self.skillAwards = skillAwards
        self.reward = reward
    }
}

public struct WorkoutOutcomePresentationResult: Sendable, Equatable {
    public let presentation: WorkoutOutcomePresentationPayload
    public let isPushEligible: Bool

    public init(
        presentation: WorkoutOutcomePresentationPayload,
        isPushEligible: Bool
    ) {
        self.presentation = presentation
        self.isPushEligible = isPushEligible
    }
}

public enum WorkoutOutcomePresenter {
    public static func make(
        facts: WorkoutOutcomePresentationFacts,
        preferences: NotificationPreferenceSet,
        content: any WorkoutOutcomeContentProviding
    ) throws -> WorkoutOutcomePresentationResult {
        guard facts.totalXP.isFinite,
              facts.totalXP >= 0,
              facts.totalXP <= Double(Int.max),
              content.contentVersion > 0 else {
            throw WorkoutOutcomeContentError.invalidFacts
        }
        let workoutTitle = WorkoutOutcomeText.sanitizedWorkoutTitle(facts.workoutTitle)

        let orderedAwards = facts.skillAwards.sorted {
            (Skill.allCases.firstIndex(of: $0.skill) ?? .max)
                < (Skill.allCases.firstIndex(of: $1.skill) ?? .max)
        }
        let levelAwards = orderedAwards.filter { $0.levelAfter > $0.levelBefore }
        let defaultLevelKey: WorkoutOutcomeContentKey = levelAwards.count == 1
            ? .singleLevel
            : .multiLevel

        let selected: (key: WorkoutOutcomeContentKey, push: Bool)
        if !levelAwards.isEmpty, preferences.levelUps {
            selected = (defaultLevelKey, true)
        } else if facts.reward != nil, preferences.lootReady {
            selected = (.sealedReward, true)
        } else if facts.totalXP > 0, preferences.workoutSummaries {
            selected = (.summary, true)
        } else if facts.totalXP == 0, preferences.zeroXPDiagnostics {
            selected = (.zeroXP, true)
        } else if !levelAwards.isEmpty {
            selected = (defaultLevelKey, false)
        } else if facts.reward != nil {
            selected = (.sealedReward, false)
        } else if facts.totalXP == 0 {
            selected = (.zeroXP, false)
        } else {
            selected = (.summary, false)
        }

        let arguments = WorkoutOutcomeContentArguments(
            workoutTitle: workoutTitle,
            wholeXP: Int(facts.totalXP.rounded(.down)),
            skillAwards: levelAwards
        )
        let rendered = try content.content(for: selected.key, arguments: arguments).validated()
        let category: WorkoutOutcomePresentationCategory
        let categoryIdentifier: WorkoutOutcomeCategoryIdentifier
        switch selected.key {
        case .singleLevel, .multiLevel:
            category = .levelUp
            categoryIdentifier = .levelUp
        case .sealedReward:
            category = .rewardReady
            categoryIdentifier = .rewardReady
        case .decayWarning:
            category = .decayWarning
            categoryIdentifier = .decayWarning
        case .summary, .zeroXP, .bonusEvent:
            category = .workoutSummary
            categoryIdentifier = .workoutSummary
        }

        let presentation = WorkoutOutcomePresentationPayload(
            contentVersion: content.contentVersion,
            category: category,
            categoryIdentifier: categoryIdentifier,
            title: rendered.title,
            body: rendered.body,
            iconToken: rendered.iconToken,
            actionIdentifier: rendered.actionIdentifier,
            actionTitle: rendered.actionTitle,
            route: .workoutOutcome
        )
        try presentation.validated()
        return WorkoutOutcomePresentationResult(
            presentation: presentation,
            isPushEligible: selected.push
        )
    }
}

public struct EnglishWorkoutOutcomeContentV1: WorkoutOutcomeContentProviding {
    public let contentVersion = 1

    public init() {}

    public func content(
        for key: WorkoutOutcomeContentKey,
        arguments: WorkoutOutcomeContentArguments
    ) throws -> WorkoutOutcomeContent {
        let xp = Self.grouped(arguments.wholeXP)
        switch key {
        case .summary:
            return WorkoutOutcomeContent(
                title: "Workout scored",
                body: "+\(xp) XP from \(arguments.workoutTitle).",
                iconToken: .adventureLog,
                actionIdentifier: .viewWorkout,
                actionTitle: "View workout"
            )
        case .zeroXP:
            return WorkoutOutcomeContent(
                title: "Workout checked",
                body: "No XP was awarded for \(arguments.workoutTitle). Open the log to see why.",
                iconToken: .adventureLog,
                actionIdentifier: .viewWorkout,
                actionTitle: "View workout"
            )
        case .singleLevel:
            guard let award = arguments.skillAwards.first else {
                throw WorkoutOutcomeContentError.invalidFacts
            }
            return WorkoutOutcomeContent(
                title: "Level up!",
                body: "\(award.skill.displayName) is now level \(award.levelAfter). +\(xp) XP from \(arguments.workoutTitle).",
                iconToken: .skill(award.skill),
                actionIdentifier: .viewLevels,
                actionTitle: "View levels"
            )
        case .multiLevel:
            guard arguments.skillAwards.count > 1 else {
                throw WorkoutOutcomeContentError.invalidFacts
            }
            let ranked = arguments.skillAwards.sorted { lhs, rhs in
                let lhsGain = lhs.levelAfter - lhs.levelBefore
                let rhsGain = rhs.levelAfter - rhs.levelBefore
                if lhsGain != rhsGain { return lhsGain > rhsGain }
                return (Skill.allCases.firstIndex(of: lhs.skill) ?? .max)
                    < (Skill.allCases.firstIndex(of: rhs.skill) ?? .max)
            }
            var facts = ranked.prefix(2).map {
                "\($0.skill.displayName) \($0.levelBefore) → \($0.levelAfter)"
            }
            if ranked.count > 2 {
                facts.append("+\(ranked.count - 2) more")
            }
            let levelsGained = arguments.skillAwards.reduce(0) {
                $0 + ($1.levelAfter - $1.levelBefore)
            }
            return WorkoutOutcomeContent(
                title: "\(levelsGained) levels gained!",
                body: facts.joined(separator: " · ") + " · +\(xp) XP.",
                iconToken: .skill(ranked[0].skill),
                actionIdentifier: .viewLevels,
                actionTitle: "View levels"
            )
        case .sealedReward:
            return WorkoutOutcomeContent(
                title: "Loot found",
                body: "+\(xp) XP from \(arguments.workoutTitle). A loot box is waiting.",
                iconToken: .adventureLog,
                actionIdentifier: .openLoot,
                actionTitle: "Open loot"
            )
        case .decayWarning, .bonusEvent:
            throw WorkoutOutcomeContentError.unsupportedContentKey
        }
    }

    private static func grouped(_ value: Int) -> String {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_GB")
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = 0
        formatter.minimumFractionDigits = 0
        formatter.usesGroupingSeparator = true
        return formatter.string(from: NSNumber(value: value)) ?? String(value)
    }
}

func validateOutcomePlainText(
    _ value: String,
    bytes: ClosedRange<Int>
) throws {
    guard bytes.contains(value.utf8.count),
          !value.unicodeScalars.contains(where: { $0.value < 0x20 || $0.value == 0x7F }) else {
        throw WorkoutOutcomeContentError.invalidPlainText
    }
}
