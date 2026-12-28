import Foundation
import IronroadCore

/// Presentation receipts never change proof, rewards or the visitor's lifetime.
public enum RandomEventPresentationStage: String, Codable, Sendable, CaseIterable {
    case arrival, challenge, board, stamp, casket, opening, lamp, cosmetic, farewell, finished

    public func next(verified: Bool, hasCosmetic: Bool) -> Self {
        switch self {
        case .arrival: return .challenge
        case .challenge: return .board
        case .finished: return .finished
        default:
            guard verified else { return .board }
            switch self {
            case .board: return .stamp
            case .stamp: return .casket
            case .casket: return .opening
            case .opening: return .lamp
            case .lamp: return hasCosmetic ? .cosmetic : .farewell
            case .cosmetic: return .farewell
            case .farewell: return .finished
            default: return .board
            }
        }
    }
}

public enum RandomEventPresentationPolicy {
    /// These read-only top-level panels have no editable or destructive flows.
    /// Details, system sheets, the keyboard and other overlays are an additional gate.
    public static func mayArrive(isActive: Bool, hasBlockingPresentation: Bool,
                                 destination: ShellDestination?) -> Bool {
        guard isActive, !hasBlockingPresentation else { return false }
        return destination == nil || [.home, .skills, .quests, .wiki, .map].contains(destination!)
    }
}

public struct RandomEventBoardProgress: Sendable {
    public let bestMetres: Int
    public let targetMetres: Int
    public init(bestMetres: Int, targetMetres: Int) {
        self.bestMetres = max(0, bestMetres)
        self.targetMetres = max(0, targetMetres)
    }
    public var fraction: Double {
        guard targetMetres > 0 else { return 0 }
        return min(1, Double(bestMetres) / Double(targetMetres))
    }
    public var bestKilometres: String { Self.kilometres(bestMetres) }
    public var targetKilometres: String { Self.kilometres(targetMetres) }
    private static func kilometres(_ metres: Int) -> String {
        (Double(metres) / 1_000).formatted(.number.precision(.fractionLength(0...1)))
    }
}

/// Static player-facing encounter copy scanned with the visitor vocabulary.
public enum RandomEventPresentationCopy {
    public static let visitor = "The Roadwarden"
    public static let arrival = "A visitor has arrived"
    public static let greeting = "You've travelled far. Fancy going further?"
    public static let checking = "Checking progress"
    public static let verified = "Challenge verified"
    public static let recorded = "Progress recorded"
    public static let bag = "Added to your inventory"
    public static let quiet = "The road is quiet."
    public static let quietDetail = "Travellers appear when they have business with you."
    public static let progressUnknown = "Progress not yet recorded"
    public static let visitorsTab = "Visitors"
    public static let leavesToday = "Leaves in less than a day"
    public static let nothingToHurry = "There is nothing to hurry."
    public static let bestOuting = "Best outing"
    public static let guaranteedReward = "Guaranteed reward"
    public static let possibleKeepsake = "Possible keepsake"
    public static let keepsakeCollected = "Keepsake collected"
    public static let complete = "COMPLETE"
    public static let noTimeLimit = "No visit time limit"
    public static let boardOnPhone = "Rewards are opened on your iPhone."
    public static let askingWhoIsHere = "Looking down the road…"
    public static let unavailable = "The road can't be seen just now."
    public static func leaves(days: Int) -> String { "Leaves in \(days) \(days == 1 ? "day" : "days")" }
    public static func remaining(until departure: Date?, at now: Date) -> String {
        guard let departure else { return noTimeLimit }
        let days = max(0, Int(ceil(departure.timeIntervalSince(now) / 86_400)))
        return days < 1 ? leavesToday : leaves(days: days)
    }
    public static func lamp(_ grade: RandomEventLampGrade) -> String {
        switch grade {
        case .lesser: "Lesser lamp"
        case .standard: "Standard lamp"
        case .greater: "Greater lamp"
        case .radiant: "Radiant lamp"
        }
    }
    public static let all = [noTimeLimit, boardOnPhone, askingWhoIsHere, unavailable, progressUnknown, visitorsTab, leavesToday, leaves(days: 1), leaves(days: 3), visitor, arrival, greeting, checking, verified, recorded, bag,
        quiet, quietDetail, "Continue", "Skip", "Return", "Open casket", bestOuting,
        guaranteedReward, possibleKeepsake, keepsakeCollected, complete,
        "A promise kept", "Your reward awaits.", "A rare keepsake", "Cosmetic",
        "The road is yours.", "Until our paths cross again.", nothingToHurry,
        "Roadwarden's Boots", "Lesser lamp", "Standard lamp", "Greater lamp", "Radiant lamp",
        "Strength", "Core", "Prayer", "Conditioning", "Flexibility", "Keepsake",
        "1 / 3 efforts", "40 / 60 seconds", "12 / 20 minutes", "20 / 25 kg · 5 times",
        "Endurance", "Less than a day remaining", "Challenge in progress"]
}

/// The board remains between visits. A new visit never takes over an
/// achievements page; only an explicit selection or accepted challenge opens it.
/// One that comes while the bare board is open is shown there.
public struct ChallengesPresentation: Equatable, Sendable {
    public enum Section: Hashable, Sendable { case achievements, visitor }
    public private(set) var visitorID: Int64?
    public private(set) var selectedSection: Section = .achievements

    public init() {}
    public var hasVisitor: Bool { visitorID != nil }
    public var showsVisitor: Bool { selectedSection == .visitor }

    public mutating func updateVisitor(_ id: Int64?) {
        guard visitorID != id else { return }
        let isReplacement = visitorID != nil && id != nil
        visitorID = id
        if isReplacement { selectedSection = .achievements }
    }

    public mutating func select(_ section: Section) {
        selectedSection = section
    }
}


/// Server and Health evidence keep their original units. Only the bar is capped;
/// a missing server field never masquerades as a measured zero.
public struct RandomEventChallengeProgress: Sendable {
    public let templateID: RandomEventTemplateID
    public let progress: Int?
    public let target: Int
    public let repetitions: Int
    public init(templateID: RandomEventTemplateID, progress: Int?, target: Int, repetitions: Int = 0) {
        self.templateID = templateID
        self.progress = progress.map { max(0, $0) }
        self.target = max(0, target)
        self.repetitions = max(0, repetitions)
    }
    public var fraction: Double {
        guard let progress, target > 0 else { return 0 }
        return min(1, Double(progress) / Double(target))
    }
    public var label: String {
        guard let progress else { return RandomEventPresentationCopy.progressUnknown }
        switch templateID {
        case .distanceOuting, .pacedDistance:
            return "\(RandomEventCopy.kilometres(metres: progress)) / \(RandomEventCopy.kilometres(metres: target)) km"
        case .mindfulSitting, .conditioningOuting, .flexibilityOuting:
            return "\(progress) / \(target) minutes"
        case .effortsOnSkill, .effortsAcrossGroup:
            return "\(progress) / \(target) efforts"
        case .coreHold:
            return "\(progress) / \(target) seconds"
        case .strengthGoal:
            return "\(RandomEventCopy.kilograms(deciKilograms: progress)) / \(RandomEventCopy.kilograms(deciKilograms: target)) kg · \(repetitions) times"
        }
    }
}

/// Who is here and what they ask, in the few lines a Watch has room for.
public struct RandomEventVisitSummary: Equatable, Sendable {
    public let visitorID: RandomEventVisitorID
    public let name: String
    public let arrivalLine: String
    public let challenge: String
    /// Nothing until the server has an attempt to show; an outing is measured on the iPhone.
    public let progress: String?
    public let fraction: Double
    public let remaining: String
    public let lamp: String
    /// The keepsake, until the player has it.
    public let keepsake: String?

    /// Nothing when nobody is here, or when the visit's time is up.
    public init?(_ payload: RandomEventsPayload, at now: Date) {
        guard let event = payload.active, event.completedAt == nil, !event.hasDeparted(at: now) else { return nil }
        let visitor = RandomEventVisitors.visitor(for: event.visitorID)
        let attempt = RandomEventChallengeProgress(templateID: event.templateID, progress: event.progress,
            target: event.params.target, repetitions: event.params.reps)
        visitorID = event.visitorID
        name = visitor.name
        arrivalLine = visitor.arrivalLine
        challenge = event.conditionText
        progress = event.progress == nil ? nil : attempt.label
        fraction = attempt.fraction
        remaining = RandomEventPresentationCopy.remaining(until: event.departsAt, at: now)
        lamp = RandomEventPresentationCopy.lamp(event.lampGrade)
        keepsake = event.cosmeticAlreadyOwned ? nil : ItemCatalog.item(visitor.cosmeticItemID)?.name
    }
}

/// A reinstall may hear about historical departures. Only recent visits get a
/// farewell, and remembered departures are bounded independently of rewards.
public enum RandomEventFarewellPolicy {
    private static let grace: TimeInterval = 7 * 86_400
    public static func shouldPresent(_ event: RandomEventPayload, at now: Date, seen: [String: Date]) -> Bool {
        guard event.hasDeparted(at: now), let date = event.departsAt,
              now.timeIntervalSince(date) <= grace else { return false }
        return seen[String(event.id)] == nil
    }
    public static func retained(_ seen: [String: Date], at now: Date) -> [String: Date] {
        let recent = seen.filter { (Int64($0.key) ?? 0) > 0 && $0.value <= now && now.timeIntervalSince($0.value) <= grace }
            .sorted { $0.value == $1.value ? $0.key > $1.key : $0.value > $1.value }
        return Dictionary(uniqueKeysWithValues: recent.prefix(64).map { ($0.key, $0.value) })
    }
}
