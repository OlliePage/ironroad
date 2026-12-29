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
    /// catalogues would then play one fight two ways.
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
            1, 4, 5, 6, 9, 10, 15, 19, 20, 24, 25, 29, 30, 32, 33, 34, 35, 40, 45, 49, 50, 54, 55, 59, 60, 65, 66, 69, 70, 75,
            98, 99
        ],
        heaviestBlow: [
            36, 43, 46, 48, 53, 55, 59, 62, 85, 97, 100, 112, 115, 121, 124, 127, 130, 145, 160, 172, 175, 187, 190, 202, 205,
            220, 223, 232, 235, 250, 319, 322
        ],
        lesserHeaviestPercent: 85, heaviestPercent: ["anvil": 80, "bog_zombie": 88],
        bossOrdinaryPercent: 16, lesserOrdinaryPercent: 25, lesserHeavyEvery: 3,
        hitPoints: [
            "anvil": [
                106, 106, 106, 106, 106, 106, 148, 166, 209, 210, 418, 418, 516, 516, 754, 754, 754, 754, 754, 754, 776, 776,
                1_176, 1_176, 1_528, 1_528, 1_930, 1_930, 3_138, 3_138, 3_138, 3_693
            ],
            "warden": [
                79, 79, 79, 79, 79, 79, 111, 119, 259, 259, 262, 262, 353, 353, 497, 497, 497, 497, 497, 497, 751, 751, 773,
                773, 1_052, 1_052, 1_356, 1_356, 2_084, 2_084, 2_084, 2_361
            ],
            "ash_king": [
                576, 576, 576, 576, 576, 576, 576, 576, 576, 576, 576, 576, 576, 576, 576, 576, 576, 576, 666, 666, 666, 666,
                716, 716, 1_587, 1_587, 2_008, 2_008, 3_204, 3_204, 3_204, 3_321
            ],
            "cairn_wight": [
                449, 449, 449, 449, 449, 449, 449, 449, 449, 449, 449, 449, 449, 449, 449, 449, 449, 449, 516, 516, 517, 517,
                794, 794, 1_078, 1_078, 1_389, 1_389, 2_156, 2_156, 2_156, 2_455
            ],
            "reeve": [
                2_238, 2_238, 2_238, 2_238, 2_238, 2_238, 2_238, 2_238, 2_238, 2_238, 2_238, 2_238, 2_238, 2_238, 2_238, 2_238,
                2_238, 2_238, 2_238, 2_238, 2_238, 2_238, 2_238, 2_238, 2_238, 2_238, 2_238, 2_238, 2_238, 2_347, 2_347, 2_667
            ],
            "pale_hart": [
                2_016, 2_016, 2_016, 2_016, 2_016, 2_016, 2_016, 2_016, 2_016, 2_016, 2_016, 2_016, 2_016, 2_016, 2_016, 2_016,
                2_016, 2_016, 2_016, 2_016, 2_016, 2_016, 2_016, 2_016, 2_016, 2_016, 2_016, 2_016, 2_016, 2_198, 2_198, 2_582
            ],
            "moss_witch": [
                99, 99, 99, 99, 99, 99, 149, 159, 159, 159, 268, 268, 491, 491, 685, 685, 685, 685, 685, 685, 685, 685, 745,
                745, 1_587, 1_587, 2_008, 2_008, 3_204, 3_204, 3_204, 3_321
            ],
            "quarry_king": [
                493, 493, 493, 493, 493, 493, 493, 493, 493, 493, 493, 493, 493, 493, 493, 493, 493, 493, 562, 562, 562, 562,
                939, 939, 1_202, 1_202, 1_510, 1_510, 2_476, 2_476, 2_476, 2_766
            ],
            "drowned_abbot": [
                1_936, 1_936, 1_936, 1_936, 1_936, 1_936, 1_936, 1_936, 1_936, 1_936, 1_936, 1_936, 1_936, 1_936, 1_936, 1_936,
                1_936, 1_936, 1_936, 1_936, 1_936, 1_936, 1_936, 1_936, 1_936, 1_936, 1_936, 1_936, 1_936, 2_108, 2_108, 2_333
            ],
            "moor_bandit": [
                71, 87, 108, 121, 123, 127, 129, 140, 180, 180, 324, 324, 429, 429, 608, 608, 608, 608, 608, 608, 614, 614,
                944, 944, 1_221, 1_221, 1_547, 1_547, 2_556, 2_556, 2_556, 2_594
            ],
            "bog_zombie": [
                47, 53, 90, 98, 98, 99, 106, 115, 132, 133, 225, 225, 422, 422, 574, 574, 574, 574, 574, 574, 589, 589, 661,
                661, 1_256, 1_256, 1_609, 1_609, 2_619, 2_619, 2_619, 2_619
            ],
            "grove_sprite": [
                42, 48, 113, 126, 143, 159, 159, 168, 175, 175, 270, 270, 343, 343, 493, 494, 494, 508, 508, 508, 508, 508,
                777, 777, 938, 986, 1_277, 1_277, 2_028, 2_028, 2_028, 2_302
            ],
            "quarry_ghoul": [
                416, 416, 416, 416, 416, 416, 416, 416, 416, 416, 416, 416, 416, 416, 416, 416, 416, 416, 455, 455, 815, 815,
                848, 848, 1_065, 1_081, 1_398, 1_398, 2_189, 2_189, 2_189, 2_189
            ],
            "dark_wizard": [
                474, 474, 474, 474, 474, 474, 474, 474, 474, 474, 474, 474, 474, 474, 474, 474, 474, 474, 552, 552, 952, 952,
                979, 979, 1_214, 1_214, 1_546, 1_546, 2_540, 2_540, 2_540, 2_540
            ],
            "fell_wolf": [
                494, 494, 494, 494, 494, 494, 494, 494, 494, 494, 494, 494, 494, 494, 494, 494, 494, 494, 574, 574, 590, 590,
                638, 638, 1_248, 1_248, 1_570, 1_570, 2_633, 2_633, 2_633, 2_753
            ],
            "iron_golem": [
                1_659, 1_659, 1_659, 1_659, 1_659, 1_659, 1_659, 1_659, 1_659, 1_659, 1_659, 1_659, 1_659, 1_659, 1_659, 1_659,
                1_659, 1_659, 1_659, 1_659, 1_659, 1_659, 1_659, 1_659, 1_659, 1_659, 1_659, 1_659, 1_659, 1_908, 1_908, 1_971
            ],
            "drowned_knight": [
                1_777, 1_777, 1_777, 1_777, 1_777, 1_777, 1_777, 1_777, 1_777, 1_777, 1_777, 1_777, 1_777, 1_777, 1_777, 1_777,
                1_777, 1_777, 1_777, 1_777, 1_777, 1_777, 1_777, 1_777, 1_777, 1_777, 1_777, 1_777, 1_777, 2_122, 2_122, 2_270
            ],
            "hart_stalker": [
                2_449, 2_449, 2_449, 2_449, 2_449, 2_449, 2_449, 2_449, 2_449, 2_449, 2_449, 2_449, 2_449, 2_449, 2_449, 2_449,
                2_449, 2_449, 2_449, 2_449, 2_449, 2_449, 2_449, 2_449, 2_449, 2_449, 2_449, 2_449, 2_449, 2_621, 2_621, 2_751
            ]
        ],
        formerSelfHitPointsPercent: [
            265, 135, 135, 130, 120, 105, 95, 95, 160, 150, 150, 145, 200, 190, 190, 185, 185, 175, 170, 160, 190, 185, 185,
            180, 200, 190, 190, 185, 260, 250, 230, 220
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
            pattern: .heaviestFirstThenEvery(rounds: rounds)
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
    func with(maxHit: Int, accuracy: Int, defence: Int, hitPoints: Int, moves: [EnemyMove], pattern: EnemyPattern) -> Species {
        Species(
            id: id, name: name, kind: kind, tier: tier, biomes: biomes, lean: lean, weakness: weakness,
            resistances: resistances, maxHit: maxHit, accuracy: accuracy, defence: defence, hitPoints: hitPoints,
            moves: moves, pattern: pattern, escapeThreshold: escapeThreshold, art: art, drops: drops,
            isBoss: isBoss, armourDefence: armourDefence
        )
    }
}
