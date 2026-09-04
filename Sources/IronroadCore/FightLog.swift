import Foundation

/// Everything a fight reads. This type deliberately carries nothing
/// time-shaped, session-shaped or ledger-shaped: spec invariant 22, held by
/// this type's shape.
public struct FightInput: Codable, Sendable, Equatable {
    public let character: CombatStatistics
    /// Nil fights unarmed.
    public let weapon: ItemID?
    /// The sum of worn armour's defence.
    public let armourDefence: Int
    public let prayersUnlocked: [PrayerID]
    /// Food and potions available to the fight.
    public let bag: [ItemStack]
    public let speciesID: SpeciesID
    public let seed: UInt64
    public let rulesVersion: Int

    public init(
        character: CombatStatistics, weapon: ItemID?, armourDefence: Int,
        prayersUnlocked: [PrayerID], bag: [ItemStack], speciesID: SpeciesID,
        seed: UInt64, rulesVersion: Int
    ) {
        self.character = character
        self.weapon = weapon
        self.armourDefence = armourDefence
        self.prayersUnlocked = prayersUnlocked
        self.bag = bag
        self.speciesID = speciesID
        self.seed = seed
        self.rulesVersion = rulesVersion
    }
}

public enum FightChoice: Codable, Sendable, Equatable {
    case attack(move: Int)
    case parry
    case eat(ItemID)
    case drink(ItemID)
    case pray(PrayerID)
    case run
}

public enum FightActor: String, Codable, Sendable, Equatable {
    case character
    case enemy
}

public enum FightOutcome: Codable, Sendable, Equatable {
    case won(drops: [ItemStack])
    case knockedOut
    case fled
}

public enum FightEvent: Codable, Sendable, Equatable {
    case roundStarted(round: Int)
    /// Emitted at the start of the round in which the move lands, before the player acts. Never a number.
    case tell(text: String)
    case attacked(
        actor: FightActor, move: String, hit: Bool, damage: Int,
        critical: Bool, effectiveness: TypeChart.Effectiveness?
    )
    case parried(reductionPercent: Int)
    case blocked
    case staggered
    case ate(item: ItemID, healed: Int)
    case drank(item: ItemID, effect: PotionEffect, percent: Int, rounds: Int)
    case prayed(prayer: PrayerID, cost: Int)
    case redeemed(healed: Int)
    case ranAway(success: Bool, chancePercent: Int)
    case buffExpired(effect: PotionEffect)
    case ended(FightOutcome)
}

public enum FightError: Error, Equatable, Sendable {
    case unknownSpecies(SpeciesID)
    case unknownWeapon(ItemID)
    case unsupportedRules(Int)
    case fightIsOver
    case invalidMove(Int)
    case itemNotInBag(ItemID)
    case itemNotEdible(ItemID)
    case itemNotDrinkable(ItemID)
    case prayerLocked(PrayerID)
    case prayerUnaffordable(PrayerID)
    case runLocked
}
