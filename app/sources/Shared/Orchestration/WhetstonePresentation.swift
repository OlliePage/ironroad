import Foundation
import IronroadCore

/// Choosing what a Whetstone sharpens, and the lines that say what it has done
/// (`it-charged-items`). The words for using one are `Whetstone`'s.
public enum WhetstonePresentation {
    public struct SkillOption: Sendable, Equatable, Identifiable {
        public let skill: Skill
        /// Nil when the phone has no level for the skill yet.
        public let level: Int?
        /// The XP a stone used now would add. Nil when it cannot be used here.
        public let charge: Int?
        public let detail: String

        public var id: Skill { skill }
        public var isAvailable: Bool { charge != nil }
    }

    public static let pickSkill = "Choose a skill"
    public static let working = "Sharpening…"
    public static let unconfirmed = "Couldn't reach the server. Trying again is safe: the same Whetstone is never used twice."
    public static let writeKey = ConnectionCopy.needsFullAccess(to: "use a Whetstone")
    public static let staticCopy = [pickSkill, working, unconfirmed, writeKey]

    /// Every skill in the fixed grid order, with what a stone would add to it now.
    public static func options(totalXPBySkill: [Skill: Double], atWork: [WhetstoneAtWork]) -> [SkillOption] {
        Skill.gridOrder.map { skill in
            guard let total = totalXPBySkill[skill] else {
                return SkillOption(skill: skill, level: nil, charge: nil, detail: "Level not loaded")
            }
            let level = LevelCurve.level(forXP: Int(total))
            if let stone = atWork.first(where: { $0.skill == skill }) {
                return SkillOption(skill: skill, level: level, charge: nil, detail: Whetstone.leftMessage(stone.left))
            }
            guard let charge = Whetstone.charge(atTotalXP: total) else {
                return SkillOption(skill: skill, level: level, charge: nil, detail: "Mastered")
            }
            return SkillOption(skill: skill, level: level, charge: charge, detail: "+\(XPFormat.whole(Double(charge))) XP")
        }
    }

    public static func button(for skill: Skill?) -> String {
        skill.map { "\(Whetstone.verb) on \($0.displayName)" } ?? pickSkill
    }

    public struct PaidLine: Sendable, Equatable, Identifiable {
        public let skill: Skill
        /// Named apart from every other `figure`, which has no comma to draw.
        public let paidXP: String
        public var id: Skill { skill }
    }

    /// What the stones paid for one workout, in the grid's order.
    public static func paid(for workoutID: String, in payments: [WhetstonePayment]) -> [PaidLine] {
        let own = payments.filter { $0.workoutID == workoutID }
        return Skill.gridOrder.compactMap { skill in
            let xp = own.filter { $0.skill == skill }.reduce(0) { $0 + $1.xp }
            return xp > 0 ? PaidLine(skill: skill, paidXP: "+\(XPFormat.whole(xp)) XP") : nil
        }
    }
}
