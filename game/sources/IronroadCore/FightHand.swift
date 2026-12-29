import Foundation

/// A card's identity. Attacks index the character's two attack moves: the
/// worn weapon's, or Punch and Kick.
public enum CardID: Codable, Sendable, Hashable {
    case attack(Int)
    case block
    case catchBreath
    case eat(ItemID)
    case drink(ItemID)
    /// Rules v6: a prayer. Temper is not one of these but the two below.
    case prayer(PrayerID)
    case temper(TemperTrade)
}

/// Which way one of Temper's two cards moves its points.
public enum TemperTrade: String, Codable, Sendable, Hashable, CaseIterable {
    case staminaToChi
    case chiToStamina
}

public enum CardKind: String, Codable, Sendable, Equatable {
    case attack
    case `guard`
    case skill
    case food
    case potion
    /// A prayer's card, named for what pays for it: "prayer" is a word
    /// `FightSurfaceStyle` keeps off the fight screen.
    case chi

    public var displayName: String {
        switch self {
        case .attack: "Attack"
        case .guard: "Guard"
        case .skill: "Skill"
        case .food: "Food"
        case .potion: "Potion"
        case .chi: "Chi"
        }
    }
}

/// One card as the screen shows it: a cost, a kind, one line of effect.
public struct Card: Codable, Sendable, Equatable, Identifiable {
    public let id: CardID
    public let name: String
    public let kind: CardKind
    public let staminaCost: Int
    /// Prayer cards only: the Chi the card takes, or the most it can. Whether
    /// it can be played is `FightState.prayerRefusal`'s to say, not this.
    public let chiCost: Int?
    /// Attacks only.
    public let damageType: DamageType?
    public let effect: String
    /// Bag cards only: how many are left in the stack.
    public let count: Int?

    public init(
        id: CardID, name: String, kind: CardKind, staminaCost: Int, chiCost: Int? = nil,
        damageType: DamageType?, effect: String, count: Int?
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.staminaCost = staminaCost
        self.chiCost = chiCost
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

    /// The fixed hand: two attacks, Block, Catch Breath, then under rules v6
    /// the unlocked prayers in unlock order, then one card per food or potion
    /// stack in `bag`. `bag` is the fight's current bag, which starts as
    /// `input.bag` and shrinks as stacks are used.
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
        for prayer in PrayerRegistry.all(rules: rules) where input.prayersUnlocked.contains(prayer.id) {
            cards += prayerCards(prayer, rules: rules)
        }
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

    /// A prayer's card, or Temper's two. The older switches have none.
    static func prayerCards(_ prayer: Prayer, rules: CombatRules = .default) -> [Card] {
        guard let cost = prayer.cost else { return [] }
        func card(_ id: CardID, stamina: Int = 0, chi: Int?, _ effect: String) -> Card {
            Card(id: id, name: prayer.name, kind: .chi, staminaCost: stamina, chiCost: chi,
                 damageType: nil, effect: effect, count: nil)
        }
        switch prayer.effect {
        case .negatesHeavyMove:
            return [card(.prayer(prayer.id), chi: cost,
                         "The heavy attack does nothing." + (rules.stoneSkinsPerFight == 1 ? " Once a fight." : ""))]
        case .readsHighestLifting:
            return [card(.prayer(prayer.id), chi: cost, "Next attack at your best strength.")]
        case .restoresHitPoints:
            return [card(.prayer(prayer.id), chi: cost, "Up to \(cost) Chi becomes hit points.")]
        case .grantsTurn:
            return [card(.prayer(prayer.id), chi: cost, "Another turn before its move lands.")]
        case .trades:
            return [
                card(.temper(.staminaToChi), stamina: cost, chi: nil, "Up to \(cost) Stamina becomes Chi."),
                card(.temper(.chiToStamina), chi: cost, "Up to \(cost) Chi becomes Stamina.")
            ]
        case .buff, .staminaRegen, .redemption:
            return []
        }
    }

    static func attackEffect(_ move: WeaponMove) -> String {
        var line = "\(move.type.cardLabel). Power \(move.power)."
        if move.staggerPercent > 0 {
            line += " Stagger chance."
        }
        return line
    }
}
