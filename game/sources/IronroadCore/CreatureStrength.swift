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
    ///
    /// A traveller's strength does not climb in a line. It steps, at the level
    /// where the shop first sells a better weapon or a harder piece, a prayer is
    /// learned or more Stamina comes back. So every step has two rows, one at it
    /// and one a level below, and no line crosses it: with rows five levels
    /// apart, whoever stood just below a step met the creature meant for whoever
    /// had passed it, and lost every fight. `FightDifficultyTests` reads the
    /// steps from the item catalogue and fails when one has no rows. The rules
    /// cannot read them there themselves: a phone and a server with different
    /// catalogues would then play one fight two ways. Levels 2 and 3 have rows
    /// too, because food is worth more than a whole bar there and less at each.
    var rowLevels: [Int]
    /// The power of a boss's heaviest blow.
    var heaviestBlow: [Int]
    /// Any other creature's heaviest blow, as a share of a boss's.
    var lesserHeaviestPercent: Int
    /// A creature whose own blows are lighter than its kind's, for hit points
    /// to match: one that both fell and struck too fast.
    var heaviestPercent: [String: Int]
    /// Every other blow, as a share of the creature's heaviest.
    var bossOrdinaryPercent: Int
    var lesserOrdinaryPercent: Int
    /// Turns from one heavy blow of a lesser creature to the next. A blow that
    /// nearly kills has to be one that can be learned, so none is random.
    var lesserHeavyEvery: Int
    /// What the blow that a boss follows its opening one with does to somebody
    /// with no Block up (`Species.secondBlowPercent`). 100 is no such blow: from
    /// 70 a stranger already loses nineteen fights in twenty to what a boss does
    /// anyway. By level, because the levels are where a stranger has too easy a
    /// time of it: from 40 a prayer names its weakness, and from 33 enough Stamina
    /// comes back to answer every blow that is seen coming.
    var secondBlowPercent: [Int]
    /// Each creature's hit points. A row of its own, because what the shop sells
    /// against its weakness steps at levels of its own: one row for all of them
    /// made a creature a gift at one level and a wall at the next. They may fall
    /// a little from one row to the next, where its blows grow faster than the
    /// traveller does. How many blows it takes to fell it does not.
    var hitPoints: [String: [Int]]
    /// What a former self has of its own hit points, by the level it had: a
    /// player outlasts their own bar by eating, by Block and by prayer, which an
    /// enemy cannot do.
    var formerSelfHitPointsPercent: [Int]
    /// What its steady blow has of all that its Stamina pays for in a turn, or
    /// of the lightest blow that hiding behind Block is not worth its Stamina
    /// against, whichever is the heavier. Where Block was worth it, two equals
    /// stood and chipped at each other for up to fifty-five turns.
    var formerSelfSteadyPercent: Int
    /// The most that its opening blow, guarded, and a steady one, not guarded,
    /// take of a bar like its own. Block is always an answer.
    var formerSelfOpeningShare: Int
    var formerSelfSteadyShare: Int
    /// What every level a skill lost since that day adds to its hit points and
    /// its blows. Levels gained take nothing off: they are answer enough.
    var formerSelfPercentPerLevelAhead: Int

    static let v7 = CreatureStrength(
        levelsBelowTraveller: 5,
        bossOwnLevels: [10, 40, 70], lesserOwnLevels: [1, 40, 70],
        rowLevels: [
            1, 2, 3, 4, 5, 6, 9, 10, 15, 19, 20, 24, 25, 29, 30, 32, 33, 34, 35, 40, 45, 49, 50, 54, 55, 59, 60, 65, 66, 69,
            70, 75, 98, 99
        ],
        heaviestBlow: [
            36, 38, 41, 43, 46, 48, 53, 55, 59, 62, 85, 97, 100, 112, 115, 121, 124, 127, 130, 150, 163, 172, 177, 188, 194,
            203, 226, 234, 236, 240, 243, 252, 276, 277
        ],
        lesserHeaviestPercent: 85, heaviestPercent: ["anvil": 80, "bog_zombie": 88],
        bossOrdinaryPercent: 16, lesserOrdinaryPercent: 25, lesserHeavyEvery: 3,
        secondBlowPercent: [
            440, 440, 440, 440, 440, 440, 440, 440, 440, 440, 320, 300, 300, 290, 290, 280, 250, 240, 230, 230, 230, 230, 230,
            230, 230, 240, 290, 260, 190, 150, 100, 100, 100, 100
        ],
        hitPoints: [
            "anvil": [
                84, 84, 84, 84, 84, 84, 84, 84, 132, 148, 191, 198, 364, 371, 488, 488, 761, 761, 758, 730, 725, 722, 765, 765,
                1_177, 1_194, 1_530, 1_537, 2_111, 2_204, 3_294, 3_341, 3_831, 4_218
            ],
            "ash_king": [
                550, 550, 550, 550, 550, 550, 550, 550, 550, 550, 550, 550, 550, 550, 550, 550, 550, 550, 550, 550, 638, 638,
                683, 683, 715, 715, 1_379, 1_379, 2_089, 2_161, 3_009, 3_009, 3_447, 4_072
            ],
            "bog_zombie": [
                49, 57, 61, 68, 101, 117, 117, 120, 121, 137, 146, 146, 228, 228, 415, 415, 570, 570, 572, 613, 613, 613, 648,
                659, 712, 717, 1_231, 1_272, 1_464, 1_490, 2_475, 2_519, 2_785, 3_259
            ],
            "cairn_wight": [
                414, 414, 414, 414, 414, 414, 414, 414, 414, 414, 414, 414, 414, 414, 414, 414, 414, 414, 414, 414, 497, 500,
                545, 545, 845, 846, 1_040, 1_048, 1_345, 1_345, 2_045, 2_106, 2_382, 2_884
            ],
            "dark_wizard": [
                468, 468, 468, 468, 468, 468, 468, 468, 468, 468, 468, 468, 468, 468, 468, 468, 468, 468, 468, 468, 571, 574,
                991, 991, 1_007, 1_007, 1_159, 1_192, 1_498, 1_498, 2_399, 2_455, 2_707, 3_276
            ],
            "drowned_abbot": [
                1_758, 1_758, 1_758, 1_758, 1_758, 1_758, 1_758, 1_758, 1_758, 1_758, 1_758, 1_758, 1_758, 1_758, 1_758, 1_758,
                1_758, 1_758, 1_758, 1_758, 1_758, 1_758, 1_758, 1_758, 1_758, 1_758, 1_758, 1_758, 1_758, 1_758, 1_758, 2_074,
                2_476, 2_855
            ],
            "drowned_knight": [
                1_827, 1_827, 1_827, 1_827, 1_827, 1_827, 1_827, 1_827, 1_827, 1_827, 1_827, 1_827, 1_827, 1_827, 1_827, 1_827,
                1_827, 1_827, 1_827, 1_827, 1_827, 1_827, 1_827, 1_827, 1_827, 1_827, 1_827, 1_827, 1_827, 1_827, 1_827, 2_245,
                2_577, 2_689
            ],
            "fell_wolf": [
                477, 477, 477, 477, 477, 477, 477, 477, 477, 477, 477, 477, 477, 477, 477, 477, 477, 477, 477, 477, 589, 589,
                651, 651, 708, 708, 1_308, 1_335, 1_752, 1_782, 2_637, 2_637, 3_005, 3_068
            ],
            "grove_sprite": [
                43, 46, 49, 49, 116, 116, 136, 156, 156, 167, 178, 178, 275, 275, 342, 342, 471, 507, 512, 512, 512, 512, 542,
                542, 838, 838, 1_023, 1_110, 1_422, 1_444, 2_007, 2_138, 2_218, 2_531
            ],
            "hart_stalker": [
                2_152, 2_152, 2_152, 2_152, 2_152, 2_152, 2_152, 2_152, 2_152, 2_152, 2_152, 2_152, 2_152, 2_152, 2_152, 2_152,
                2_152, 2_152, 2_152, 2_152, 2_152, 2_152, 2_152, 2_152, 2_152, 2_152, 2_152, 2_152, 2_152, 2_152, 2_152, 2_701,
                2_985, 3_401
            ],
            "iron_golem": [
                1_633, 1_633, 1_633, 1_633, 1_633, 1_633, 1_633, 1_633, 1_633, 1_633, 1_633, 1_633, 1_633, 1_633, 1_633, 1_633,
                1_633, 1_633, 1_633, 1_633, 1_633, 1_633, 1_633, 1_633, 1_633, 1_633, 1_633, 1_633, 1_633, 1_633, 1_633, 2_034,
                2_106, 2_437
            ],
            "moor_bandit": [
                82, 85, 88, 91, 111, 115, 123, 143, 143, 146, 192, 195, 336, 347, 427, 435, 605, 622, 622, 622, 622, 622, 675,
                675, 1_018, 1_018, 1_221, 1_251, 1_561, 1_732, 2_505, 2_505, 2_830, 3_250
            ],
            "moss_witch": [
                91, 91, 91, 91, 91, 91, 91, 91, 136, 142, 157, 157, 248, 248, 465, 465, 673, 673, 673, 673, 673, 673, 679, 679,
                750, 750, 1_379, 1_379, 2_089, 2_161, 3_009, 3_009, 3_447, 4_072
            ],
            "pale_hart": [
                1_997, 1_997, 1_997, 1_997, 1_997, 1_997, 1_997, 1_997, 1_997, 1_997, 1_997, 1_997, 1_997, 1_997, 1_997, 1_997,
                1_997, 1_997, 1_997, 1_997, 1_997, 1_997, 1_997, 1_997, 1_997, 1_997, 1_997, 1_997, 1_997, 1_997, 1_997, 2_304,
                2_853, 3_320
            ],
            "quarry_ghoul": [
                422, 422, 422, 422, 422, 422, 422, 422, 422, 422, 422, 422, 422, 422, 422, 422, 422, 422, 422, 422, 495, 498,
                826, 826, 855, 855, 1_058, 1_104, 1_443, 1_443, 2_177, 2_234, 2_478, 2_691
            ],
            "quarry_king": [
                461, 461, 461, 461, 461, 461, 461, 461, 461, 461, 461, 461, 461, 461, 461, 461, 461, 461, 461, 461, 539, 553,
                580, 580, 905, 908, 1_231, 1_231, 1_675, 1_675, 2_546, 2_546, 2_759, 3_358
            ],
            "reeve": [
                2_180, 2_180, 2_180, 2_180, 2_180, 2_180, 2_180, 2_180, 2_180, 2_180, 2_180, 2_180, 2_180, 2_180, 2_180, 2_180,
                2_180, 2_180, 2_180, 2_180, 2_180, 2_180, 2_180, 2_180, 2_180, 2_180, 2_180, 2_180, 2_180, 2_180, 2_180, 2_442,
                2_621, 3_290
            ],
            "warden": [
                67, 67, 67, 67, 67, 67, 67, 67, 103, 103, 240, 240, 245, 245, 326, 326, 500, 497, 494, 477, 461, 452, 774, 774,
                789, 794, 1_011, 1_011, 1_483, 1_483, 2_067, 2_067, 2_324, 2_864
            ]
        ],
        formerSelfHitPointsPercent: [
            233, 208, 141, 166, 152, 152, 139, 114, 103, 98, 172, 157, 159, 157, 213, 206, 197, 192, 192, 186, 180, 166, 213,
            201, 206, 201, 223, 213, 208, 203, 266, 257, 238, 230
        ],
        formerSelfSteadyPercent: 115, formerSelfOpeningShare: 75, formerSelfSteadyShare: 60,
        formerSelfPercentPerLevelAhead: 4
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
        let kinds = row(heaviestBlow, at: traveller) * (species.isBoss ? 100 : lesserHeaviestPercent) / 100
        let heaviest = max(2, kinds * (heaviestPercent[species.id.rawValue] ?? 100) / 100)
        let ordinary = max(1, heaviest * (species.isBoss ? bossOrdinaryPercent : lesserOrdinaryPercent) / 100)
        let heavyIndex = species.heaviestMoveIndex
        let second = row(secondBlowPercent, at: traveller)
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
            pattern: .heaviestFirstThenEvery(rounds: rounds),
            secondBlowPercent: species.isBoss && second > 100 ? second : nil
        )
    }

    /// `species` is `former` with every figure of that day. Its blows are
    /// measured on a body like its own, so its armour and its weapon both count.
    func meeting(_ former: FormerSelf, as species: Species, rules: CombatRules) -> Species {
        let own = former.character
        let level = (species.maxHit + species.accuracy + species.defence) / 3
        let lost = max(0, former.totalLevel - former.totalLevelNow)
        let standing = min(200, 100 + lost * formerSelfPercentPerLevelAhead / Skill.allCases.count)
        let block = FightHand.blockValue(defence: own.defence, armourDefence: former.armourDefence, rules: rules)
        let arithmetic = DamageArithmetic(rules: rules)
        /// The top of `power` on a body like its own, with no critical.
        func does(_ power: Int, _ move: EnemyMove) -> Int {
            arithmetic.damage(
                power: power, attackerMaxHit: move.maxHit ?? species.maxHit, multipliersPercent: [100],
                variancePercent: DamageArithmetic.topVariancePercent, critical: false,
                defenderRating: own.defence + former.armourDefence)
        }
        func atMost(_ most: Int, _ power: Int, _ move: EnemyMove) -> Int {
            let top = does(power, move)
            return top > most ? max(1, power * most / top) : power
        }
        // Block costs its Stamina out of what comes back each turn. A blow this
        // heavy takes as much from whoever hides as from whoever strikes back.
        let worthMeeting = block * own.staminaRegen / max(1, rules.blockStaminaCost)
        let opening = species.heaviestMoveIndex
        // It has two blows, the opening one and the steady one. Where the steady
        // one is too light, both are raised alike.
        let steady = species.moves.indices.first { $0 != opening } ?? opening
        let light = does(species.moves[steady].power, species.moves[steady])
        let raised = max(worthMeeting, light)
        let powers: [Int] = species.moves.indices.map { index in
            let move = species.moves[index]
            let power = max(1, move.power * raised / max(1, light))
            return index == opening
                ? atMost(own.hitPoints * formerSelfOpeningShare / 100 + block, power, move)
                : atMost(own.hitPoints * formerSelfSteadyShare / 100, power * formerSelfSteadyPercent / 100, move)
        }
        let hitPoints = species.hitPoints * row(formerSelfHitPointsPercent, at: level) / 100
        return species.with(
            maxHit: species.maxHit, accuracy: species.accuracy, defence: species.defence,
            hitPoints: max(1, hitPoints * standing / 100),
            moves: zip(species.moves, powers).map { move, power in
                EnemyMove(name: move.name, power: max(1, power * standing / 100), tell: move.tell, maxHit: move.maxHit)
            },
            pattern: species.pattern
        )
    }

    /// Past the last level the last line runs on; below the first it is level.
    func row(_ values: [Int], at level: Int) -> Int {
        guard level > rowLevels[0] else { return values[0] }
        let upper = rowLevels.indices.dropFirst().first { level <= rowLevels[$0] } ?? rowLevels.count - 1
        let (low, high) = (rowLevels[upper - 1], rowLevels[upper])
        return values[upper - 1] + (values[upper] - values[upper - 1]) * (level - low) / (high - low)
    }
}

private extension Species {
    func with(
        maxHit: Int, accuracy: Int, defence: Int, hitPoints: Int, moves: [EnemyMove], pattern: EnemyPattern,
        secondBlowPercent: Int? = nil
    ) -> Species {
        Species(
            id: id, name: name, kind: kind, tier: tier, biomes: biomes, lean: lean, weakness: weakness,
            resistances: resistances, maxHit: maxHit, accuracy: accuracy, defence: defence, hitPoints: hitPoints,
            moves: moves, pattern: pattern, escapeThreshold: escapeThreshold, art: art, drops: drops,
            isBoss: isBoss, armourDefence: armourDefence, secondBlowPercent: secondBlowPercent
        )
    }
}
