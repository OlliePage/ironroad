import Foundation

/// What a creature is when it meets a traveller, under rules v7
/// (docs/product/2026-12-29-how-hard-a-fight-is.md). The registry says what it
/// is like: its lean, its weakness, its moves and what it drops. This says how
/// strong: a level of its own by tier, and never more than
/// `creatureLevelsBelowTraveller` below whoever comes, so that no traveller
/// outgrows even the smallest.
///
/// It reads levels and nothing else. It never sees a lost fight, so it can
/// never go easier on somebody who keeps losing.
///
/// Every number here is Claude's, and a first guess until
/// `FightDifficultyTests` has passed. Once a fight has been opened under v7
/// they are frozen with it: a fight already open replays under these figures,
/// so different ones need a new version of the rules.
public enum CreatureStrength {
    /// The level a creature of each tier has of its own.
    static func ownLevel(tier: Int) -> Int {
        switch tier {
        case 1: 10
        case 2: 40
        default: 70
        }
    }

    /// A boss's hit points at each level, a straight line between the rows.
    static let bossHitPoints: [(level: Int, hitPoints: Int)] = [
        (10, 90), (20, 250), (30, 475), (40, 725), (50, 875), (60, 1_450), (70, 2_900), (80, 3_000), (90, 3_200)
    ]
    /// Any other creature's hit points and heaviest blow, as shares of a boss's.
    static let lesserHitPointsPercent = 45
    static let lesserHeaviestBlowPercent = 85
    /// The power of a boss's heaviest blow at level nought, and for each level.
    static let heaviestBlowBase = 40
    static let heaviestBlowPerLevel = 3
    /// Every other blow, as a share of the heaviest.
    static let bossOrdinaryBlowPercent = 16
    static let lesserOrdinaryBlowPercent = 25
    /// The turns between heavy blows for a creature that had no timetable:
    /// a blow that nearly kills has to be one that can be learned.
    static let heavyBlowEvery = 3

    /// The level `species` stands at against a traveller of `fightingLevel`.
    public static func level(of species: Species, against fightingLevel: Int, rules: CombatRules) -> Int {
        let own = ownLevel(tier: species.tier)
        guard let below = rules.creatureLevelsBelowTraveller else { return own }
        return max(own, fightingLevel - below)
    }

    /// `species` as it is met: untouched under rules that raise nothing.
    public static func species(_ species: Species, against fightingLevel: Int, rules: CombatRules) -> Species {
        guard rules.creatureLevelsBelowTraveller != nil else { return species }
        return standing(species, atLevel: level(of: species, against: fightingLevel, rules: rules))
    }

    static func hitPoints(ofBossAtLevel level: Int) -> Int {
        let rows = bossHitPoints
        guard level > rows[0].level else { return rows[0].hitPoints }
        // Past the last row the last line runs on.
        let upper = rows.indices.dropFirst().first { level <= rows[$0].level } ?? rows.count - 1
        let (from, to) = (rows[upper - 1], rows[upper])
        return from.hitPoints + (to.hitPoints - from.hitPoints) * (level - from.level) / (to.level - from.level)
    }

    /// The three figures keep their distance from each other, which is what the
    /// species' lean is, around the level.
    static func standing(_ species: Species, atLevel level: Int) -> Species {
        let mean = (species.maxHit + species.accuracy + species.defence) / 3
        func figure(_ own: Int) -> Int { max(1, level + own - mean) }
        let heaviest = (heaviestBlowBase + heaviestBlowPerLevel * level)
            * (species.isBoss ? 100 : lesserHeaviestBlowPercent) / 100
        let ordinary = max(1, heaviest * (species.isBoss ? bossOrdinaryBlowPercent : lesserOrdinaryBlowPercent) / 100)
        let heavyIndex = species.heaviestMoveIndex
        return Species(
            id: species.id, name: species.name, kind: species.kind, tier: species.tier, biomes: species.biomes,
            lean: species.lean, weakness: species.weakness, resistances: species.resistances,
            maxHit: figure(species.maxHit), accuracy: figure(species.accuracy), defence: figure(species.defence),
            hitPoints: hitPoints(ofBossAtLevel: level) * (species.isBoss ? 100 : lesserHitPointsPercent) / 100,
            moves: species.moves.indices.map { index in
                let move = species.moves[index]
                return EnemyMove(name: move.name, power: index == heavyIndex ? heaviest : ordinary,
                                 tell: move.tell, maxHit: move.maxHit)
            },
            pattern: species.pattern == .uniform ? .heaviestEvery(rounds: heavyBlowEvery) : species.pattern,
            escapeThreshold: species.escapeThreshold, art: species.art, drops: species.drops,
            isBoss: species.isBoss, armourDefence: species.armourDefence
        )
    }
}
