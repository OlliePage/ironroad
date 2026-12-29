import Foundation

public struct SpeciesID: RawRepresentable, Codable, Hashable, Sendable, ExpressibleByStringLiteral {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public init(stringLiteral value: String) { self.rawValue = value }
}

/// Which statistic a species' attacks test. Raw values match the world
/// contract's `lean` column.
public enum Lean: String, Codable, Sendable, CaseIterable, Hashable {
    case maxHit = "max_hit"
    case accuracy
    case defence
}

public struct EnemyMove: Codable, Sendable, Equatable {
    public let name: String
    public let power: Int
    /// One line of flavour shown the round before this move lands, or nil for
    /// a move with no tell. Never a number.
    public let tell: String?
    /// The figure this move scales by, where it is not the creature's own:
    /// only a former self's, which reads its weapon's.
    public let maxHit: Int?

    public init(name: String, power: Int, tell: String? = nil, maxHit: Int? = nil) {
        self.name = name
        self.power = power
        self.tell = tell
        self.maxHit = maxHit
    }
}

/// How a species chooses its next move.
public enum EnemyPattern: Codable, Sendable, Equatable {
    case uniform
    case cycle
    /// The heaviest move on every `rounds`-th round, a uniform draw among the
    /// rest otherwise.
    case heaviestEvery(rounds: Int)
    /// The heaviest move as the fight opens, and a uniform draw among the rest
    /// from then on. Only a former self's.
    case heaviestFirst
    /// The heaviest move as the fight opens and on every `rounds`-th round after
    /// it, a uniform draw among the rest between: every creature's under rules v7.
    case heaviestFirstThenEvery(rounds: Int)
}

public struct DropEntry: Codable, Sendable, Equatable {
    public let itemID: ItemID
    public let minimum: Int
    public let maximum: Int
    public let perMille: Int

    public init(itemID: ItemID, minimum: Int = 1, maximum: Int = 1, perMille: Int) {
        self.itemID = itemID
        self.minimum = minimum
        self.maximum = maximum
        self.perMille = perMille
    }
}

public struct DropTable: Codable, Sendable, Equatable {
    public let coinsMinimum: Int
    public let coinsMaximum: Int
    public let entries: [DropEntry]

    public init(coinsMinimum: Int, coinsMaximum: Int, entries: [DropEntry]) {
        self.coinsMinimum = coinsMinimum
        self.coinsMaximum = coinsMaximum
        self.entries = entries
    }
}

/// One entry in the registry. The card, the fight and the compendium all
/// render from it; there is no second copy to drift.
public struct Species: Codable, Sendable, Equatable, Identifiable {
    public let id: SpeciesID
    public let name: String
    public let kind: String
    public let tier: Int
    public let biomes: [String]
    public let lean: Lean
    /// Nil only for a former self: every creature in the registry has one.
    public let weakness: DamageType?
    public let resistances: [DamageType]
    public let maxHit: Int
    public let accuracy: Int
    public let defence: Int
    public let hitPoints: Int
    public let moves: [EnemyMove]
    public let pattern: EnemyPattern
    public let escapeThreshold: Int
    public let art: String
    public let drops: DropTable
    public let isBoss: Bool
    /// Worn armour, which softens a hit without making one likelier to miss, as
    /// a player's does. Only a former self wears any.
    public let armourDefence: Int?
    /// What the blow straight after its opening one does to somebody with no
    /// Block up, as a share of what it does to somebody who guards. It comes with
    /// no warning, so only whoever has met the creature before is ready for it.
    /// Only a boss below level 70 has one, under rules v7.
    public let secondBlowPercent: Int?

    public init(
        id: SpeciesID, name: String, kind: String, tier: Int, biomes: [String],
        lean: Lean, weakness: DamageType?, resistances: [DamageType],
        maxHit: Int, accuracy: Int, defence: Int, hitPoints: Int,
        moves: [EnemyMove], pattern: EnemyPattern, escapeThreshold: Int,
        art: String, drops: DropTable, isBoss: Bool, armourDefence: Int? = nil,
        secondBlowPercent: Int? = nil
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.tier = tier
        self.biomes = biomes
        self.lean = lean
        self.weakness = weakness
        self.resistances = resistances
        self.maxHit = maxHit
        self.accuracy = accuracy
        self.defence = defence
        self.hitPoints = hitPoints
        self.moves = moves
        self.pattern = pattern
        self.escapeThreshold = escapeThreshold
        self.art = art
        self.drops = drops
        self.isBoss = isBoss
        self.armourDefence = armourDefence
        self.secondBlowPercent = secondBlowPercent
    }

    /// The first move with the greatest power: the one a pattern
    /// schedules and the fight screen labels a heavy attack.
    public var heaviestMoveIndex: Int {
        var best = 0
        for index in moves.indices where moves[index].power > moves[best].power {
            best = index
        }
        return best
    }

    /// Decision 10a: what Flee's odds are measured against under v4, roughly
    /// 20, 45 and 70 across the three tiers. A function of `tier` rather than
    /// a fifth per-species knob, since the design ties it to tier alone;
    /// `escapeThreshold` is untouched and keeps doing v2 and v3's job.
    public var pursuitRating: Int {
        switch tier {
        case 1: 20
        case 2: 45
        default: 70
        }
    }
}
