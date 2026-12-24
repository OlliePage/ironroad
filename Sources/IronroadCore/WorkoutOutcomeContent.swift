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
    public let levelChanges: [WorkoutOutcomeSkillProgression]
    public let reward: WorkoutOutcomeReward?
    /// The part of `wholeXP` that `activities` earned, when the workout's sets earned some
    /// as well. Nil when one or the other earned all of it.
    public let wholeActivityXP: Int?
    public let activities: [ActivityType]

    public init(
        workoutTitle: String,
        wholeXP: Int,
        skillAwards: [WorkoutOutcomeSkillAward],
        levelChanges: [WorkoutOutcomeSkillProgression]? = nil,
        reward: WorkoutOutcomeReward? = nil,
        wholeActivityXP: Int? = nil,
        activities: [ActivityType] = []
    ) {
        self.workoutTitle = workoutTitle
        self.wholeXP = wholeXP
        self.skillAwards = skillAwards
        self.reward = reward
        self.wholeActivityXP = wholeActivityXP
        self.activities = activities
        self.levelChanges = levelChanges ?? skillAwards.map {
            .init(skill: $0.skill, totalXPBefore: $0.totalXPBefore, totalXPAfter: $0.totalXPAfter,
                  levelBefore: $0.levelBefore, levelAfter: $0.levelAfter)
        }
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
    public let progression: WorkoutOutcomeProgressionSnapshot?
    /// Kinetics the workout itself forged. Nil before Kinetics began.
    public let forged: Int64?
    /// What the runs, rides and rows that came with the workout earned and forged. Each is
    /// paid under an id of its own, so `totalXP` and `forged` leave it out; the Log's row for
    /// the workout adds it.
    public let activityXP: Double
    public let activityForged: Int64
    public let activities: [ActivityType]
    /// Those inside the workout that Apple Health had sent before it. Each was paid and
    /// announced then, and has a line of its own in the Log.
    public let sentBefore: [ActivityType]

    public init(
        workoutTitle: String,
        totalXP: Double,
        skillAwards: [WorkoutOutcomeSkillAward],
        reward: WorkoutOutcomeReward?,
        progression: WorkoutOutcomeProgressionSnapshot? = nil,
        forged: Int64? = nil,
        activityXP: Double = 0,
        activityForged: Int64 = 0,
        activities: [ActivityType] = [],
        sentBefore: [ActivityType] = []
    ) {
        self.workoutTitle = workoutTitle
        self.totalXP = totalXP
        self.skillAwards = skillAwards
        self.reward = reward
        self.progression = progression
        self.forged = forged
        self.activityXP = activityXP
        self.activityForged = activityForged
        self.activities = activities
        self.sentBefore = sentBefore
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
        let totalXP = facts.totalXP + facts.activityXP
        guard totalXP.isFinite,
              facts.totalXP >= 0,
              facts.activityXP >= 0,
              totalXP <= Double(Int.max),
              content.contentVersion > 0 else {
            throw WorkoutOutcomeContentError.invalidFacts
        }
        let workoutTitle = WorkoutOutcomeText.sanitizedWorkoutTitle(facts.workoutTitle)

        let orderedAwards = facts.skillAwards.sorted {
            (Skill.allCases.firstIndex(of: $0.skill) ?? .max)
                < (Skill.allCases.firstIndex(of: $1.skill) ?? .max)
        }
        let levelAwards = orderedAwards.filter { $0.levelAfter > $0.levelBefore }
        let levelChanges = facts.progression?.levelIncreases ?? levelAwards.map {
            WorkoutOutcomeSkillProgression(skill: $0.skill, totalXPBefore: $0.totalXPBefore,
                totalXPAfter: $0.totalXPAfter, levelBefore: $0.levelBefore, levelAfter: $0.levelAfter)
        }
        let defaultLevelKey: WorkoutOutcomeContentKey = levelChanges.count == 1
            ? .singleLevel
            : .multiLevel

        // Apple Health may have sent a row, and had it paid and announced, before the
        // workout that holds it came. A workout of nothing else then has no news.
        let isNews = facts.totalXP > 0 || facts.progression?.raisesASkill ?? true
        let selected: (key: WorkoutOutcomeContentKey, push: Bool)
        if !levelChanges.isEmpty, preferences.levelUps {
            selected = (defaultLevelKey, true)
        } else if facts.reward != nil, preferences.lootReady {
            selected = (.sealedReward, true)
        } else if totalXP > 0, preferences.workoutSummaries {
            selected = (.summary, isNews)
        } else if totalXP == 0, preferences.zeroXPDiagnostics {
            selected = (.zeroXP, true)
        } else if !levelChanges.isEmpty {
            selected = (defaultLevelKey, false)
        } else if facts.reward != nil {
            selected = (.sealedReward, false)
        } else if totalXP == 0 {
            selected = (.zeroXP, false)
        } else {
            selected = (.summary, false)
        }

        func whole(_ xp: Double) -> Int { Int(xp.rounded(.toNearestOrEven)) }   // as `XPFormat` writes it on every page
        let bothEarned = whole(facts.totalXP) > 0 && whole(facts.activityXP) > 0
        let arguments = WorkoutOutcomeContentArguments(
            workoutTitle: workoutTitle,
            wholeXP: whole(totalXP),
            skillAwards: levelAwards,
            levelChanges: levelChanges,
            reward: facts.reward,
            wholeActivityXP: bothEarned ? whole(facts.activityXP) : nil,
            activities: facts.activities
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

/// Schema 2 describes the workout award and transaction-time current levels
/// separately. Existing frozen content-version-1 strings never change.
public struct EnglishWorkoutOutcomeContentV2: WorkoutOutcomeContentProviding {
    public let contentVersion = 2
    public init() {}

    public func content(for key: WorkoutOutcomeContentKey, arguments: WorkoutOutcomeContentArguments) throws -> WorkoutOutcomeContent {
        let xp = EnglishWorkoutOutcomeContentV1.grouped(arguments.wholeXP), inside = Self.activityPart(of: arguments)
        switch key {
        case .singleLevel:
            guard arguments.levelChanges.count == 1, let change = arguments.levelChanges.first,
                  change.levelChange > 0 else { throw WorkoutOutcomeContentError.invalidFacts }
            return WorkoutOutcomeContent(title: "Level up!",
                body: "\(change.skill.displayName) is now level \(change.levelAfter). \(xp) XP earned from \(arguments.workoutTitle)\(inside).",
                iconToken: .skill(change.skill), actionIdentifier: .viewLevels, actionTitle: "View levels")
        case .multiLevel:
            guard arguments.levelChanges.count > 1, arguments.levelChanges.allSatisfy({ $0.levelChange > 0 }) else {
                throw WorkoutOutcomeContentError.invalidFacts
            }
            let ranked = arguments.levelChanges.sorted {
                if $0.levelChange != $1.levelChange { return $0.levelChange > $1.levelChange }
                return Skill.allCases.firstIndex(of: $0.skill)! < Skill.allCases.firstIndex(of: $1.skill)!
            }
            var facts = ranked.prefix(2).map { "\($0.skill.displayName) \($0.levelBefore) → \($0.levelAfter)" }
            if ranked.count > 2 { facts.append("+\(ranked.count - 2) more") }
            return WorkoutOutcomeContent(title: "\(ranked.reduce(0) { $0 + $1.levelChange }) levels gained!",
                body: facts.joined(separator: " · ") + " · \(xp) XP earned\(inside).",
                iconToken: .skill(ranked[0].skill), actionIdentifier: .viewLevels, actionTitle: "View levels")
        case .summary:
            return WorkoutOutcomeContent(title: "Scored",
                body: "\(xp) XP earned from \(arguments.workoutTitle)\(inside). Current stats updated.",
                iconToken: .adventureLog, actionIdentifier: .viewWorkout, actionTitle: "View the log")
        default:
            return try EnglishWorkoutOutcomeContentV1().content(for: key, arguments: arguments)
        }
    }

    /// " (743 from Rowing)", or nothing when the workout's sets or its activities earned it all.
    static func activityPart(of arguments: WorkoutOutcomeContentArguments) -> String {
        guard let xp = arguments.wholeActivityXP, !arguments.activities.isEmpty else { return "" }
        var titles: [String] = []
        for title in arguments.activities.map(ActivityDisplayCopy.title) where !titles.contains(title) { titles.append(title) }
        let names = titles.count > 2 ? "\(titles.count) activities" : titles.joined(separator: " and ")
        return " (\(EnglishWorkoutOutcomeContentV1.grouped(xp)) from \(names))"
    }
}

/// Version two's wording plus the sealed reward (`nt-reward-reveal`), which
/// version two left to version one's older "+N XP from" grammar. A completed
/// clue scroll is announced as its casket; neither form names what is inside.
/// Stored version-one and version-two presentations never change.
public struct EnglishWorkoutOutcomeContentV3: WorkoutOutcomeContentProviding {
    public let contentVersion = 3
    public init() {}

    public func content(for key: WorkoutOutcomeContentKey, arguments: WorkoutOutcomeContentArguments) throws -> WorkoutOutcomeContent {
        guard key == .sealedReward else {
            return try EnglishWorkoutOutcomeContentV2().content(for: key, arguments: arguments)
        }
        guard case .sealed(_, let clueCasket)? = arguments.reward else {
            throw WorkoutOutcomeContentError.invalidFacts
        }
        let container = clueCasket ? "clue casket" : "loot box"
        // A clue can complete on a sitting that earned no whole XP; "0 XP
        // earned" would be the unclear copy the design warns against.
        let xp = EnglishWorkoutOutcomeContentV1.grouped(arguments.wholeXP)
        let inside = EnglishWorkoutOutcomeContentV2.activityPart(of: arguments)
        let body = arguments.wholeXP > 0
            ? "\(xp) XP earned from \(arguments.workoutTitle)\(inside). A \(container) is waiting."
            : "A \(container) from \(arguments.workoutTitle) is waiting."
        return WorkoutOutcomeContent(
            title: clueCasket ? "Clue scroll complete" : "Loot found",
            body: body,
            iconToken: .adventureLog,
            actionIdentifier: .openLoot,
            actionTitle: clueCasket ? "Open casket" : "Open loot"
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
                title: "Scored",
                body: "+\(xp) XP from \(arguments.workoutTitle).",
                iconToken: .adventureLog,
                actionIdentifier: .viewWorkout,
                actionTitle: "View the log"
            )
        case .zeroXP:
            return WorkoutOutcomeContent(
                title: "Checked",
                body: "No XP was awarded for \(arguments.workoutTitle). Open the log to see why.",
                iconToken: .adventureLog,
                actionIdentifier: .viewWorkout,
                actionTitle: "View the log"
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

    fileprivate static func grouped(_ value: Int) -> String {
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
