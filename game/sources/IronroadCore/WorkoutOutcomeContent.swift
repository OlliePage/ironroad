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
    /// The best each risen skill had been, for one that no award tells of.
    public let bests: [LevelUpSubject: Int]
    public let reward: WorkoutOutcomeReward?
    /// The part of `wholeXP` that `activities` earned, when the workout's sets earned some
    /// as well. Nil when one or the other earned all of it.
    public let wholeActivityXP: Int?
    /// For `.zeroXP`, those that Apple Health had sent before the workout.
    public let activities: [ActivityType]

    public init(
        workoutTitle: String,
        wholeXP: Int,
        skillAwards: [WorkoutOutcomeSkillAward],
        levelChanges: [WorkoutOutcomeSkillProgression]? = nil,
        bests: [LevelUpSubject: Int] = [:],
        reward: WorkoutOutcomeReward? = nil,
        wholeActivityXP: Int? = nil,
        activities: [ActivityType] = []
    ) {
        self.workoutTitle = workoutTitle
        self.wholeXP = wholeXP
        self.skillAwards = skillAwards
        self.bests = bests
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
    /// Filled only when the workout holds nothing but what Apple Health had sent before it.
    /// Each was paid and announced then, and has a line of its own in the Log.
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

        let levelFalls = facts.progression?.levelFalls ?? []

        let selected: (key: WorkoutOutcomeContentKey, push: Bool)
        if !levelChanges.isEmpty, preferences.levelUps {
            selected = (defaultLevelKey, true)
        } else if !levelFalls.isEmpty, facts.reward == nil, preferences.levelUps {
            selected = (totalXP > 0 ? .summary : .zeroXP, true)   // a level lost is told where one gained is
        } else if facts.reward != nil, preferences.lootReady {
            selected = (.sealedReward, true)
        } else if totalXP > 0, preferences.workoutSummaries {
            selected = (.summary, true)
        } else if totalXP == 0, preferences.zeroXPDiagnostics {
            selected = (.zeroXP, facts.sentBefore.isEmpty)   // what came before has had its alert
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
            bests: facts.progression?.bests ?? [:],
            reward: facts.reward,
            wholeActivityXP: bothEarned ? whole(facts.activityXP) : nil,
            activities: totalXP > 0 ? facts.activities : facts.sentBefore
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

        // Only a level-up notice tells a gain by itself. Any other tells it after the loss beside it.
        let risen = category == .levelUp || levelFalls.isEmpty ? "" : levelsRisen(facts.progression)
        let title = switch category {
        case .workoutSummary where !levelFalls.isEmpty: mixedTitle(facts.progression, lossFirst: true) ?? fallenTitle(levelFalls)
        case .levelUp: mixedTitle(facts.progression) ?? rendered.title
        default: rendered.title
        }
        let presentation = WorkoutOutcomePresentationPayload(
            contentVersion: content.contentVersion,
            category: category,
            categoryIdentifier: categoryIdentifier,
            title: title,
            body: rendered.body + levelsLost(levelFalls) + risen + kineticsPart(of: facts, bothEarned: bothEarned),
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

    /// "Level lost" or "3 levels lost", where a gain says "Level up!".
    private static func fallenTitle(_ falls: [WorkoutOutcomeSkillProgression]) -> String {
        let count = falls.reduce(0) { $0 - $1.levelChange }
        return count == 1 ? "Level lost" : "\(count) levels lost"
    }

    /// The title where the same result raised a level and lost one: it congratulates nobody. Power counts
    /// as a rise, since it has a notice of its own. Nil where the result did not do both. The loss comes
    /// first where the player has switched level-up notices off.
    public static func mixedTitle(_ progression: WorkoutOutcomeProgressionSnapshot?, lossFirst: Bool = false) -> String? {
        guard let progression, !progression.levelIncreases.isEmpty, !progression.levelFalls.isEmpty else { return nil }
        let rose = progression.levelIncreases.count + (progression.fitnessLevelIncrease == nil ? 0 : 1)
        if rose == 1, progression.levelFalls.count == 1 { return lossFirst ? "One down, one up" : "One up, one down" }
        return lossFirst ? "Levels down and up" : "Levels up and down"
    }

    /// " Chest fell from level 4 to 3." The two that fell furthest are named and the rest
    /// counted, as for a gain. Nothing where none fell.
    public static func levelsLost(_ falls: [WorkoutOutcomeSkillProgression]) -> String {
        sentences(falls, moved: "fell")
    }

    /// " Back rose from level 3 to 4." The same for the gains, with Power's after them.
    static func levelsRisen(_ progression: WorkoutOutcomeProgressionSnapshot?) -> String {
        guard let progression else { return "" }
        let power = progression.fitnessLevelIncrease.map { " \(LevelUpSubject.fitness.displayName) rose from level \($0.before) to \($0.after)." }
        return sentences(progression.levelIncreases, moved: "rose") + (power ?? "")
    }

    /// Whether `words` open as `levelsLost` does.
    static func isLevelsLost(_ words: Substring) -> Bool {
        Skill.allCases.contains { words.hasPrefix(" \($0.displayName) fell from level ") }
    }

    private static func sentences(_ changes: [WorkoutOutcomeSkillProgression], moved: String) -> String {
        guard !changes.isEmpty else { return "" }
        let furthest = changes.enumerated().sorted {
            (-abs($0.element.levelChange), $0.offset) < (-abs($1.element.levelChange), $1.offset)
        }.map(\.element)
        var words = furthest.prefix(2).map { "\($0.skill.displayName) \(moved) from level \($0.levelBefore) to \($0.levelAfter)" }
        if furthest.count > 2 { words.append("\(furthest.count - 2) more \(moved)") }
        return " " + words.joined(separator: ". ") + "."
    }

    /// " Forged 21 Kinetics (7 from Rowing)." The iPhone's forge shows only what the sets
    /// forged, so what came from a run, ride or row beside them is named.
    private static func kineticsPart(of facts: WorkoutOutcomePresentationFacts, bothEarned: Bool) -> String {
        guard let own = facts.forged, own + facts.activityForged > 0 else { return "" }
        let part = bothEarned && facts.activityForged > 0
            ? " (\(facts.activityForged) from \(EnglishWorkoutOutcomeContentV2.names(of: facts.activities)))" : ""
        return " Forged \(own + facts.activityForged) Kinetics\(part)."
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
            let earned = arguments.wholeXP > 0 ? " \(xp) XP earned from \(arguments.workoutTitle)\(inside)." : ""
            return WorkoutOutcomeContent(title: "Level up!",
                body: "\(change.skill.displayName) is now level \(change.levelAfter)." + earned,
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
            if arguments.wholeXP > 0 { facts.append("\(xp) XP earned\(inside)") }
            return WorkoutOutcomeContent(title: "\(ranked.reduce(0) { $0 + $1.levelChange }) levels gained!",
                body: facts.joined(separator: " · ") + ".",
                iconToken: .skill(ranked[0].skill), actionIdentifier: .viewLevels, actionTitle: "View levels")
        case .summary:
            return WorkoutOutcomeContent(title: "Scored",
                body: "\(xp) XP earned from \(arguments.workoutTitle)\(inside). Current stats updated.",
                iconToken: .adventureLog, actionIdentifier: .viewWorkout, actionTitle: "View the log")
        case .zeroXP where !arguments.activities.isEmpty:
            let names = Self.names(of: arguments.activities).lowercased()
            return WorkoutOutcomeContent(title: "Checked",
                body: "Apple Health had already sent the \(names) in \(arguments.workoutTitle), so nothing is counted twice.",
                iconToken: .adventureLog, actionIdentifier: .viewWorkout, actionTitle: "View the log")
        default:
            return try EnglishWorkoutOutcomeContentV1().content(for: key, arguments: arguments)
        }
    }

    /// " (743 from Rowing)", or nothing when the workout's sets or its activities earned it all.
    static func activityPart(of arguments: WorkoutOutcomeContentArguments) -> String {
        guard let xp = arguments.wholeActivityXP, !arguments.activities.isEmpty else { return "" }
        return " (\(EnglishWorkoutOutcomeContentV1.grouped(xp)) from \(names(of: arguments.activities)))"
    }

    /// "Rowing", "Rowing and Running", or "4 activities" when there are too many kinds to name.
    static func names(of activities: [ActivityType]) -> String {
        var titles: [String] = []
        for title in activities.map(ActivityDisplayCopy.title) where !titles.contains(title) { titles.append(title) }
        return titles.count > 2 ? "\(activities.count) activities" : titles.joined(separator: " and ")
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
            return try regained(key, arguments) ?? EnglishWorkoutOutcomeContentV2().content(for: key, arguments: arguments)
        }
        guard case .sealed(_, let clueCasket)? = arguments.reward else {
            throw WorkoutOutcomeContentError.invalidFacts
        }
        let container = clueCasket ? SealedRewardWords.clueCasket : SealedRewardWords.lootBox
        // A clue can complete on a sitting that earned no whole XP; "0 XP
        // earned" would be the unclear copy the design warns against.
        let xp = EnglishWorkoutOutcomeContentV1.grouped(arguments.wholeXP)
        let inside = EnglishWorkoutOutcomeContentV2.activityPart(of: arguments)
        let body = arguments.wholeXP > 0
            ? "\(xp) XP earned from \(arguments.workoutTitle)\(inside)." + SealedRewardWords.waits(container)
            : SealedRewardWords.waits(container, from: arguments.workoutTitle)
        return WorkoutOutcomeContent(
            title: clueCasket ? "Clue scroll complete" : "Loot found",
            body: body,
            iconToken: .adventureLog,
            actionIdentifier: .openLoot,
            actionTitle: clueCasket ? "Open casket" : "Open loot"
        )
    }

    /// Levels that were held before and lost. "Level up!" and "gained" are
    /// only for new ones. Nil where there is none.
    private func regained(_ key: WorkoutOutcomeContentKey, _ arguments: WorkoutOutcomeContentArguments) throws -> WorkoutOutcomeContent? {
        guard key == .singleLevel || key == .multiLevel else { return nil }
        let new = try EnglishWorkoutOutcomeContentV2().content(for: key, arguments: arguments)
        func levels(_ count: Int) -> String { count == 1 ? "1 level" : "\(count) levels" }
        func bestLevel(of skill: Skill) -> Int? {
            arguments.skillAwards.first { $0.skill == skill }?.bestLevelBefore ?? arguments.bests[.skill(skill)]
        }
        let title: String, body: String
        if key == .singleLevel {
            guard let change = arguments.levelChanges.first, let best = bestLevel(of: change.skill), change.levelAfter <= best else { return nil }
            let xp = EnglishWorkoutOutcomeContentV1.grouped(arguments.wholeXP), inside = EnglishWorkoutOutcomeContentV2.activityPart(of: arguments)
            title = "Back to level \(change.levelAfter)"
            body = "\(change.skill.displayName) is back to level \(change.levelAfter)" + (best > change.levelAfter ? ". Its best is \(best)." : ", its best.")
                + (arguments.wholeXP > 0 ? " \(xp) XP earned from \(arguments.workoutTitle)\(inside)." : "")
        } else {
            let back = arguments.levelChanges.reduce(0) { count, change in
                count + max(0, min(change.levelAfter, bestLevel(of: change.skill) ?? change.levelBefore) - change.levelBefore)
            }
            guard back > 0 else { return nil }
            let gained = arguments.levelChanges.reduce(0) { $0 + $1.levelChange } - back
            title = gained > 0 ? "\(levels(gained)) gained, \(back) won back" : "\(levels(back)) won back"
            body = new.body
        }
        return WorkoutOutcomeContent(title: title, body: body, iconToken: new.iconToken, actionIdentifier: new.actionIdentifier, actionTitle: new.actionTitle)
    }
}

/// How a result speaks of its box: as it is stored, while the box is sealed,
/// once it has been opened, and while nobody can tell which of the two it is.
enum SealedRewardWords {
    static let lootBox = "loot box", clueCasket = "clue casket"
    static let openedAction = "View inventory"

    /// After the sentence about the XP.
    static func waits(_ container: String) -> String { " A \(container) is waiting." }
    /// Alone, when the workout earned no XP.
    static func waits(_ container: String, from workoutTitle: String) -> String { "A \(container) from \(workoutTitle) is waiting." }

    /// `body` with its box open, or nil if it does not speak of one that waits.
    static func opened(_ body: String) -> String? {
        rewritten(body, after: { " Its \($0) is open." }, alone: { "The \($0) from \($1) is open." })
    }

    /// `body` without a word on whether its box is open, or nil as above.
    static func unknown(_ body: String) -> String? {
        rewritten(body, after: { _ in "" }, alone: { "\($1) brought a \($0)." })
    }

    /// Only the levels it lost and what it forged come after the box. A workout's
    /// title may say the same words, and has more after it.
    private static func rewritten(_ body: String, after: (_ container: String) -> String,
                                  alone: (_ container: String, _ workoutTitle: Substring) -> String) -> String? {
        func last(_ words: String) -> Range<String.Index>? {
            body.range(of: words, options: .backwards).flatMap { place in
                let rest = body[place.upperBound...]
                return rest.isEmpty || rest.hasPrefix(" Forged ") || WorkoutOutcomePresenter.isLevelsLost(rest) ? place : nil
            }
        }
        for container in [lootBox, clueCasket] {
            if let place = last(waits(container)) { return body.replacingCharacters(in: place, with: after(container)) }
            let start = "A \(container) from "
            if body.hasPrefix(start), let place = last(" is waiting.") {
                return alone(container, body[..<place.lowerBound].dropFirst(start.count)) + body[place.upperBound...]
            }
        }
        return nil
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
                body: "+\(xp) XP from \(arguments.workoutTitle)." + SealedRewardWords.waits(SealedRewardWords.lootBox),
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
