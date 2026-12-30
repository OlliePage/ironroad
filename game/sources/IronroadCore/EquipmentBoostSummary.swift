import Foundation

/// One row per actual equipped effect: restrictions are never lost by reducing
/// unlike exercise tags to a single percentage for the skill.
public enum EquipmentBoostSummary {
    public struct Row: Sendable, Equatable {
        /// Nil for a boost to several skills at once.
        public let skill: Skill?
        public let text: String
    }

    /// `skillGear` is `BagPayload.skillGear`, and `barbell` the one from
    /// `Barbells` in the hand, where the server counts it.
    public static func rows(equippedItems: [EquipmentItemDefinition], liftingXPMultiplier: Double? = nil,
                            skillGear: [SkillGearBoost]? = nil, barbell: ItemID? = nil) -> [Row] {
        var items = equippedItems.flatMap { item in
            item.xpBoosts.map { boost in
                let percentage = XPFormat.whole((boost.multiplier - 1) * 100)
                let restriction = boost.exerciseTag.replacingOccurrences(of: "_", with: " ")
                return Row(skill: boost.skill, text: "\(boost.skill.displayName) +\(percentage)% on \(restriction) lifts")
            }
        }
        if let barbell, let raises = Barbells.worn(barbell) { items.append(Row(skill: nil, text: raises)) }
        let raised = (skillGear ?? []).compactMap { boost in
            SkillGearCopy.worn(boost).map { Row(skill: Skill(rawValue: boost.skill), text: $0) }
        }
        guard let liftingXPMultiplier, liftingXPMultiplier > 1 else { return items + raised }
        return [Row(skill: nil, text: OutfitCopy.worn(liftingXPMultiplier))] + items + raised
    }

    /// What a piece of kit does and asks for, one line each.
    /// `liftingXPMultiplier` and `skillGear` are nil where gear does not count.
    public static func facts(_ item: ItemDefinition, liftingXPMultiplier: Double?, skillGear: SkillGearRules? = nil,
                             smithGear: SmithGear? = nil) -> [String] {
        var facts: [String] = []
        if let liftingXPMultiplier { facts.append(OutfitCopy.piece(liftingXPMultiplier)) }
        if let skillGear, let piece = skillGear.piece(item.id) {
            facts.append(SkillGearCopy.piece(piece))
            if let outfit = skillGear.outfit(of: item.id) { facts.append(SkillGearCopy.allFive(outfit, skillGear)) }
        }
        if skillGear != nil, let raises = Barbells.fact(item.id) { facts.append(raises) }
        if item.defence > 0 { facts.append("+\(item.defence) defence") }
        if let bonus = WornFightBonuses.fact(item.id) { facts.append(bonus) }
        for move in item.moves { facts.append("\(move.name): \(move.power) power") }
        if let level = levelFact(item) { facts.append(level) }
        if let use = GearWear.use(of: item.id), use == .fight || liftingXPMultiplier != nil
            || skillGear != nil && (skillGear?.piece(item.id) != nil || Barbells.itemIDs.contains(item.id)) {
            facts.append(GearWearCopy.lifetime(use, smithGear: SmithArmour.piece(item.id, snapshot: smithGear)))
        }
        if let slot = item.slot { facts.append("\(slot.rawValue.capitalized) slot") }
        return facts
    }

    /// What an opened chest says about a piece in it that raises XP: what it
    /// adds and the level it asks for. Nil for anything else. A chest only
    /// holds outfit pieces where outfits count, so this needs no figure from
    /// the server.
    public static func chestLine(_ itemID: ItemID) -> String? {
        let adds = OutfitLadder.live.multiplier(for: itemID).map(OutfitCopy.piece)
            ?? SkillGearRules.live.piece(itemID).map(SkillGearCopy.piece)
            ?? Barbells.fact(itemID)
        guard let item = ItemCatalog.item(itemID), let adds else { return nil }
        return "\(item.name): \(adds)." + (levelFact(item).map { " \($0)." } ?? "")
    }

    /// "Requires Back level 40 to equip", or nil where anybody can wear it.
    public static func levelFact(_ item: ItemDefinition) -> String? {
        guard let requirement = item.requirement, requirement.level > 1 else { return nil }
        return "Requires \(requirement.skill?.displayName ?? "any lifting skill at") level \(requirement.level) to equip"
    }
}
