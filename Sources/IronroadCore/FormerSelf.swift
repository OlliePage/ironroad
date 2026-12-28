import Foundation

/// The traveller as they were 90 days ago, met once in each region as a boss
/// (`docs/superpowers/specs/2026-12-28-former-self-design.md`).
///
/// A snapshot, like everything else a fight reads: it is taken when the fight
/// opens and kept in the fight's own input, so a replay never goes back to the
/// history it came from. It carries no date (spec invariant 22), only what the
/// levels and the gear of that day came to.
public struct FormerSelf: Codable, Sendable, Equatable {
    /// The numbers of that day, projected exactly as a character's are now.
    public let character: CombatStatistics
    /// Nil fought with Punch and Kick.
    public let weapon: ItemID?
    /// The sum of the armour worn that day.
    public let armourDefence: Int
    /// The total level then, and the player's when the two met. Neither is read
    /// by the fight: they are what a win is remembered by.
    public let totalLevel: Int
    public let totalLevelNow: Int

    public init(
        character: CombatStatistics, weapon: ItemID?, armourDefence: Int, totalLevel: Int, totalLevelNow: Int
    ) {
        self.character = character
        self.weapon = weapon
        self.armourDefence = armourDefence
        self.totalLevel = totalLevel
        self.totalLevelNow = totalLevelNow
    }

    /// How far back it stands.
    public static let daysBack = 90

    /// The first moment what a player wore is known for certain: the day after
    /// migration v83 began the record of it, on 23 December 2026. A former self
    /// from before then would wear a guess, so there is none: the first can be
    /// met on 24 March 2027.
    public static let gearKnownFrom = Date(timeIntervalSince1970: 1_798_070_400)

    /// The day a player met at `date` is measured against, or nil when what
    /// they wore then is not known.
    public static func day(before date: Date) -> Date? {
        let then = date.addingTimeInterval(-Double(daysBack) * 86_400)
        return then >= gearKnownFrom ? then : nil
    }

    // MARK: As an opponent

    /// Not in `SpeciesRegistry`: what it is depends on whose it is.
    public static let speciesID: SpeciesID = "former_self"
    static let name = "Your Former Self"
    static let kind = "Traveller"
    static let tell = "It draws breath the way you do."

    /// The opponent this makes. It has the hit points, accuracy, defence and
    /// armour of that day, and its weapon's two attacks, each from the figure
    /// it had. No type is worth more or less against it.
    ///
    /// A player attacks as often as Stamina allows and an enemy once, so each
    /// of its blows is as heavy as the attacks its Stamina returned in a turn
    /// would have been together. That makes the cheaper attack the heavy one:
    /// it is told a turn ahead and lands on every third, as a boss's does.
    public func species(rules: CombatRules) -> Species {
        let attacks = FightHand.attackMoves(weapon: weapon, rules: rules)
        let powers = attacks.map { $0.power * max(1, character.staminaRegen / max(1, $0.staminaCost)) }
        let heaviest = powers.firstIndex(of: powers.max() ?? 0)
        let moves = attacks.indices.map { index -> EnemyMove in
            let figures = character.maxHitByAttack ?? []
            return EnemyMove(
                name: attacks[index].name, power: powers[index], tell: index == heaviest ? Self.tell : nil,
                maxHit: figures.indices.contains(index) ? figures[index] : character.maxHit
            )
        }
        let lean: Lean
        if character.maxHit >= character.accuracy && character.maxHit >= character.defence {
            lean = .maxHit
        } else {
            lean = character.accuracy >= character.defence ? .accuracy : .defence
        }
        return Species(
            id: Self.speciesID, name: Self.name, kind: Self.kind, tier: tier, biomes: [],
            lean: lean, weakness: nil, resistances: [],
            maxHit: character.maxHit, accuracy: character.accuracy, defence: character.defence,
            hitPoints: character.hitPoints, moves: moves, pattern: .heaviestEvery(rounds: 3),
            escapeThreshold: character.escape, art: "boss_former_self",
            drops: DropTable(coinsMinimum: 0, coinsMaximum: 0, entries: []), isBoss: true,
            armourDefence: armourDefence
        )
    }

    /// The tier whose `pursuitRating` is nearest its own Endurance, which is
    /// what getting away from it should be measured against. Never shown.
    private var tier: Int {
        switch character.escape {
        case ..<33: 1
        case ..<58: 2
        default: 3
        }
    }
}

/// One former self beaten: what the bestiary keeps of it. The margin is the
/// whole reward.
public struct FormerSelfRecordPayload: Codable, Sendable, Equatable {
    public let totalLevel: Int
    public let totalLevelNow: Int
    public let beatenAt: Date

    public init(totalLevel: Int, totalLevelNow: Int, beatenAt: Date) {
        self.totalLevel = totalLevel
        self.totalLevelNow = totalLevelNow
        self.beatenAt = beatenAt
    }
}
