import Foundation

/// Everything a fight reads. This type deliberately carries nothing
/// time-shaped, session-shaped or ledger-shaped: spec invariant 22, held by
/// this type's shape. Stamina and Chi arrive inside `character`, projected
/// from levels (invariant 36).
public struct FightInput: Codable, Sendable, Equatable {
    public let character: CombatStatistics
    /// Nil fights with Punch and Kick.
    public let weapon: ItemID?
    /// The sum of worn armour's defence.
    public let armourDefence: Int
    public let prayersUnlocked: [PrayerID]
    /// Food and potions available to the fight.
    public let bag: [ItemStack]
    public let speciesID: SpeciesID
    public let seed: UInt64
    public let rulesVersion: Int
    /// Who the opponent is, when it is the player's former self, and absent for
    /// every other: an older fight's JSON, and so its fingerprint, is unchanged.
    public let formerSelf: FormerSelf?

    public init(
        character: CombatStatistics, weapon: ItemID?, armourDefence: Int,
        prayersUnlocked: [PrayerID], bag: [ItemStack], speciesID: SpeciesID,
        seed: UInt64, rulesVersion: Int, formerSelf: FormerSelf? = nil
    ) {
        self.character = character
        self.weapon = weapon
        self.armourDefence = armourDefence
        self.prayersUnlocked = prayersUnlocked
        self.bag = bag
        self.speciesID = speciesID
        self.seed = seed
        self.rulesVersion = rulesVersion
        self.formerSelf = formerSelf
    }

    /// Who is fought: a creature from the registry, as strong as the rules make
    /// it for this traveller, or the former self this input carries. Nil when
    /// it names neither.
    public func opponent(rules: CombatRules) -> Species? {
        guard speciesID != FormerSelf.speciesID else { return formerSelf?.species(rules: rules) }
        return SpeciesRegistry.species(speciesID).map {
            CreatureStrength.species($0, against: character.fightingLevel, rules: rules)
        }
    }
}

/// One thing the player does. A card play or a prayer toggle leaves the turn
/// open; End Turn, Catch Breath (a card that is its own End Turn) and a failed
/// Run resolve the enemy's move.
public enum FightPlay: Codable, Sendable, Equatable {
    case play(CardID)
    case pray(PrayerID, lit: Bool)
    case endTurn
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
    case turnStarted(turn: Int)
    /// Stamina returned at the start of a turn (never on the first).
    case staminaRegained(amount: Int, stamina: Int)
    /// Emitted at the start of the turn in which the move lands, before the player acts. Never a number.
    case tell(text: String)
    case played(card: CardID, staminaCost: Int, stamina: Int)
    case attacked(
        actor: FightActor, move: String, hit: Bool, damage: Int,
        critical: Bool, effectiveness: TypeChart.Effectiveness?
    )
    case blockRaised(points: Int)
    /// How much of the enemy's hit the raised Block took. Follows the hit.
    case blocked(absorbed: Int)
    /// The enemy will lose its next move.
    case staggered
    /// The enemy lost its move.
    case reeled
    case caughtBreath(restored: Int, stamina: Int)
    case ate(item: ItemID, healed: Int)
    case drank(item: ItemID, effect: PotionEffect, percent: Int, turns: Int)
    case prayerLit(PrayerID)
    case prayerSnuffed(PrayerID)
    case chiDrained(amount: Int, chi: Int)
    /// Chi could not cover the drain: every prayer went out and the pool is spent.
    case prayersFaded
    case redeemed(healed: Int)
    /// Rules v6: Chi paid for a prayer's card. A prayer the card leaves in
    /// force is then `prayerLit`, and `prayerSnuffed` if it goes out unused.
    case chiSpent(amount: Int, chi: Int)
    /// Stone Skin: the enemy's heavy move did nothing.
    case negated(move: String)
    case secondWind(healed: Int)
    /// Temper: how many points moved, and what both pools hold after.
    case tempered(TemperTrade, amount: Int, stamina: Int, chi: Int)
    /// Quickening: the turn that starts next is the player's again.
    case quickened
    case ranAway(success: Bool, chancePercent: Int)
    case turnEnded(turn: Int)
    case buffExpired(effect: PotionEffect)
    case ended(FightOutcome)
}

public enum FightError: Error, Equatable, Sendable {
    case unknownSpecies(SpeciesID)
    case unknownWeapon(ItemID)
    case unsupportedRules(Int)
    /// A v3 input whose snapshot lacks one damage figure per attack card.
    case missingMaxHitByAttack
    /// A v6 input whose snapshot lacks the figure Iron Grip reads.
    case missingHighestLifting
    case fightIsOver
    case cardNotInHand(CardID)
    case staminaUnaffordable(CardID)
    case catchBreathNotFirst
    case blockAlreadyRaised
    case prayerLocked(PrayerID)
    case prayerAlreadyLit(PrayerID)
    case prayerNotLit(PrayerID)
    case chiUnaffordable(PrayerID)
    /// Rules v6: a prayer that would do nothing now is refused, not wasted.
    case prayerUseless(PrayerID)
    case runLocked
    case runUnaffordable
    case playsAfterEnd
    case unfinished
}

/// One finished fight: the inputs, every play, every event, the outcome.
public struct FightLog: Codable, Sendable, Equatable {
    public let input: FightInput
    public let plays: [FightPlay]
    public let events: [FightEvent]
    public let outcome: FightOutcome

    public init(input: FightInput, plays: [FightPlay], events: [FightEvent], outcome: FightOutcome) {
        self.input = input
        self.plays = plays
        self.events = events
        self.outcome = outcome
    }

    public var turns: Int {
        events.reduce(0) { count, event in
            if case .turnStarted = event { count + 1 } else { count }
        }
    }

    /// Sixteen lowercase hex digits of FNV-1a 64 over the canonical JSON
    /// (`APIJSONCoding`, sorted keys). Detects drift between the phone's
    /// engine and the server's; the server replays regardless.
    public func fingerprint() throws -> String {
        let hex = String(FNV1a64.hash(try APIJSONCoding.encode(self)), radix: 16)
        return String(repeating: "0", count: 16 - hex.count) + hex
    }
}
