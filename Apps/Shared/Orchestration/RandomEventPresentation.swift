import Foundation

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

/// All static player-facing encounter copy, including accessible status labels.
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
    public static let all = [visitor, arrival, greeting, checking, verified, recorded, bag,
        quiet, quietDetail, "Continue", "Skip", "Return", "Open casket", "Best outing",
        "Guaranteed reward", "Possible keepsake", "Keepsake collected", "COMPLETE",
        "A promise kept", "Your reward awaits.", "A rare keepsake", "Cosmetic",
        "The road is yours.", "Until our paths cross again.", "There is nothing to hurry.",
        "Roadwarden's Boots", "Lesser lamp", "Standard lamp", "Greater lamp", "Radiant lamp",
        "Endurance", "No visit time limit", "Less than a day remaining", "Challenge in progress"]
}

/// An encounter is a temporary destination. A new visit never takes over an
/// achievements page; only an explicit selection or accepted challenge opens it.
public struct ChallengesPresentation: Equatable, Sendable {
    public enum Section: Hashable, Sendable { case achievements, visitor }
    public private(set) var visitorID: Int64?
    public private(set) var selectedSection: Section = .achievements

    public init() {}
    public var hasVisitor: Bool { visitorID != nil }
    public var showsVisitor: Bool { hasVisitor && selectedSection == .visitor }

    public mutating func updateVisitor(_ id: Int64?) {
        guard visitorID != id else { return }
        visitorID = id
        selectedSection = .achievements
    }

    public mutating func select(_ section: Section) {
        selectedSection = section == .visitor && !hasVisitor ? .achievements : section
    }
}
