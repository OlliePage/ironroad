import Foundation
import Testing

@testable import IronroadCore

@Suite("Max Hit")
struct MaxHitTests {
    static let anvil = SpeciesRegistry.species("anvil")!
    static let met = AuraSight.sight(prayerLevel: 1, revealState: .encountered)
    static let unmet = AuraSight.sight(prayerLevel: 1, revealState: .undiscovered)

    @Test("Your Max Hit is your best attack's ceiling against the creature, from each attack's own figure")
    func playerCeiling() throws {
        var levels = Dictionary(uniqueKeysWithValues: Skill.allCases.map { ($0, 20) })
        levels[.chest] = 60
        levels[.triceps] = 60
        let hands = CombatStatistics.project(levelsBySkill: levels, weapon: nil, rules: .v3)
        #expect(hands.maxHitByAttack == [60, 20])

        // Punch and Kick are both crush; the Anvil is weak to crush.
        let arithmetic = DamageArithmetic(rules: .v3)
        let multipliers = arithmetic.characterMultipliersPercent(
            effectivenessPercent: CombatRules.v3.superEffectivePercent, strengthBuffPercent: 0
        )
        func top(_ maxHit: Int, critical: Bool) -> Int {
            arithmetic.damage(power: CombatRules.v3.unarmedPower, attackerMaxHit: maxHit, multipliersPercent: multipliers,
                              variancePercent: DamageArithmetic.topVariancePercent, critical: critical, defenderRating: 0)
        }
        let ceiling = MaxHit.playerCeiling(character: hands, weapon: nil, against: Self.anvil, sight: Self.met, rules: .v3)
        #expect(ceiling.maximum == top(60, critical: true))
        #expect(ceiling.withoutCritical == top(60, critical: false))
        // Chest and triceps (Punch) sit apart from the other nine, so the
        // mean of all eleven (27) gives a different ceiling from Punch's 60.
        #expect(hands.maxHit == 27)
        #expect(ceiling.maximum != top(hands.maxHit, critical: true), "v3 read the single maxHit")

        let unknown = MaxHit.playerCeiling(character: hands, weapon: nil, against: Self.anvil, sight: Self.unmet, rules: .v3)
        #expect(unknown.maximum < ceiling.maximum, "an undiscovered creature's weakness must not show through")

        let v2 = CombatStatistics.project(levelsBySkill: levels, weapon: nil, rules: .v2)
        #expect(MaxHit.playerCeiling(character: v2, weapon: nil, against: Self.anvil, sight: Self.met, rules: .v2).maximum
            == top(v2.maxHit, critical: true))
    }

    /// The Anvil is weak to crush (Punch and Kick) and resists slash (the
    /// axe). At a scaling stat of 20, worked by hand under v6, each step truncated:
    /// a Kick of power 4 is 6, and 9 against the weakness, so 9 and 13 with a
    /// critical; a Cleave of power 11 is 17, and 8 when resisted, so 25 and 12.
    @Test("Your Max Hit counts the weakness and the resistances only once the trait line shows them",
          arguments: [
            (prayer: 39, state: RevealState.undiscovered, hands: 9, axe: 25),
            (prayer: 40, state: .undiscovered, hands: 13, axe: 25),
            (prayer: 59, state: .undiscovered, hands: 13, axe: 25),
            (prayer: 60, state: .undiscovered, hands: 13, axe: 12),
            (prayer: 1, state: .encountered, hands: 13, axe: 12)
          ])
    func playerCeilingFollowsSight(prayer: Int, state: RevealState, hands: Int, axe: Int) {
        let character = CombatStatistics(
            maxHit: 20, accuracy: 20, defence: 20, hitPoints: 100,
            stamina: 10, staminaRegen: 2, escape: 20, prayer: prayer, chi: 10, maxHitByAttack: [20, 20]
        )
        let sight = AuraSight.sight(prayerLevel: character.prayer, revealState: state)
        #expect(MaxHit.playerCeiling(character: character, weapon: nil, against: Self.anvil, sight: sight, rules: .v6)
            .maximum == hands)
        #expect(MaxHit.playerCeiling(character: character, weapon: "wood_axe", against: Self.anvil, sight: sight, rules: .v6)
            .maximum == axe)
    }

    @Test("The design's worked check: Anvil Hammerfall tops out at 28, or 42 with a critical")
    func workedCheck() throws {
        let hammerfall = try #require(Self.anvil.moves.first { $0.name == "Hammerfall" })
        let ceiling = MaxHit.ceiling(of: hammerfall, species: Self.anvil, rules: .v6)
        #expect(ceiling.withoutCritical == 28)
        #expect(ceiling.maximum == 42)
        #expect(ceiling.rulesVersion == CombatRules.v6.schemaVersion)
        #expect(ceiling.hits == 1)
        #expect(ceiling.condition == nil)
    }

    @Test("Under v7 a heavy move's ceiling is what it does with no Block up, and says so; a lighter move's is as it was")
    func unguardedCeiling() {
        for species in SpeciesRegistry.all {
            let heavy = species.moves[species.heaviestMoveIndex]
            for move in species.moves {
                let before = MaxHit.ceiling(of: move, species: species, rules: .v6)
                let now = MaxHit.ceiling(of: move, species: species, rules: .v7)
                // Before defence only one step of the lighter one cuts anything, so it is as it was.
                let least = before.withoutCritical * (move == heavy ? 3 : 1)
                #expect((least...(move == heavy ? least + 2 : least)).contains(now.withoutCritical),
                        "\(species.id.rawValue) \(move.name)")
                #expect(now.condition == (move == heavy ? "unguarded" : nil), "\(species.id.rawValue) \(move.name)")
            }
            #expect(MaxHit.ceiling(of: species, rules: .v7).condition == "unguarded")
        }
    }

    @Test("Up to v6 each step truncates in the engine's order, so a critical scales the already rounded hit; v7 truncates once")
    func rounding() {
        // 13 × (100 + 20 × 3) / 100 = 20.8, truncated to 20, and 20 × 150 / 100 = 30.
        // Carrying the fraction through gives 31.2.
        let ceiling = MaxHit.ceiling(power: 13, attackerMaxHit: 20, attackerAccuracy: 20, rules: .v6)
        #expect(ceiling.withoutCritical == 20)
        #expect(ceiling.maximum == 30)
        let once = MaxHit.ceiling(power: 13, attackerMaxHit: 20, attackerAccuracy: 20, rules: .v7)
        #expect(once.withoutCritical == 20)
        #expect(once.maximum == 31)
    }

    /// 7 × (100 + 23 × 3) / 100 is 11.83, against a weakness 17.745, and against
    /// defence 18 it is 15.03. Cut at each step it is 11, 16 and 13, and a level
    /// more made it 12, 18 and 15: three levels of nothing and then all at once.
    @Test("Under v7 a level gained is felt when it is gained, and a hit is never below one")
    func everyLevelCounts() {
        func hit(_ level: Int, _ rules: CombatRules) -> Int {
            DamageArithmetic(rules: rules).damage(
                power: 7, attackerMaxHit: level, multipliersPercent: [150, 100], variancePercent: 100,
                critical: false, defenderRating: 18)
        }
        #expect([20, 21, 22, 23, 24].map { hit($0, .v6) } == [13, 13, 13, 13, 15])
        #expect([20, 21, 22, 23, 24].map { hit($0, .v7) } == [14, 14, 14, 15, 15])
        let nothing = DamageArithmetic(rules: .v7).damage(
            power: 1, attackerMaxHit: 1, multipliersPercent: [50, 100], variancePercent: 85, critical: false, defenderRating: 99)
        #expect(nothing == 1)
    }

    @Test("An attacker with no chance of a critical has no ceiling above its ordinary hit")
    func noCriticalChance() {
        let rules = CombatRules(critBasePercent: 0)
        let ceiling = MaxHit.ceiling(power: 14, attackerMaxHit: 34, attackerAccuracy: 0, rules: rules)
        #expect(ceiling.withoutCritical == 28)
        #expect(ceiling.maximum == 28)
    }

    @Test("A creature's ceiling is the highest of its moves'")
    func creatureCeiling() {
        for species in SpeciesRegistry.all {
            let moves = species.moves.map { MaxHit.ceiling(of: $0, species: species) }
            let creature = MaxHit.ceiling(of: species)
            #expect(creature.maximum == moves.map(\.maximum).max(), "\(species.id.rawValue)")
            #expect(creature.withoutCritical == moves.map(\.withoutCritical).max(), "\(species.id.rawValue)")
        }
    }

    /// Defence 0, no armour and no Block: nothing stands between the enemy's
    /// arithmetic and the resolved damage, so a resolved hit is directly
    /// comparable with the ceiling. Enough hit points that no fight ends.
    static func defenceless(against species: Species, seed: UInt64) -> FightInput {
        FightInput(
            character: CombatStatistics(
                maxHit: 1, accuracy: 1, defence: 0, hitPoints: 1_000_000,
                stamina: 10, staminaRegen: 2, escape: 1, prayer: 1, chi: 0, maxHitByAttack: [1, 1],
                highestLifting: 1
            ),
            weapon: nil, armourDefence: 0, prayersUnlocked: [], bag: [],
            speciesID: species.id, seed: seed, rulesVersion: CombatRules.v6.schemaVersion
        )
    }

    private struct Observed {
        var lowest = Int.max
        var highest = Int.min
        mutating func record(_ damage: Int) {
            lowest = min(lowest, damage)
            highest = max(highest, damage)
        }
    }

    @Test("Resolved enemy hits never pass the ceiling, and reach both ends of the roll with and without a critical")
    func resolvedDamage() throws {
        let rules = CombatRules.v6
        let arithmetic = DamageArithmetic(rules: rules)
        for species in SpeciesRegistry.all {
            var observed: [String: Observed] = [:]
            func key(_ move: String, _ critical: Bool) -> String { "\(move)|\(critical)" }
            func expected(_ move: EnemyMove, variance: Int, critical: Bool) -> Int {
                arithmetic.damage(
                    power: move.power, attackerMaxHit: species.maxHit,
                    multipliersPercent: arithmetic.enemyMultipliersPercent(defenceBuffPercent: 0),
                    variancePercent: variance, critical: critical, defenderRating: 0
                )
            }
            func reachedEveryEndpoint() -> Bool {
                species.moves.allSatisfy { move in
                    [false, true].allSatisfy { critical in
                        guard let seen = observed[key(move.name, critical)] else { return false }
                        return seen.lowest == expected(move, variance: rules.varianceFloorPercent, critical: critical)
                            && seen.highest == expected(move, variance: DamageArithmetic.topVariancePercent, critical: critical)
                    }
                }
            }
            var seed: UInt64 = 0
            while !reachedEveryEndpoint() {
                try #require(seed < 2_000, "\(species.id.rawValue) never reached every endpoint")
                var state = try FightState(input: Self.defenceless(against: species, seed: seed), rules: rules)
                for _ in 0..<60 {
                    for event in try state.apply(.endTurn) {
                        guard case .attacked(.enemy, let name, true, let damage, let critical, _) = event else { continue }
                        let move = try #require(species.moves.first { $0.name == name })
                        let ceiling = MaxHit.ceiling(of: move, species: species, rules: rules)
                        #expect(damage <= (critical ? ceiling.maximum : ceiling.withoutCritical),
                                "\(species.id.rawValue) \(name) hit \(damage)")
                        observed[key(name, critical), default: Observed()].record(damage)
                    }
                }
                seed += 1
            }
            for move in species.moves {
                let ceiling = MaxHit.ceiling(of: move, species: species, rules: rules)
                #expect(observed[key(move.name, false)]?.highest == ceiling.withoutCritical)
                #expect(observed[key(move.name, true)]?.highest == ceiling.maximum)
            }
        }
    }

    @Test("Computing ceilings draws nothing: the golden fight's stream and fingerprint are untouched")
    func noDraws() throws {
        let input = FightEngineTests.goldenInput
        let plays = try FightEngineTests.attackOnly(input)
        let everyState = SpeciesRegistry.all.map {
            SpeciesRecordCounts(speciesID: $0.id, fought: 9, killed: 9, killedYou: 0, dropsSeen: [])
        }
        var computing = try FightState(input: input)
        var untouched = computing
        for play in plays {
            if let intent = computing.intent {
                _ = MaxHit.ceiling(of: computing.species.moves[intent], species: computing.species)
            }
            _ = MaxHit.ceiling(of: computing.species)
            _ = Compendium.build(records: everyState)
            try computing.apply(play)
            try untouched.apply(play)
            #expect(computing == untouched)
        }
        #expect(try FightEngine.run(input: input, plays: computing.plays).fingerprint()
            == FightEngineTests.goldenFingerprint)
    }
}
