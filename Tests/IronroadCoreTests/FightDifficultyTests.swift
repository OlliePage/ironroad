import Foundation
import Testing

@testable import IronroadCore

/// How often a fight is won under rules v7, and the test that keeps it so
/// (docs/product/2026-12-29-how-hard-a-fight-is.md). The targets are Claude's.
///
/// Every fight has a fixed seed and is played by the engine itself, so a share
/// here moves only when a rule, a creature, a player or the shop's gear does.
/// `theShopsKit` says which piece, when it is the gear.
@Suite("How hard a fight is")
struct FightDifficultyTests {
    static let rules = CombatRules.v7
    static let levels = [10, 30, 50, 70, 90]
    static let bosses = SpeciesRegistry.all.filter(\.isBoss)
    static let lesser = SpeciesRegistry.all.filter { !$0.isBoss }
    static let seeds: ClosedRange<UInt64> = 1...12
    /// Levels a skill lost since the former self, for a player gone soft.
    static let softness = 3

    /// The levels at which a creature is met: its own and every later one.
    static func levelsMet(_ species: Species) -> [Int] {
        levels.filter { $0 >= CreatureStrength.v7.ownLevel(of: species) }
    }

    /// Every fight of one kind of player against some creatures.
    static func pool(
        _ player: FightPlayer, _ species: [Species], levels: [Int]? = nil, kit: FightPlayer.Kit = .shop
    ) throws -> (all: FightPlayer.Tally, each: [String: FightPlayer.Tally]) {
        var all = FightPlayer.Tally()
        var each: [String: FightPlayer.Tally] = [:]
        for creature in species {
            for level in levels ?? levelsMet(creature) {
                let tally = try player.meets(.creature(creature), level: level, seeds: seeds, rules: rules, kit: kit)
                each[creature.id.rawValue] = (each[creature.id.rawValue] ?? .init()) + tally
                all = all + tally
            }
        }
        return (all, each)
    }

    static func formerSelf(_ player: FightPlayer, ahead: Int) throws -> FightPlayer.Tally {
        try levels.map {
            try player.meets(.formerSelf(ahead: ahead), level: $0, seeds: seeds, rules: rules)
        }.reduce(.init(), +)
    }

    @Test("Careless play loses to everything, the smallest creature too, at every level: one win in a hundred at most",
          arguments: SpeciesRegistry.all)
    func carelessLoses(species: Species) throws {
        for level in CreatureStrength.v7.rowLevels where level >= CreatureStrength.v7.ownLevel(of: species) {
            let tally = try FightPlayer.careless.meets(.creature(species), level: level, seeds: 1...100, rules: Self.rules)
            #expect(tally.share <= 0.01, "level \(level): \(tally.wins) of \(tally.fights)")
        }
    }

    @Test("Nor does the best gear there is save it")
    func carelessLosesInTheBestGear() throws {
        let (all, each) = try Self.pool(.careless, SpeciesRegistry.all, kit: .best)
        let won = each.filter { $0.value.wins > 0 }.map { "\($0.key) \($0.value.wins)" }.sorted()
        #expect(all.share <= 0.01, "\(all.wins) of \(all.fights), \(won)")
        #expect(try Self.formerSelf(.careless, ahead: -Self.softness).share <= 0.01)
    }

    @Test("Careful play loses the first meeting with a boss about nine times in ten")
    func firstMeeting() throws {
        // Nobody is a stranger to who they were, so a former self is not here.
        let all = try Self.pool(.first, Self.bosses).all
        #expect((0.03...0.20).contains(all.share), "\(all.wins) of \(all.fights)")
    }

    @Test("Careful play wins about half once a boss's blows are known, and no boss is a gift or a wall")
    func knownBoss() throws {
        var (all, each) = try Self.pool(.tenth, Self.bosses)
        let formerSelf = try Self.formerSelf(.tenth, ahead: 0)
        each[FormerSelf.speciesID.rawValue] = formerSelf
        all = all + formerSelf
        #expect((0.38...0.62).contains(all.share), "\(all.wins) of \(all.fights)")
        for (id, tally) in each {
            #expect((0.25...0.75).contains(tally.share), "\(id): \(tally.wins) of \(tally.fights)")
            #expect((4...12).contains(tally.averageTurns), "\(id): \(tally.averageTurns) turns")
        }
    }

    @Test("An ordinary creature beats a careful player who knows it about one time in four")
    func ordinaryCreature() throws {
        let (all, each) = try Self.pool(.tenth, Self.lesser)
        #expect((0.63...0.87).contains(all.share), "\(all.wins) of \(all.fights)")
        for (id, tally) in each {
            #expect((0.50...0.95).contains(tally.share), "\(id): \(tally.wins) of \(tally.fights)")
        }
    }

    @Test("Eighty levels over the smallest creatures is not safe")
    func overLevelled() throws {
        let all = try Self.pool(.tenth, Self.lesser.filter { $0.tier == 1 }, levels: [90]).all
        #expect(all.share <= 0.95, "\(all.wins) of \(all.fights)")
    }

    @Test("Who you were thrashes you once you have gone soft, and falls to you once you are stronger and play well")
    func formerSelf() throws {
        let soft = try Self.formerSelf(.tenth, ahead: Self.softness)
        let even = try Self.formerSelf(.tenth, ahead: 0)
        let stronger = try Self.formerSelf(.tenth, ahead: -Self.softness)
        #expect(soft.share <= 0.15, "soft: \(soft.wins) of \(soft.fights)")
        #expect(stronger.share >= 0.75, "stronger: \(stronger.wins) of \(stronger.fights)")
        #expect(soft.share < even.share && even.share < stronger.share)
        // Whoever knows it does no worse than a stranger, but for the luck of sixty fights.
        #expect(try Self.formerSelf(.first, ahead: 0).share <= even.share + 0.1)
        #expect(try Self.formerSelf(.first, ahead: Self.softness).share <= 0.15)
    }

    @Test("Who you were is a hard fight and not a long one: twenty turns at most between equals",
          arguments: CreatureStrength.v7.rowLevels)
    func formerSelfIsNotAChore(level: Int) throws {
        let even = try FightPlayer.tenth.meets(.formerSelf(ahead: 0), level: level, seeds: 1...20, rules: Self.rules)
        #expect(even.averageTurns <= 20, "\(even.averageTurns) turns")
        // With whatever weapon and armour it had: poor blows behind good
        // armour made the longest fights.
        let weapons: [ItemID?] = [nil, "rusted_dirk", "quarry_blade", "ash_king_brand"]
        for weapon in weapons {
            for armour in [0, 40, 80] {
                let character = CombatStatistics.project(
                    levelsBySkill: Dictionary(uniqueKeysWithValues: Skill.allCases.map { ($0, level) }),
                    weapon: weapon, rules: Self.rules)
                let total = level * Skill.allCases.count
                let former = FormerSelf(
                    character: character, weapon: weapon, armourDefence: armour, totalLevel: total, totalLevelNow: total)
                let met = former.species(rules: Self.rules)
                #expect(met.heaviestMoveIndex == 0 && met.moves.count == 2, "\(weapon?.rawValue ?? "bare hands") \(armour)")
            }
        }
    }

    @Test("Broken gear is felt: broken armour halves a careful player's wins, and bare hands win nothing")
    func brokenGear() throws {
        let whole = try Self.pool(.tenth, Self.bosses).all
        let bareBacked = try Self.pool(.tenth, Self.bosses, kit: .brokenArmour).all
        let broken = try Self.pool(.tenth, Self.bosses, kit: .broken).all
        #expect(bareBacked.share <= whole.share / 2, "\(bareBacked.wins) of \(bareBacked.fights), whole \(whole.wins)")
        #expect(broken.share <= 0.01, "\(broken.wins) of \(broken.fights)")
    }

    /// What the shop dressed a player in when the numbers were set, at the last
    /// level of each stretch on which it sells the same. A new item that changes
    /// it changes every share above, so it is measured again:
    /// `IRONROAD_FIGHT_SWEEP='{}' swift test --filter FightSweepTests` prints the
    /// shares and these lines.
    static let kitMeasured: [Int: String] = [
        4: "ironbound_barbell leather_hood leather_jerkin linen_wrist_wraps road_amulet rusted_dirk wayfarer_boots "
                + "wayfarer_shield",
        9: "ironbound_barbell leather_hood leather_jerkin leather_leggings linen_wrist_wraps pitch_torch "
                + "road_amulet rusted_dirk wayfarer_boots wayfarer_shield wood_axe",
        19: "chalked_hatchet ironbound_barbell leather_hood leather_jerkin leather_leggings linen_wrist_wraps "
                + "pitch_torch road_amulet rusted_dirk wayfarer_boots wayfarer_shield",
        24: "ash_spear chain_coif chalked_hatchet leather_jerkin leather_leggings linen_wrist_wraps road_amulet "
                + "wayfarer_boots wayfarer_shield",
        29: "ash_spear chain_coif chain_hauberk iron_maul leather_leggings linen_wrist_wraps quarry_blade "
                + "road_amulet wayfarer_boots wayfarer_shield",
        49: "ash_spear chain_coif chain_hauberk chain_leggings ember_brand iron_maul linen_wrist_wraps quarry_blade "
                + "road_amulet wayfarer_boots wayfarer_shield",
        54: "chain_hauberk chain_leggings ember_brand hart_spear iron_maul linen_wrist_wraps plate_helm quarry_blade "
                + "road_amulet wayfarer_boots wayfarer_shield",
        59: "abbot_blade chain_leggings hart_spear linen_wrist_wraps plate_cuirass plate_helm reeve_hammer "
                + "road_amulet wayfarer_boots wayfarer_shield",
        99: "abbot_blade ash_king_brand basalt_tower_shield hart_spear linen_wrist_wraps plate_cuirass plate_greaves "
                + "plate_helm reeve_hammer road_amulet wayfarer_boots"
    ]

    @Test("The shop's gear is what the numbers were set with")
    func theShopsKit() {
        for (level, names) in Self.kitMeasured.sorted(by: { $0.key < $1.key }) {
            let measured = names.split(separator: " ").map(String.init)
            let now = FightPlayer.shopKit(at: level, rules: Self.rules)
            #expect(now == measured, """
                level \(level): new \(Set(now).subtracting(measured).sorted()), \
                gone \(Set(measured).subtracting(now).sorted()). Measure fights again.
                """)
        }
    }

    // MARK: No wall below a step

    @Test("Every level where the shop, a prayer or Stamina makes a traveller stronger has a row at it and one just below")
    func everyStepHasItsRows() {
        let v7 = CreatureStrength.v7
        for (level, new) in FightPlayer.steps(rules: Self.rules).sorted(by: { $0.key < $1.key }) {
            let missing = [level - 1, level].filter { !v7.rowLevels.contains($0) }
            #expect(missing.isEmpty, """
                level \(level) brings \(new.joined(separator: ", ")), and creatures have no numbers at \(missing): \
                a traveller just below it would meet what is meant for one who has it. Measure fights again: \
                IRONROAD_FIGHT_SWEEP='{"fit":true}' swift test --filter FightSweepTests
                """)
        }
        #expect(v7.rowLevels == v7.rowLevels.sorted() && Set(v7.rowLevels).count == v7.rowLevels.count)
        let rows = [v7.heaviestBlow, v7.secondBlowPercent, v7.formerSelfHitPointsPercent] + v7.hitPoints.values
        #expect(rows.allSatisfy { $0.count == v7.rowLevels.count })
        #expect(Set(v7.hitPoints.keys) == Set(SpeciesRegistry.all.map(\.id.rawValue)))
    }

    @Test("A level below a step is the same game as the step: a stranger to a boss mostly loses, and knowing is never worse",
          arguments: FightPlayer.steps(rules: CombatRules.v7).keys.sorted())
    func noWallBelowAStep(step: Int) throws {
        for level in [step - 1, step] {
            let limits: [([Species], ClosedRange<Double>)] = [(Self.bosses, 0.30...0.70), (Self.lesser, 0.53...0.93)]
            for (species, wins) in limits {
                let here = species.filter { CreatureStrength.v7.ownLevel(of: $0) <= level }
                var known = FightPlayer.Tally()
                var first = FightPlayer.Tally()
                for creature in here {
                    let opponent = FightPlayer.Opponent.creature(creature)
                    known = known + (try FightPlayer.tenth.meets(opponent, level: level, seeds: 1...24, rules: Self.rules))
                    first = first + (try FightPlayer.first.meets(opponent, level: level, seeds: 1...24, rules: Self.rules))
                }
                guard known.fights > 0 else { continue }
                #expect(wins.contains(known.share), "level \(level): \(known.wins) of \(known.fights)")
                // Seventy fights is as few as there are, so luck has its room.
                #expect(first.share <= known.share + 0.1, "level \(level): \(first.wins), knowing it \(known.wins)")
                if here.contains(where: \.isBoss) {
                    #expect(first.share <= 0.3, "level \(level), a first meeting: \(first.wins) of \(first.fights)")
                }
            }
        }
    }

    // MARK: What a creature's strength reads

    @Test("A creature's strength reads the traveller's levels and nothing else, and never falls as they rise",
          arguments: SpeciesRegistry.all)
    func strengthReadsLevelsOnly(species: Species) throws {
        var last = 0
        for level in LevelCurve.minimumLevel...LevelCurve.maximumLevel {
            let base = FightPlayer.tenth.input(against: .creature(species), level: level, rules: Self.rules)
            let met = try #require(base.opponent(rules: Self.rules))
            // Bare, hungry and unprayed for, as somebody who has just lost everything.
            let bare = FightPlayer.careless.input(
                against: .creature(species), level: level, rules: Self.rules, kit: .broken)
            let stripped = FightInput(
                character: bare.character, weapon: nil, armourDefence: 0, prayersUnlocked: [], bag: [],
                speciesID: species.id, seed: 9, rulesVersion: Self.rules.schemaVersion)
            #expect(stripped.opponent(rules: Self.rules) == met)
            #expect(met.hitPoints >= last)
            #expect(met.heaviestMoveIndex == species.heaviestMoveIndex)
            #expect(met.weakness == species.weakness && met.lean == species.lean && met.drops == species.drops)
            last = met.hitPoints
        }
    }

    @Test("Under every older rule a creature is exactly the registry's", arguments: [CombatRules.v2, .v3, .v4, .v5, .v6])
    func olderRulesRaiseNothing(rules: CombatRules) throws {
        for species in SpeciesRegistry.all {
            let input = FightPlayer.careless.input(against: .creature(species), level: 90, rules: rules)
            #expect(input.opponent(rules: rules) == species)
        }
    }

    @Test("The bestiary shows the creature a traveller would meet now, and says so")
    func bestiaryShowsTheCreatureMet() throws {
        let anvil = try #require(SpeciesRegistry.species("anvil"))
        let met = CreatureStrength.v7.meeting(anvil, against: 90)
        let counts = SpeciesRecordCounts(speciesID: "anvil", fought: 1, killed: 1, killedYou: 0, dropsSeen: [])
        let page = Compendium.build(records: [counts], fightingLevel: 90, rules: Self.rules)
        let card = try #require(page.records.first { $0.speciesID == "anvil" }?.card)
        #expect(card.hitPoints == met.hitPoints && met.hitPoints > anvil.hitPoints)
        #expect(card.ceiling?.maximum == MaxHit.ceiling(of: met, rules: Self.rules).maximum)
        // The figure is the heavy blow's with no Block up, and the page says so.
        #expect(card.ceiling?.condition == "unguarded at your level now")
        // The other's is what it does straight after the opening one.
        let other = try #require(card.moves.indices.first { $0 != met.heaviestMoveIndex })
        #expect(card.moves[other].ceiling?.condition == "unguarded after its opening blow at your level now")
        let sprite = SpeciesRecordCounts(speciesID: "grove_sprite", fought: 9, killed: 9, killedYou: 0, dropsSeen: [])
        let small = Compendium.build(records: [sprite], fightingLevel: 90, rules: Self.rules)
        let conditions = try #require(small.records.first { $0.speciesID == "grove_sprite" }?.card).moves.map(\.ceiling?.condition)
        #expect(Set(conditions) == ["unguarded at your level now", "at your level now"])
        let older = Compendium.build(records: [counts], fightingLevel: 90, rules: .v6)
        #expect(older == Compendium.build(records: [counts], rules: .v6))
    }

    @Test("A fight opens with a heavy blow, which with no Block up lands three times as hard and ends it, within the Max Hit shown")
    func openingBlow() throws {
        for species in SpeciesRegistry.all {
            let input = FightPlayer.careless.input(against: .creature(species), level: 70, rules: Self.rules)
            let met = try #require(input.opponent(rules: Self.rules))
            let ceiling = MaxHit.ceiling(of: met.moves[met.heaviestMoveIndex], species: met, rules: Self.rules)
            /// What the opening blow does before Block takes its part.
            func blow(guarded: Bool) throws -> Int {
                var state = try FightState(input: input)
                #expect(state.intent == met.heaviestMoveIndex && state.pendingTell != nil)
                if guarded { try state.apply(.play(.block)) }
                return try state.apply(.endTurn).reduce(0) { sum, event in
                    switch event {
                    case .attacked(actor: .enemy, _, _, let damage, _, _): sum + damage
                    case .blocked(let absorbed): sum + absorbed
                    default: sum
                    }
                }
            }
            let answered = try blow(guarded: true)
            let taken = try blow(guarded: false)
            // The same rolls three times over, but for what whole numbers drop.
            #expect((answered * 3...answered * 3 + 3).contains(taken), "\(species.id.rawValue): \(answered), then \(taken)")
            #expect(taken <= ceiling.maximum && taken >= input.character.hitPoints, "\(species.id.rawValue): \(taken)")
        }
    }

    @Test("A boss follows its opening blow with one nothing warns of: Block takes it, and a full bar survives it but for a critical",
          arguments: FightDifficultyTests.bosses)
    func secondBlow(boss: Species) throws {
        var seen = 0
        for level in CreatureStrength.v7.rowLevels where level >= CreatureStrength.v7.ownLevel(of: boss) {
            let input = FightPlayer.tenth.input(against: .creature(boss), level: level, rules: Self.rules)
            let met = try #require(input.opponent(rules: Self.rules))
            let times = try #require(met.secondBlowPercent)
            let strike = try #require(met.moves.indices.first { $0 != met.heaviestMoveIndex })
            #expect(met.moves[strike].tell == nil)
            /// The second blow before Block takes its part, once the opening one
            /// has been answered. Nil when that one was not survived.
            func blow(guarded: Bool) throws -> Int? {
                var state = try FightState(input: input)
                try state.apply(.play(.block))
                try state.apply(.endTurn)
                guard !state.isOver else { return nil }
                #expect(state.intent == strike && state.pendingTell == nil, "level \(level)")
                if guarded { try state.apply(.play(.block)) }
                var damage = 0
                for event in try state.apply(.endTurn) {
                    switch event {
                    case .attacked(actor: .enemy, _, let hit, let taken, _, _):
                        #expect(hit, "level \(level)")
                        damage += taken
                    case .blocked(let absorbed): damage += absorbed
                    default: break
                    }
                }
                return damage
            }
            guard let answered = try blow(guarded: true), let taken = try blow(guarded: false) else { continue }
            seen += 1
            // The same rolls, but for what whole numbers drop.
            #expect((answered * times / 100...(answered + 1) * times / 100).contains(taken), "level \(level): \(answered), then \(taken)")
            #expect(taken <= MaxHit.ceiling(of: met.moves[strike], species: met, rules: Self.rules).maximum)
            let arithmetic = DamageArithmetic(rules: Self.rules)
            let most = arithmetic.damage(
                power: met.moves[strike].power, attackerMaxHit: met.maxHit,
                multipliersPercent: arithmetic.enemyMultipliersPercent(defenceBuffPercent: 0, unguardedPercent: times),
                variancePercent: DamageArithmetic.topVariancePercent, critical: false,
                defenderRating: input.character.defence + input.armourDefence)
            #expect(most < input.character.hitPoints, "level \(level): \(most) of \(input.character.hitPoints)")
        }
        #expect(seen > 0)
    }

    @Test("A boss staggered out of its opening blow has no second one, and no other creature has one at all")
    func secondBlowLost() throws {
        for species in Self.lesser {
            #expect(CreatureStrength.v7.meeting(species, against: 60).secondBlowPercent == nil)
        }
        let anvil = try #require(SpeciesRegistry.species("anvil"))
        let base = FightPlayer.careless.input(against: .creature(anvil), level: 50, rules: Self.rules, kit: .broken)
        let met = try #require(base.opponent(rules: Self.rules))
        let strike = try #require(met.moves.first { $0 != met.moves[met.heaviestMoveIndex] })
        let arithmetic = DamageArithmetic(rules: Self.rules)
        let most = arithmetic.damage(
            power: strike.power, attackerMaxHit: met.maxHit, multipliersPercent: [100],
            variancePercent: DamageArithmetic.topVariancePercent, critical: true, defenderRating: base.character.defence)
        var staggered = 0
        for seed in UInt64(1)...60 {
            var state = try FightState(input: FightInput(
                character: base.character, weapon: nil, armourDefence: 0, prayersUnlocked: [], bag: [],
                speciesID: "anvil", seed: seed, rulesVersion: Self.rules.schemaVersion))
            let kick = CardID.attack(1)
            while !state.enemyStaggered, state.stamina >= state.attackMoves[1].staminaCost { try state.apply(.play(kick)) }
            guard state.enemyStaggered, !state.isOver else { continue }
            staggered += 1
            try state.apply(.endTurn)
            for case .attacked(actor: .enemy, _, _, let damage, _, _) in try state.apply(.endTurn) {
                #expect(damage <= most, "seed \(seed): \(damage)")
            }
        }
        #expect(staggered > 0)
    }

    @Test("A heavy blow never misses, and Stone Skin answers one of them a fight")
    func heavyBlowLands() throws {
        let anvil = try #require(SpeciesRegistry.species("anvil"))
        let base = FightPlayer.first.input(against: .creature(anvil), level: 30, rules: Self.rules)
        for seed in UInt64(1)...20 {
            var state = try FightState(input: FightInput(
                character: base.character, weapon: base.weapon, armourDefence: base.armourDefence,
                prayersUnlocked: base.prayersUnlocked, bag: [], speciesID: "anvil", seed: seed, rulesVersion: 7))
            let stoneSkin = CardID.prayer(PrayerRegistry.stoneSkin)
            while !state.isOver, state.intent != state.species.heaviestMoveIndex { try state.apply(.endTurn) }
            if state.isOver { continue }
            try state.apply(.play(stoneSkin))
            try state.apply(.endTurn)
            while !state.isOver, state.intent != state.species.heaviestMoveIndex { try state.apply(.endTurn) }
            if state.isOver { continue }
            #expect(state.prayerRefusal(stoneSkin) == .prayerUseless(PrayerRegistry.stoneSkin))
            let landed = try state.apply(.endTurn).contains {
                if case .attacked(actor: .enemy, _, hit: true, _, _, _) = $0 { true } else { false }
            }
            #expect(landed, "seed \(seed)")
        }
    }
}
