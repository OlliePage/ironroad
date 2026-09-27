import Foundation
import Testing

@testable import IronroadCore

@Suite("Fight hand")
struct FightHandTests {

    static func uniform(_ level: Int) -> [Skill: Int] {
        Dictionary(uniqueKeysWithValues: Skill.allCases.map { ($0, level) })
    }

    static func input(level: Int, weapon: ItemID? = nil, armourDefence: Int = 0, bag: [ItemStack] = []) -> FightInput {
        FightInput(
            character: CombatStatistics.project(levelsBySkill: uniform(level), weapon: weapon),
            weapon: weapon, armourDefence: armourDefence, prayersUnlocked: [], bag: bag,
            speciesID: "moor_bandit", seed: 1, rulesVersion: CombatRules.default.schemaVersion
        )
    }

    @Test("A naked character holds exactly Punch, Kick, Block and Catch Breath")
    func naked() {
        let rules = CombatRules.default
        let cards = FightHand.cards(input: Self.input(level: 30), bag: [])
        #expect(cards.map(\.name) == ["Punch", "Kick", "Block", "Catch Breath"])
        #expect(cards.map(\.id) == [.attack(0), .attack(1), .block, .catchBreath])
        #expect(cards.map(\.kind) == [.attack, .attack, .guard, .skill])
        #expect(cards.map(\.staminaCost) == [
            rules.punchStaminaCost, rules.kickStaminaCost, rules.blockStaminaCost, 0
        ])
        #expect(cards[0].damageType == .crush && cards[1].damageType == .crush)
        #expect(cards[1].effect.contains("Stagger chance."))
        #expect(!cards[0].effect.contains("Stagger"))
        #expect(cards[3].effect == "Restore \(rules.catchBreathRestore) Stamina. Ends your turn.")
        #expect(cards.allSatisfy { $0.count == nil })
    }

    @Test("A worn weapon replaces Punch and Kick with its two attacks")
    func weapon() {
        let maul = ItemCatalog.item("iron_maul")!
        let cards = FightHand.cards(input: Self.input(level: 30, weapon: "iron_maul"), bag: [])
        #expect(cards.count == 4)
        #expect(cards[0].name == maul.moves[0].name && cards[1].name == maul.moves[1].name)
        #expect(cards[0].staminaCost == maul.moves[0].staminaCost)
        #expect(cards[1].staminaCost == maul.moves[1].staminaCost)
        #expect(cards[1].effect.contains("Stagger chance."), "the maul's second move staggers")
        #expect(cards[0].effect.hasPrefix("Crush. Power \(maul.moves[0].power)."))
        #expect(cards[2].id == .block && cards[3].id == .catchBreath)
    }

    @Test("Bag stacks are cards while they are held, with their counts")
    func bag() {
        let rules = CombatRules.default
        let bag = [
            ItemStack(itemID: "stew", quantity: 3),
            ItemStack(itemID: "strength_draught", quantity: 1),
            ItemStack(itemID: "bread", quantity: 0),
            ItemStack(itemID: ItemCatalog.coins, quantity: 40)
        ]
        let cards = FightHand.cards(input: Self.input(level: 30, bag: bag), bag: bag)
        let consumables = cards.filter { $0.kind == .food || $0.kind == .potion }
        #expect(consumables.map(\.id) == [.eat("stew"), .drink("strength_draught")])
        #expect(consumables[0].count == 3 && consumables[1].count == 1)
        #expect(consumables[0].effect == "Heal 30.")
        #expect(consumables[1].effect == "Max hit +20% for \(rules.buffDurationTurns) turns.")
        #expect(consumables.allSatisfy { $0.staminaCost == rules.consumableStaminaCost })
        #expect(!cards.contains { $0.id == .eat("bread") }, "a stack at zero has no card")
        #expect(!cards.contains { $0.name == "Coins" }, "coins are not a card")
    }

    @Test("The same inputs give the same cards, and Block grows with defence and armour")
    func deterministicBlock() {
        let a = FightHand.cards(input: Self.input(level: 30, armourDefence: 21), bag: [])
        let b = FightHand.cards(input: Self.input(level: 30, armourDefence: 21), bag: [])
        #expect(a == b)
        let rules = CombatRules.default
        let naked = FightHand.blockValue(defence: 30, armourDefence: 0, rules: rules)
        let armoured = FightHand.blockValue(defence: 30, armourDefence: 21, rules: rules)
        let stronger = FightHand.blockValue(defence: 60, armourDefence: 0, rules: rules)
        #expect(naked == rules.blockBasePoints + 30 * rules.blockPerDefencePointNumerator / rules.blockPerDefencePointDenominator)
        #expect(armoured > naked && stronger > naked)
        #expect(a[2].effect == "Block \(armoured) this turn.")
    }

    @Test("Cards round-trip through the API coding")
    func codable() throws {
        let cards = FightHand.cards(
            input: Self.input(level: 30, weapon: "ash_spear", bag: [ItemStack(itemID: "pie", quantity: 2)]),
            bag: [ItemStack(itemID: "pie", quantity: 2)]
        )
        let data = try APIJSONCoding.encode(cards)
        #expect(try APIJSONCoding.decode([Card].self, from: data) == cards)
    }
}
