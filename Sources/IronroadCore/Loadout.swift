import Foundation

/// A weapon and worn armour. `best` is what the property test wears and
/// what a compendium card can recommend: the strongest gear the level allows.
public struct Loadout: Sendable, Equatable {
    public let weapon: ItemID?
    public let worn: [WornSlot: ItemID]

    public init(weapon: ItemID?, worn: [WornSlot: ItemID]) {
        self.weapon = weapon
        self.worn = worn
    }

    public var armourDefence: Int {
        worn.values.compactMap { ItemCatalog.item($0)?.defence }.reduce(0, +)
    }

    public static func best(
        levelsBySkill: [Skill: Int],
        against species: Species,
        rules: CombatRules = .default
    ) -> Loadout {
        let equippable = ItemCatalog.all.filter { ItemCatalog.canEquip($0, levelsBySkill: levelsBySkill) }

        var weapon: ItemID?
        var weaponScore = -1
        for item in equippable where item.kind == .weapon {
            let score = item.moves.map { move -> Int in
                let effectiveness = TypeChart.effectiveness(
                    of: move.type, weakness: species.weakness, resistances: Set(species.resistances)
                )
                return move.power * TypeChart.multiplierPercent(effectiveness, rules: rules)
            }.max() ?? 0
            if score > weaponScore {
                weapon = item.id
                weaponScore = score
            }
        }

        var worn: [WornSlot: ItemID] = [:]
        var defenceBySlot: [WornSlot: Int] = [:]
        for item in equippable where item.kind == .armour {
            guard let slot = item.slot else { continue }
            if item.defence > (defenceBySlot[slot] ?? -1) {
                worn[slot] = item.id
                defenceBySlot[slot] = item.defence
            }
        }
        return Loadout(weapon: weapon, worn: worn)
    }
}
