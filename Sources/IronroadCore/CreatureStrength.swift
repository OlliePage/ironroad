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
    /// The traveller's levels that every row below is given at, a straight line
    /// between them. Whoever comes below a creature's own level meets what a
    /// traveller at that level would.
    var rowLevels: [Int]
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
    /// Each creature's hit points. A row of its own, because what the shop sells
    /// against its weakness jumps at levels of its own: one row for all of them
    /// made a creature a gift at one level and a wall at the next.
    var hitPoints: [String: [Int]]
    /// What a former self has of its own hit points, by the level it had: a
    /// player outlasts their own bar by eating, by Block and by prayer, which an
    /// enemy cannot do, and by more the higher they stand.
    var formerSelfHitPointsPercent: [Int]
    /// What it has of its own blows.
    var formerSelfBlowPercent: Int
    /// What every level a skill lost since that day adds to its hit points and
    /// its blows, and every level gained takes off them.
    var formerSelfPercentPerLevelAhead: Int

    static let v7 = CreatureStrength(
        levelsBelowTraveller: 5,
        bossOwnLevels: [10, 40, 70], lesserOwnLevels: [1, 40, 70],
        rowLevels: [1, 5, 10, 15, 20, 25, 30, 35, 40, 45, 50, 55, 60, 65, 70, 75, 80, 85, 90, 95, 99],
        heaviestBlow: [28, 40, 55, 70, 85, 100, 115, 130, 145, 160, 175, 190, 205, 220, 235, 250, 265, 280, 295, 310, 322],
        lesserHeaviestPercent: 85, bossOrdinaryPercent: 16, lesserOrdinaryPercent: 25, lesserHeavyEvery: 3,
        hitPoints: [
            "anvil": [84, 84, 84, 84, 247, 374, 501, 614, 726, 726, 787, 1_184, 1_582, 2_369, 3_158, 3_158, 3_194, 3_201, 3_209, 3_217, 3_223],
            "warden": [74, 74, 74, 74, 219, 332, 444, 544, 643, 643, 697, 1_049, 1_401, 2_099, 2_797, 2_797, 2_829, 2_835, 2_843, 2_849, 2_855],
            "ash_king": [802, 802, 802, 802, 802, 802, 802, 802, 802, 802, 870, 1_308, 1_748, 2_618, 3_489, 3_489, 3_528, 3_536, 3_546, 3_554, 3_561],
            "cairn_wight": [622, 622, 622, 622, 622, 622, 622, 622, 622, 622, 675, 1_015, 1_356, 2_031, 2_707, 2_707, 2_737, 2_744, 2_751, 2_757, 2_763],
            "reeve": [2_827, 2_827, 2_827, 2_827, 2_827, 2_827, 2_827, 2_827, 2_827, 2_827, 2_827, 2_827, 2_827, 2_827, 2_827, 2_827, 2_859, 2_866, 2_873, 2_880, 2_885],
            "pale_hart": [2_737, 2_737, 2_737, 2_737, 2_737, 2_737, 2_737, 2_737, 2_737, 2_737, 2_737, 2_737, 2_737, 2_737, 2_737, 2_737, 2_768, 2_774, 2_781, 2_788, 2_793],
            "moss_witch": [90, 90, 90, 90, 266, 403, 540, 661, 781, 781, 847, 1_274, 1_702, 2_550, 3_399, 3_399, 3_437, 3_445, 3_454, 3_462, 3_469],
            "quarry_king": [678, 678, 678, 678, 678, 678, 678, 678, 678, 678, 735, 1_105, 1_476, 2_211, 2_947, 2_947, 2_981, 2_988, 2_995, 3_002, 3_008],
            "drowned_abbot": [2_526, 2_526, 2_526, 2_526, 2_526, 2_526, 2_526, 2_526, 2_526, 2_526, 2_526, 2_526, 2_526, 2_526, 2_526, 2_526, 2_555, 2_561, 2_567, 2_573, 2_578],
            "moor_bandit": [81, 81, 98, 126, 153, 246, 341, 418, 496, 496, 517, 691, 866, 1_417, 1_968, 1_968, 1_968, 1_968, 1_968, 1_968, 1_968],
            "bog_zombie": [68, 68, 82, 105, 129, 207, 286, 351, 416, 416, 434, 580, 727, 1_189, 1_652, 1_652, 1_652, 1_652, 1_652, 1_652, 1_652],
            "grove_sprite": [74, 74, 90, 115, 140, 226, 312, 383, 453, 453, 473, 632, 792, 1_296, 1_801, 1_801, 1_801, 1_801, 1_801, 1_801, 1_801],
            "quarry_ghoul": [449, 449, 449, 449, 449, 449, 449, 449, 449, 449, 468, 625, 784, 1_283, 1_782, 1_782, 1_782, 1_782, 1_782, 1_782, 1_782],
            "dark_wizard": [524, 524, 524, 524, 524, 524, 524, 524, 524, 524, 546, 730, 915, 1_497, 2_079, 2_079, 2_079, 2_079, 2_079, 2_079, 2_079],
            "fell_wolf": [528, 528, 528, 528, 528, 528, 528, 528, 528, 528, 551, 736, 923, 1_510, 2_098, 2_098, 2_098, 2_098, 2_098, 2_098, 2_098],
            "iron_golem": [1_485, 1_485, 1_485, 1_485, 1_485, 1_485, 1_485, 1_485, 1_485, 1_485, 1_485, 1_485, 1_485, 1_485, 1_485, 1_485, 1_485, 1_485, 1_485, 1_485, 1_485],
            "drowned_knight": [1_819, 1_819, 1_819, 1_819, 1_819, 1_819, 1_819, 1_819, 1_819, 1_819, 1_819, 1_819, 1_819, 1_819, 1_819, 1_819, 1_819, 1_819, 1_819, 1_819, 1_819],
            "hart_stalker": [2_228, 2_228, 2_228, 2_228, 2_228, 2_228, 2_228, 2_228, 2_228, 2_228, 2_228, 2_228, 2_228, 2_228, 2_228, 2_228, 2_228, 2_228, 2_228, 2_228, 2_228]
        ],
        formerSelfHitPointsPercent: [200, 200, 200, 200, 200, 200, 200, 200, 200, 200, 200, 200, 200, 200, 200, 200, 200, 200, 200, 200, 200],
        formerSelfBlowPercent: 100, formerSelfPercentPerLevelAhead: 4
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
        let traveller = max(ownLevel(of: species), fightingLevel)
        // The three figures keep their distance from each other, which is what
        // the species' lean is, around the level.
        let mean = (species.maxHit + species.accuracy + species.defence) / 3
        func figure(_ own: Int) -> Int { max(1, level + own - mean) }
        let heaviest = max(2, row(heaviestBlow, at: traveller) * (species.isBoss ? 100 : lesserHeaviestPercent) / 100)
        let ordinary = max(1, heaviest * (species.isBoss ? bossOrdinaryPercent : lesserOrdinaryPercent) / 100)
        let heavyIndex = species.heaviestMoveIndex
        var rounds = lesserHeavyEvery
        if species.isBoss, case .heaviestEvery(let own) = species.pattern { rounds = own }
        return species.with(
            maxHit: figure(species.maxHit), accuracy: figure(species.accuracy), defence: figure(species.defence),
            hitPoints: max(1, hitPoints[species.id.rawValue].map { row($0, at: traveller) } ?? species.hitPoints),
            moves: species.moves.indices.map { index in
                let move = species.moves[index]
                return EnemyMove(name: move.name, power: index == heavyIndex ? heaviest : ordinary,
                                 tell: move.tell, maxHit: move.maxHit)
            },
            pattern: .heaviestFirstThenEvery(rounds: rounds)
        )
    }

    /// `species` is `former` with every figure of that day.
    func meeting(_ former: FormerSelf, as species: Species) -> Species {
        let level = (species.maxHit + species.accuracy + species.defence) / 3
        let ahead = (former.totalLevel - former.totalLevelNow) * formerSelfPercentPerLevelAhead / Skill.allCases.count
        let standing = min(200, max(50, 100 + ahead))
        return species.with(
            maxHit: species.maxHit, accuracy: species.accuracy, defence: species.defence,
            hitPoints: max(1, species.hitPoints * row(formerSelfHitPointsPercent, at: level) / 100 * standing / 100),
            moves: species.moves.map { move in
                EnemyMove(name: move.name, power: max(1, move.power * formerSelfBlowPercent / 100 * standing / 100),
                          tell: move.tell, maxHit: move.maxHit)
            },
            pattern: species.pattern
        )
    }

    /// Past the last level the last line runs on; below the first it is level.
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
