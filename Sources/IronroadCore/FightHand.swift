import Foundation

/// A card's identity. Attacks index the character's two attack moves: the
/// worn weapon's, or Punch and Kick.
public enum CardID: Codable, Sendable, Hashable {
    case attack(Int)
    case block
    case catchBreath
    case eat(ItemID)
    case drink(ItemID)
}

public enum CardKind: String, Codable, Sendable, Equatable {
    case attack
    case `guard`
    case skill
    case food
    case potion

    public var displayName: String {
        switch self {
        case .attack: "Attack"
        case .guard: "Guard"
        case .skill: "Skill"
        case .food: "Food"
        case .potion: "Potion"
        }
    }
}

/// One card as the screen shows it: a cost, a kind, one line of effect.
public struct Card: Codable, Sendable, Equatable, Identifiable {
    public let id: CardID
    public let name: String
    public let kind: CardKind
    public let staminaCost: Int
    /// Attacks only.
    public let damageType: DamageType?
    public let effect: String
    /// Bag cards only: how many are left in the stack.
    public let count: Int?

    public init(
        id: CardID, name: String, kind: CardKind, staminaCost: Int,
        damageType: DamageType?, effect: String, count: Int?
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.staminaCost = staminaCost
        self.damageType = damageType
        self.effect = effect
        self.count = count
    }
}

extension DamageType {
    /// The word on a card: "Crush", "Pierce", "Slash", "Fire".
    public var cardLabel: String { rawValue.capitalized }
}

extension PotionEffect {
    public var cardLabel: String {
        switch self {
        case .strength: "Max hit"
        case .accuracy: "Accuracy"
        case .defence: "Defence"
        }
    }
}

/// `hand(gear, bag) → cards`: a pure function of the worn weapon, the
/// character's defence and armour, and the bag. Derived, never stored, so
/// there is no card table and nothing to drift. Spec invariant 35: a card is
/// never an item.
public enum FightHand {
    /// The two attacks: the weapon's, or Punch and Kick.
    public static func attackMoves(weapon: ItemID?, rules: CombatRules = .default) -> [WeaponMove] {
        if let weapon, let item = ItemCatalog.item(weapon), item.kind == .weapon, item.moves.count == 2 {
            return item.moves
        }
        return ItemCatalog.unarmedMoves(rules: rules)
    }

    /// Block points for one turn: from defence, raised by worn armour.
    public static func blockValue(defence: Int, armourDefence: Int, rules: CombatRules = .default) -> Int {
        rules.blockBasePoints
            + defence * rules.blockPerDefencePointNumerator / rules.blockPerDefencePointDenominator
            + armourDefence * rules.blockPerArmourPointNumerator / rules.blockPerArmourPointDenominator
    }

    /// The fixed hand: two attacks, Block, Catch Breath, then one card per
    /// food or potion stack in `bag`. `bag` is the fight's current bag, which
    /// starts as `input.bag` and shrinks as stacks are used.
    public static func cards(input: FightInput, bag: [ItemStack], rules: CombatRules = .default) -> [Card] {
        var cards: [Card] = []
        for (index, move) in attackMoves(weapon: input.weapon, rules: rules).enumerated() {
            cards.append(Card(
                id: .attack(index), name: move.name, kind: .attack, staminaCost: move.staminaCost,
                damageType: move.type, effect: attackEffect(move), count: nil
            ))
        }
        let block = blockValue(defence: input.character.defence, armourDefence: input.armourDefence, rules: rules)
        cards.append(Card(
            id: .block, name: "Block", kind: .guard, staminaCost: rules.blockStaminaCost,
            damageType: nil, effect: "Block \(block) this turn.", count: nil
        ))
        cards.append(Card(
            id: .catchBreath, name: "Catch Breath", kind: .skill, staminaCost: 0,
            damageType: nil, effect: "Restore \(rules.catchBreathRestore) Stamina. Ends your turn.", count: nil
        ))
        for stack in bag where stack.quantity > 0 {
            guard let item = ItemCatalog.item(stack.itemID) else { continue }
            switch item.kind {
            case .food:
                cards.append(Card(
                    id: .eat(item.id), name: item.name, kind: .food, staminaCost: rules.consumableStaminaCost,
                    damageType: nil, effect: "Heal \(item.heals).", count: stack.quantity
                ))
            case .potion:
                // A ledger-side potion (the session drop table's Bonus XP
                // and Preservation potions) has no fight effect and must
                // never become a card; `item.potion == nil` already implies
                // this today, but the guard is explicit so a future
                // ledger-side potion with a fight-shaped effect still cannot
                // slip into the hand.
                guard !item.ledgerSide, let effect = item.potion else { continue }
                cards.append(Card(
                    id: .drink(item.id), name: item.name, kind: .potion, staminaCost: rules.consumableStaminaCost,
                    damageType: nil,
                    effect: "\(effect.cardLabel) +\(item.potionPercent)% for \(rules.buffDurationTurns) turns.",
                    count: stack.quantity
                ))
            default:
                continue
            }
        }
        return cards
    }

    static func attackEffect(_ move: WeaponMove) -> String {
        var line = "\(move.type.cardLabel). Power \(move.power)."
        if move.staggerPercent > 0 {
            line += " Stagger chance."
        }
        return line
    }
}
