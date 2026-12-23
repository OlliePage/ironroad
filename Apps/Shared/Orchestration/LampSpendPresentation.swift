import Foundation
import IronroadCore

/// What the phone shows while rubbing lamps: which skills can take them and
/// what each would gain, how many can be rubbed, and the confirmation and
/// result copy. Pure, so the arithmetic the player confirms is the Core rule
/// the server applies (`LampSpend`), tested without SwiftUI.
public enum LampSpendPresentation {
    public struct SkillOption: Sendable, Equatable, Identifiable {
        public let skill: Skill
        /// Nil when the phone has no level for the skill yet.
        public let level: Int?
        /// What the chosen lamps would pay this skill, or nil when they
        /// cannot all be rubbed on it.
        public let preview: LampSpend.Outcome?
        /// How many of the chosen lamps it can take.
        public let usable: Int
        public let detail: String

        public var id: Skill { skill }
        public var isAvailable: Bool { preview != nil }
        /// Whether it can take any of the chosen lamps, if not all.
        public var takesSome: Bool { usable > 0 }
    }

    /// The player-facing copy that does not depend on numbers, for the
    /// no-instruction check.
    public static let menuVerb = "Rub"
    public static let pickSkill = "Choose a skill"
    public static let lampsLabel = "Lamps"
    public static let working = "Rubbing…"
    public static let levelsLoading = "Checking your current levels…"
    public static let levelsUnavailable = "Couldn't read your current levels, so nothing can be rubbed yet. Check the connection and try again."
    public static let retryLevels = "Try again"
    public static let failureNotApplied = "Nothing was rubbed: your inventory or the skill has changed. Check them and choose again."
    public static let failureUnreachable = "Couldn't reach the server. Trying again is safe: the same lamps are never rubbed twice."
    public static let failureWriteKey = ConnectionCopy.needsFullAccess(to: "rub lamps")
    public static let failureOther = "The server couldn't rub the lamps. Trying again is safe: the same lamps are never rubbed twice."
    public static let staticCopy = [menuVerb, pickSkill, lampsLabel, working, levelsLoading, levelsUnavailable,
                                    retryLevels, failureNotApplied,
                                    failureUnreachable, failureWriteKey, failureOther]

    /// Every skill, in the fixed grid order, with what `quantity` lamps of
    /// `grade` would pay it now.
    public static func options(
        grade: LampGrade, quantity: Int, totalXPBySkill: [Skill: Double], rules: LampRules = .default
    ) -> [SkillOption] {
        Skill.allCases.map { skill in
            guard let total = totalXPBySkill[skill] else {
                return SkillOption(skill: skill, level: nil, preview: nil, usable: 0, detail: "Level not loaded")
            }
            let level = LampSpend.level(forTotalXP: total)
            switch LampSpend.spend(grade: grade, quantity: quantity, atTotalXP: total, rules: rules) {
            case .success(let outcome):
                let levels = outcome.levelAfter > outcome.levelBefore
                    ? "Level \(outcome.levelBefore) → \(outcome.levelAfter)" : "Level \(outcome.levelBefore)"
                return SkillOption(skill: skill, level: level, preview: outcome, usable: quantity,
                                   detail: "\(levels) · +\(XPFormat.whole(outcome.xp)) XP")
            case .failure:
                let usable = LampSpend.maximumUsable(grade: grade, atTotalXP: total, limit: quantity, rules: rules)
                let detail = usable == 0
                    ? "Level \(level) · already at the maximum"
                    : "Level \(level) · only \(usable) can be rubbed here"
                return SkillOption(skill: skill, level: level, preview: nil, usable: usable, detail: detail)
            }
        }
    }

    /// One up to the lamps held, within the per-request bound; nil when none
    /// are held.
    public static func quantityRange(held: Int) -> ClosedRange<Int>? {
        guard held >= 1 else { return nil }
        return 1...min(held, LampSpendConstants.maximumQuantity)
    }

    public static func lampName(_ grade: LampGrade) -> String {
        ItemCatalog.item(grade.itemID)?.name ?? grade.itemID.rawValue
    }

    public static func confirmationTitle(grade: LampGrade, quantity: Int, skill: Skill) -> String {
        quantity == 1
            ? "Rub the \(lampName(grade)) on \(skill.displayName)?"
            : "Rub \(quantity) \(lampName(grade))s on \(skill.displayName)?"
    }

    public static func confirmationMessage(skill: Skill, outcome: LampSpend.Outcome) -> String {
        let gain = "\(skill.displayName) gains \(XPFormat.whole(outcome.xp)) XP"
        return outcome.levelAfter > outcome.levelBefore
            ? "\(gain) and rises from level \(outcome.levelBefore) to \(outcome.levelAfter)."
            : "\(gain) and stays at level \(outcome.levelBefore)."
    }

    /// What the server actually paid, which is what the player keeps even if
    /// the skill moved between the preview and the spend. A replayed answer
    /// says so: the retry confirmed an earlier rub rather than rubbing again.
    public static func resultMessage(_ response: LampSpendResponse) -> String {
        let gained = "\(response.skill.displayName) gained \(XPFormat.whole(response.xp)) XP"
        let message = response.levelAfter > response.levelBefore
            ? "\(gained) and reached level \(response.levelAfter)."
            : "\(gained). Still level \(response.levelAfter)."
        return response.duplicate ? "Your earlier rub had landed. \(message)" : message
    }

    /// Previews are shown only from a skills read that started after
    /// `neededSince` (the sheet opening, or the last spend): the grid can be
    /// holding a days-old cached read, and a preview is a promise.
    public static func levelsAreLive(lastReadStartedAt: Date?, neededSince: Date) -> Bool {
        guard let lastReadStartedAt else { return false }
        return lastReadStartedAt >= neededSince
    }
}

/// Spends sent but not yet answered, by choice. A spend whose answer was
/// lost may still have landed, so a retry of the same choice (even after the
/// sheet was closed and reopened) must go out under the same request id: the
/// server then replays the first spend instead of rubbing more lamps. Any
/// answer from the server settles the choice, and the next rub of it is a
/// new spend.
public struct LampSpendPendingRequests: Sendable, Equatable {
    public struct Choice: Hashable, Sendable {
        public let grade: LampGrade
        public let skill: Skill
        public let quantity: Int
    }

    private var byChoice: [Choice: LampSpendRequest] = [:]

    public init() {}

    /// The request to send: the unanswered one for this choice if there is
    /// one, otherwise a fresh id, held until `settle`.
    public mutating func request(
        grade: LampGrade, skill: Skill, quantity: Int, newRequestID: () -> String = Self.newRequestID
    ) -> LampSpendRequest {
        let choice = Choice(grade: grade, skill: skill, quantity: quantity)
        if let pending = byChoice[choice] { return pending }
        let request = LampSpendRequest(
            requestID: newRequestID(), itemID: grade.itemID.rawValue, skill: skill, quantity: quantity
        )
        byChoice[choice] = request
        return request
    }

    /// The server answered this request, whether it paid, replayed or
    /// refused it.
    public mutating func settle(_ request: LampSpendRequest) {
        byChoice = byChoice.filter { $0.value.requestID != request.requestID }
    }

    public func isPending(grade: LampGrade, skill: Skill, quantity: Int) -> Bool {
        byChoice[Choice(grade: grade, skill: skill, quantity: quantity)] != nil
    }

    public static func newRequestID() -> String {
        LampSpendConstants.requestIDPrefix + UUID().uuidString.lowercased()
    }
}
