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
    /// with no Block up (`Species.secondBlowPercent`). By level, because the
    /// levels are where a stranger to the boss has too easy a time of it:
    /// from 40 a prayer names its weakness, and from 33 enough Stamina comes
    /// back to answer every blow that is seen coming.
    var secondBlowPercent: [Int]
    /// Each creature's hit points. A row of its own, because what the shop sells
    /// against its weakness steps at levels of its own: one row for all of them
    /// made a creature a gift at one level and a wall at the next.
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
            250, 250, 250, 250, 250, 250, 250, 250, 250, 250, 250, 250, 250, 250, 250, 250, 300, 300, 300, 450, 450, 450, 450,
            450, 450, 450, 450, 450, 250, 250, 250, 250, 250, 250
        ],
        hitPoints: [
            "anvil": [
                101, 101, 101, 101, 101, 101, 101, 101, 149, 163, 204, 205, 378, 396, 509, 510, 746, 746, 746, 746, 746, 750,
                788, 812, 1_203, 1_221, 1_541, 1_594, 2_005, 2_063, 3_129, 3_174, 3_586, 3_723
            ],
            "warden": [
                80, 80, 80, 80, 80, 80, 80, 80, 109, 117, 247, 247, 256, 256, 318, 319, 480, 480, 480, 480, 480, 481, 774, 786,
                789, 806, 1_068, 1_093, 1_379, 1_398, 1_952, 2_004, 2_273, 2_565
            ],
            "ash_king": [
                538, 538, 538, 538, 538, 538, 538, 538, 538, 538, 538, 538, 538, 538, 538, 538, 538, 538, 538, 538, 622, 627,
                683, 693, 734, 738, 1_470, 1_520, 1_984, 2_053, 2_774, 2_818, 3_227, 3_756
            ],
            "cairn_wight": [
                417, 417, 417, 417, 417, 417, 417, 417, 417, 417, 417, 417, 417, 417, 417, 417, 417, 417, 417, 417, 501, 507,
                533, 554, 836, 849, 1_032, 1_071, 1_410, 1_442, 2_030, 2_060, 2_365, 2_583
            ],
            "reeve": [
                2_041, 2_041, 2_041, 2_041, 2_041, 2_041, 2_041, 2_041, 2_041, 2_041, 2_041, 2_041, 2_041, 2_041, 2_041, 2_041,
                2_041, 2_041, 2_041, 2_041, 2_041, 2_041, 2_041, 2_041, 2_041, 2_041, 2_041, 2_041, 2_041, 2_041, 2_041, 2_286,
                2_640, 3_035
            ],
            "pale_hart": [
                1_842, 1_842, 1_842, 1_842, 1_842, 1_842, 1_842, 1_842, 1_842, 1_842, 1_842, 1_842, 1_842, 1_842, 1_842, 1_842,
                1_842, 1_842, 1_842, 1_842, 1_842, 1_842, 1_842, 1_842, 1_842, 1_842, 1_842, 1_842, 1_842, 1_842, 1_842, 2_125,
                2_410, 2_974
            ],
            "moss_witch": [
                103, 103, 103, 103, 103, 103, 103, 103, 139, 156, 167, 168, 257, 265, 460, 463, 662, 662, 662, 662, 662, 662,
                715, 715, 760, 774, 1_470, 1_520, 1_984, 2_053, 2_774, 2_818, 3_227, 3_756
            ],
            "quarry_king": [
                471, 471, 471, 471, 471, 471, 471, 471, 471, 471, 471, 471, 471, 471, 471, 471, 471, 471, 471, 471, 559, 565,
                611, 611, 956, 1_003, 1_172, 1_220, 1_553, 1_583, 2_357, 2_410, 2_779, 3_143
            ],
            "drowned_abbot": [
                1_670, 1_670, 1_670, 1_670, 1_670, 1_670, 1_670, 1_670, 1_670, 1_670, 1_670, 1_670, 1_670, 1_670, 1_670, 1_670,
                1_670, 1_670, 1_670, 1_670, 1_670, 1_670, 1_670, 1_670, 1_670, 1_670, 1_670, 1_670, 1_670, 1_670, 1_670, 1_970,
                2_251, 2_520
            ],
            "moor_bandit": [
                83, 96, 106, 106, 119, 125, 135, 151, 152, 158, 196, 196, 343, 360, 437, 451, 609, 623, 627, 627, 631, 634,
                668, 692, 1_041, 1_041, 1_267, 1_317, 1_378, 1_551, 2_418, 2_448, 2_768, 2_827
            ],
            "bog_zombie": [
                55, 66, 76, 77, 105, 123, 128, 128, 131, 140, 145, 145, 234, 243, 425, 430, 583, 583, 593, 593, 602, 604, 653,
                654, 696, 701, 1_296, 1_339, 1_350, 1_523, 2_421, 2_691, 3_019, 3_283
            ],
            "grove_sprite": [
                49, 51, 53, 55, 126, 130, 143, 171, 173, 178, 178, 181, 281, 281, 363, 368, 503, 503, 508, 508, 508, 510, 550,
                550, 864, 874, 1_046, 1_086, 1_312, 1_372, 2_144, 2_186, 2_440, 2_550
            ],
            "quarry_ghoul": [
                425, 425, 425, 425, 425, 425, 425, 425, 425, 425, 425, 425, 425, 425, 425, 425, 425, 425, 425, 425, 506, 509,
                857, 869, 884, 904, 1_147, 1_179, 1_433, 1_453, 2_130, 2_185, 2_460, 2_482
            ],
            "dark_wizard": [
                485, 485, 485, 485, 485, 485, 485, 485, 485, 485, 485, 485, 485, 485, 485, 485, 485, 485, 485, 485, 575, 578,
                993, 1_003, 1_003, 1_012, 1_202, 1_292, 1_568, 1_586, 2_149, 2_199, 2_571, 2_767
            ],
            "fell_wolf": [
                502, 502, 502, 502, 502, 502, 502, 502, 502, 502, 502, 502, 502, 502, 502, 502, 502, 502, 502, 502, 587, 599,
                661, 661, 724, 724, 1_337, 1_385, 1_616, 1_693, 2_346, 2_378, 2_692, 2_830
            ],
            "iron_golem": [
                1_850, 1_850, 1_850, 1_850, 1_850, 1_850, 1_850, 1_850, 1_850, 1_850, 1_850, 1_850, 1_850, 1_850, 1_850, 1_850,
                1_850, 1_850, 1_850, 1_850, 1_850, 1_850, 1_850, 1_850, 1_850, 1_850, 1_850, 1_850, 1_850, 1_850, 1_850, 1_904,
                2_153, 2_315
            ],
            "drowned_knight": [
                1_952, 1_952, 1_952, 1_952, 1_952, 1_952, 1_952, 1_952, 1_952, 1_952, 1_952, 1_952, 1_952, 1_952, 1_952, 1_952,
                1_952, 1_952, 1_952, 1_952, 1_952, 1_952, 1_952, 1_952, 1_952, 1_952, 1_952, 1_952, 1_952, 1_952, 1_952, 2_164,
                2_448, 2_554
            ],
            "hart_stalker": [
                2_232, 2_232, 2_232, 2_232, 2_232, 2_232, 2_232, 2_232, 2_232, 2_232, 2_232, 2_232, 2_232, 2_232, 2_232, 2_232,
                2_232, 2_232, 2_232, 2_232, 2_232, 2_232, 2_232, 2_232, 2_232, 2_232, 2_232, 2_232, 2_232, 2_232, 2_232, 2_566,
                2_877, 3_002
            ]
        ],
        formerSelfHitPointsPercent: [
            254, 195, 170, 161, 159, 141, 124, 119, 97, 92, 163, 154, 159, 147, 206, 192, 190, 188, 184, 190, 176, 165, 210,
            199, 203, 199, 218, 208, 203, 199, 260, 254, 235, 228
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
            secondBlowPercent: species.isBoss ? row(secondBlowPercent, at: traveller) : nil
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
