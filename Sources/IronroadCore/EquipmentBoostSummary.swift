import Foundation

/// One row per actual equipped effect: restrictions are never lost by reducing
/// unlike exercise tags to a single percentage for the skill.
public enum EquipmentBoostSummary {
    public struct Row: Sendable, Equatable {
        /// Nil for a boost to every lifting skill.
        public let skill: Skill?
        public let text: String
    }

    public static func rows(equippedItems: [EquipmentItemDefinition], liftingXPMultiplier: Double? = nil) -> [Row] {
        let items = equippedItems.flatMap { item in
            item.xpBoosts.map { boost in
                let percentage = XPFormat.whole((boost.multiplier - 1) * 100)
                let restriction = boost.exerciseTag.replacingOccurrences(of: "_", with: " ")
                return Row(skill: boost.skill, text: "\(boost.skill.displayName) +\(percentage)% on \(restriction) lifts")
            }
        }
        guard let liftingXPMultiplier, liftingXPMultiplier > 1 else { return items }
        return [Row(skill: nil, text: OutfitCopy.worn(liftingXPMultiplier))] + items
    }

    /// What a piece of kit does and asks for, one line each.
    /// `liftingXPMultiplier` is nil where outfits do not count.
    public static func facts(_ item: ItemDefinition, liftingXPMultiplier: Double?) -> [String] {
        var facts: [String] = []
        if let liftingXPMultiplier { facts.append(OutfitCopy.piece(liftingXPMultiplier)) }
        if item.defence > 0 { facts.append("+\(item.defence) defence") }
        for move in item.moves { facts.append("\(move.name): \(move.power) power") }
        if let requirement = item.requirement, requirement.level > 1 {
            facts.append("Requires \(requirement.skill?.displayName ?? "any lifting skill at") level \(requirement.level) to equip")
        }
        if let slot = item.slot { facts.append("\(slot.rawValue.capitalized) slot") }
        return facts
    }
}
