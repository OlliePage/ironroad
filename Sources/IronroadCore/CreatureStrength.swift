import Foundation

/// What a creature is when it meets a traveller, under rules v7
/// (docs/product/2026-12-29-how-hard-a-fight-is.md). The registry says what it
/// is like: its lean, its weakness, its moves and what it drops. This says how
/// strong: a level of its own by tier, and never more than
/// `levelsBelowTraveller` below whoever comes, so that no traveller outgrows
/// even the smallest.
///
/// It reads levels and nothing else. It never sees a lost fight, so it can
/// never go easier on somebody who keeps losing.
///
/// The numbers are one value inside the rules, so that `FightSweepTests` can
/// try many after one compile. What ships is the constant `v7`. The numbers are
/// Claude's. Once a fight has been opened under v7 they are frozen with it: a
/// fight already open replays under these figures, so different ones need a new
/// version of the rules.
public struct CreatureStrength: Codable, Sendable, Equatable {
    /// The most levels a creature can stand below the traveller it meets.
    var levelsBelowTraveller: Int
    /// The level a boss, and any other creature, has of its own in tiers 1 to 3.
    var bossOwnLevels: [Int]
    var lesserOwnLevels: [Int]
    /// The levels the rows below are given at, a straight line between them.
    var rowLevels: [Int]
    var bossHitPoints: [Int]
    var lesserHitPoints: [Int]
    /// The power of a boss's heaviest blow.
    var heaviestBlow: [Int]
    /// Any other creature's heaviest blow, as a share of a boss's.
    var lesserHeaviestPercent: Int
    /// Every other blow, as a share of the creature's heaviest.
    var bossOrdinaryPercent: Int
    var lesserOrdinaryPercent: Int
    /// Turns from one heavy blow of a lesser creature to the next. A blow that
    /// nearly kills has to be one that can be learned, so none is random.
    var lesserHeavyEvery: Int
    /// What one creature has of its row's hit points, where that is not all.
    var hitPointsPercent: [String: Int]
    /// What a former self has of its own hit points, and of its steady blow. A
    /// player outlasts their own bar by eating and by Block, which an enemy
    /// cannot do: this is what those were worth to them.
    var formerSelfHitPointsPercent: Int
    var formerSelfBlowPercent: Int

    static let v7 = CreatureStrength(
        levelsBelowTraveller: 5,
        bossOwnLevels: [10, 40, 70], lesserOwnLevels: [1, 40, 70],
        rowLevels: [1, 10, 15, 25, 35, 45, 55, 65, 75, 85, 94],
        bossHitPoints: [70, 130, 260, 560, 850, 1_250, 2_000, 3_500, 4_100, 4_700, 5_200],
        lesserHitPoints: [60, 100, 180, 380, 580, 850, 1_350, 2_300, 2_700, 3_100, 3_500],
        heaviestBlow: [43, 70, 85, 115, 145, 175, 205, 235, 265, 295, 322],
        lesserHeaviestPercent: 85, bossOrdinaryPercent: 16, lesserOrdinaryPercent: 25, lesserHeavyEvery: 2,
        hitPointsPercent: [:], formerSelfHitPointsPercent: 200, formerSelfBlowPercent: 100
    )

    /// The level `species` stands at against a traveller of `fightingLevel`.
    func level(of species: Species, against fightingLevel: Int) -> Int {
        max(ownLevel(of: species), fightingLevel - levelsBelowTraveller)
    }

    func ownLevel(of species: Species) -> Int {
        let own = species.isBoss ? bossOwnLevels : lesserOwnLevels
        return own[min(max(species.tier, 1), own.count) - 1]
    }

    /// `species` as a traveller of `fightingLevel` meets it.
    func meeting(_ species: Species, against fightingLevel: Int) -> Species {
        let level = level(of: species, against: fightingLevel)
        // The three figures keep their distance from each other, which is what
        // the species' lean is, around the level.
        let mean = (species.maxHit + species.accuracy + species.defence) / 3
        func figure(_ own: Int) -> Int { max(1, level + own - mean) }
        let heaviest = max(2, row(heaviestBlow, at: level) * (species.isBoss ? 100 : lesserHeaviestPercent) / 100)
        let ordinary = max(1, heaviest * (species.isBoss ? bossOrdinaryPercent : lesserOrdinaryPercent) / 100)
        let hitPoints = row(species.isBoss ? bossHitPoints : lesserHitPoints, at: level)
        let heavyIndex = species.heaviestMoveIndex
        return species.with(
            maxHit: figure(species.maxHit), accuracy: figure(species.accuracy), defence: figure(species.defence),
            hitPoints: max(1, hitPoints * (hitPointsPercent[species.id.rawValue] ?? 100) / 100),
            moves: species.moves.indices.map { index in
                let move = species.moves[index]
                return EnemyMove(name: move.name, power: index == heavyIndex ? heaviest : ordinary,
                                 tell: move.tell, maxHit: move.maxHit)
            },
            pattern: species.isBoss ? species.pattern : .heaviestEvery(rounds: lesserHeavyEvery)
        )
    }

    /// A former self keeps every figure of that day.
    func meeting(formerSelf species: Species) -> Species {
        let heavyIndex = species.heaviestMoveIndex
        return species.with(
            maxHit: species.maxHit, accuracy: species.accuracy, defence: species.defence,
            hitPoints: max(1, species.hitPoints * formerSelfHitPointsPercent / 100),
            moves: species.moves.indices.map { index in
                let move = species.moves[index]
                return EnemyMove(name: move.name,
                                 power: index == heavyIndex ? move.power : move.power * formerSelfBlowPercent / 100,
                                 tell: move.tell, maxHit: move.maxHit)
            },
            pattern: species.pattern
        )
    }

    /// Past the last row the last line runs on; below the first it is level.
    private func row(_ values: [Int], at level: Int) -> Int {
        guard level > rowLevels[0] else { return values[0] }
        let upper = rowLevels.indices.dropFirst().first { level <= rowLevels[$0] } ?? rowLevels.count - 1
        let (low, high) = (rowLevels[upper - 1], rowLevels[upper])
        return values[upper - 1] + (values[upper] - values[upper - 1]) * (level - low) / (high - low)
    }
}

private extension Species {
    func with(maxHit: Int, accuracy: Int, defence: Int, hitPoints: Int, moves: [EnemyMove], pattern: EnemyPattern) -> Species {
        Species(
            id: id, name: name, kind: kind, tier: tier, biomes: biomes, lean: lean, weakness: weakness,
            resistances: resistances, maxHit: maxHit, accuracy: accuracy, defence: defence, hitPoints: hitPoints,
            moves: moves, pattern: pattern, escapeThreshold: escapeThreshold, art: art, drops: drops,
            isBoss: isBoss, armourDefence: armourDefence
        )
    }
}
