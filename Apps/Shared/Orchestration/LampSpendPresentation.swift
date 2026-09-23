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
        public let detail: String

        public var id: Skill { skill }
        public var isAvailable: Bool { preview != nil }
    }

    /// The player-facing copy that does not depend on numbers, for the
    /// no-instruction check.
    public static let menuVerb = "Rub"
    public static let pickSkill = "Choose a skill"
    public static let lampsLabel = "Lamps"
    public static let working = "Rubbing…"
    public static let levelsLoading = "Skill levels are still loading. Nothing can be rubbed until they arrive."
    public static let failureNotApplied = "Nothing was rubbed: the bag or the skill has changed. Check them and choose again."
    public static let failureUnreachable = "Couldn't reach the server. Trying again is safe: the same lamps are never rubbed twice."
    public static let failureWriteKey = "Add the app write key in Settings to rub lamps."
    public static let failureOther = "The server couldn't rub the lamps. Trying again is safe: the same lamps are never rubbed twice."
    public static let staticCopy = [menuVerb, pickSkill, lampsLabel, working, levelsLoading, failureNotApplied,
                                    failureUnreachable, failureWriteKey, failureOther]

    /// Every skill, in the fixed grid order, with what `quantity` lamps of
    /// `grade` would pay it now.
    public static func options(
        grade: LampGrade, quantity: Int, totalXPBySkill: [Skill: Double], rules: LampRules = .default
    ) -> [SkillOption] {
        Skill.allCases.map { skill in
            guard let total = totalXPBySkill[skill] else {
                return SkillOption(skill: skill, level: nil, preview: nil, detail: "Level not loaded")
            }
            let level = LampSpend.level(forTotalXP: total)
            switch LampSpend.spend(grade: grade, quantity: quantity, atTotalXP: total, rules: rules) {
            case .success(let outcome):
                let levels = outcome.levelAfter > outcome.levelBefore
                    ? "Level \(outcome.levelBefore) → \(outcome.levelAfter)" : "Level \(outcome.levelBefore)"
                return SkillOption(skill: skill, level: level, preview: outcome,
                                   detail: "\(levels) · +\(number(outcome.xp)) XP")
            case .failure:
                let usable = LampSpend.maximumUsable(grade: grade, atTotalXP: total, limit: quantity, rules: rules)
                let detail = usable == 0
                    ? "Level \(level) · already at the maximum"
                    : "Level \(level) · only \(usable) can be rubbed here"
                return SkillOption(skill: skill, level: level, preview: nil, detail: detail)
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
        let gain = "\(skill.displayName) gains \(number(outcome.xp)) XP"
        return outcome.levelAfter > outcome.levelBefore
            ? "\(gain) and rises from level \(outcome.levelBefore) to \(outcome.levelAfter)."
            : "\(gain) and stays at level \(outcome.levelBefore)."
    }

    /// What the server actually paid, which is what the player keeps even if
    /// the skill moved between the preview and the spend.
    public static func resultMessage(_ response: LampSpendResponse) -> String {
        let gained = "\(response.skill.displayName) gained \(number(response.xp)) XP"
        return response.levelAfter > response.levelBefore
            ? "\(gained) and reached level \(response.levelAfter)."
            : "\(gained). Still level \(response.levelAfter)."
    }

    /// British grouping whatever the device's region, matching the rest of
    /// the game's copy.
    static func number(_ value: Int) -> String {
        value.formatted(.number.locale(Locale(identifier: "en_GB")))
    }
}

/// One confirmed choice and the request id it goes out under. A retry of the
/// same choice (after a lost answer, say) reuses the id, so the server
/// replays the first spend instead of rubbing the lamps again; any change
/// takes a fresh id.
public struct LampSpendDraft: Sendable, Equatable {
    public let request: LampSpendRequest

    public static func make(
        grade: LampGrade, skill: Skill, quantity: Int, previous: LampSpendDraft?,
        newRequestID: () -> String = LampSpendDraft.newRequestID
    ) -> LampSpendDraft {
        if let previous, previous.request.itemID == grade.itemID.rawValue,
           previous.request.skill == skill, previous.request.quantity == quantity {
            return previous
        }
        return LampSpendDraft(request: LampSpendRequest(
            requestID: newRequestID(), itemID: grade.itemID.rawValue, skill: skill, quantity: quantity
        ))
    }

    public static func newRequestID() -> String {
        LampSpendConstants.requestIDPrefix + UUID().uuidString.lowercased()
    }
}
