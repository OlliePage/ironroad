import Foundation

/// One row per actual equipped effect: restrictions are never lost by reducing
/// unlike exercise tags to a single percentage for the skill.
public enum EquipmentBoostSummary {
    public struct Row: Sendable, Equatable {
        public let skill: Skill
        public let text: String
    }

    public static func rows(equippedItems: [EquipmentItemDefinition]) -> [Row] {
        equippedItems.flatMap { item in
            item.xpBoosts.map { boost in
                let percentage = XPFormat.whole((boost.multiplier - 1) * 100)
                let restriction = boost.exerciseTag.replacingOccurrences(of: "_", with: " ")
                return Row(skill: boost.skill, text: "\(boost.skill.displayName) +\(percentage)% on \(restriction) lifts")
            }
        }
    }
}
