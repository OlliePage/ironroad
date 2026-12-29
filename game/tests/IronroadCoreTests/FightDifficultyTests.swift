import Foundation
import Testing

@testable import IronroadCore

/// How often a fight is won under rules v7, and the test that keeps it so
/// (docs/product/2026-12-29-how-hard-a-fight-is.md). The targets are Claude's.
///
/// The engine plays every fight itself, with seeds 1 to 60, the ones the last
/// sweep was told on. So a share here is the same on every Mac and in every run,
/// and moves only when a rule, a creature, a player or the shop's gear does.
/// `theShopsKit` says which piece, when it is the gear. The limits leave room for
/// luck: the smallest share here is of 180 fights, which leave it uncertain by
/// about 4 in 100, and a limit stands three times that or more from the aim.
@Suite("How hard a fight is")
struct FightDifficultyTests {
    static let rules = CombatRules.v7
    static let bosses = SpeciesRegistry.all.filter(\.isBoss)
    static let lesser = SpeciesRegistry.all.filter { !$0.isBoss }
    static let seeds: ClosedRange<UInt64> = 1...60
    /// Levels a skill lost since the former self, for a player gone soft.
    static let softness = 3
    static let everyLevel = Array(LevelCurve.minimumLevel...LevelCurve.maximumLevel)
    /// Where a traveller is suddenly stronger, the level below each, and a few
    /// between. A wall stands just below a step, and a gift just past it.
    static let levels: [Int] = Set(FightPlayer.steps(rules: rules).keys.flatMap { [$0 - 1, $0] } + [1, 40, 45, 80, 90]).sorted()
    /// The levels at which a former self can be met three levels either side.
    static let formerLevels = CreatureStrength.v7.rowLevels.filter {
        $0 - softness >= LevelCurve.minimumLevel && $0 + softness <= LevelCurve.maximumLevel
    }

    // MARK: The fights

    /// Sixty fights of one player with one opponent at one level.
    struct Meeting: Sendable {
        let player: FightPlayer
        var kit = FightPlayer.Kit.shop
        /// Nil is a former self, `ahead` levels above the player.
        var species: Species?
        var ahead = 0
        let level: Int
        var tally = FightPlayer.Tally()

        func played() throws -> Meeting {
            var opponent = FightPlayer.Opponent.formerSelf(ahead: ahead)
            if let species { opponent = .creature(species) }
            var played = self
            played.tally = try player.meets(
                opponent, level: level, seeds: FightDifficultyTests.seeds, rules: FightDifficultyTests.rules, kit: kit)
            return played
        }
    }

    /// Every fight the shares below are read from, played once.
    static let meetings = Task<[Meeting], any Error> { try await FightDifficultyTests.playAll() }

    /// On half of the cores, so that a test that waits by the clock has the others.
    static func playAll() async throws -> [Meeting] {
        var all: [Meeting] = []
        for species in SpeciesRegistry.all {
            for level in everyLevel where level >= CreatureStrength.v7.ownLevel(of: species) {
                all.append(Meeting(player: .careless, species: species, level: level))
                guard levels.contains(level) else { continue }
                all.append(Meeting(player: .careless, kit: .best, species: species, level: level))
                all.append(Meeting(player: .first, species: species, level: level))
                all.append(Meeting(player: .tenth, species: species, level: level))
                guard species.isBoss, level % 10 == 0 else { continue }
                all.append(Meeting(player: .tenth, kit: .brokenArmour, species: species, level: level))
                all.append(Meeting(player: .tenth, kit: .broken, species: species, level: level))
            }
        }
        for level in formerLevels {
            for ahead in [-softness, 0, softness] {
                for player in FightPlayer.allCases {
                    all.append(Meeting(player: player, ahead: ahead, level: level))
                }
            }
        }
        let meetings = all
        let hands = max(1, ProcessInfo.processInfo.activeProcessorCount / 2)
        return try await withThrowingTaskGroup(of: [Meeting].self) { group in
            for hand in 0..<hands {
                group.addTask {
                    try stride(from: hand, to: meetings.count, by: hands).map { try meetings[$0].played() }
                }
            }
            var played: [Meeting] = []
            for try await some in group { played += some }
            return played
        }
    }

    /// The fights with creatures that `which` picks, added up.
    static func share(
        _ player: FightPlayer, _ kit: FightPlayer.Kit = .shop, where which: (Species, Int) -> Bool
    ) async throws -> FightPlayer.Tally {
        try await meetings.value.reduce(into: FightPlayer.Tally()) { sum, meeting in
            guard meeting.player == player, meeting.kit == kit, let species = meeting.species,
                  which(species, meeting.level) else { return }
            sum = sum + meeting.tally
        }
    }

    static func formerSelf(_ player: FightPlayer, ahead: Int) async throws -> FightPlayer.Tally {
        try await meetings.value.filter { $0.species == nil && $0.player == player && $0.ahead == ahead }
            .map(\.tally).reduce(.init(), +)
    }

    // MARK: Who wins

    @Test("Careless play loses to everything at every level, the smallest creature too, and the best gear does not save it",
          arguments: SpeciesRegistry.all)
    func carelessLoses(species: Species) async throws {
        for kit in [FightPlayer.Kit.shop, .best] {
            let all = try await Self.share(.careless, kit) { met, _ in met.id == species.id }
            #expect(all.fights > 0 && all.share <= 0.01, "\(kit.rawValue): \(all.wins) of \(all.fights)")
        }
        let its = try await Self.meetings.value.filter {
            $0.player == .careless && $0.kit == .shop && $0.species?.id == species.id
        }
        #expect(its.map(\.level).sorted() == Self.everyLevel.filter { $0 >= CreatureStrength.v7.ownLevel(of: species) })
        for meeting in its {
            #expect(meeting.tally.wins <= 1, "level \(meeting.level): \(meeting.tally.wins) of \(meeting.tally.fights)")
        }
    }

    @Test("At and just below every step a stranger rarely beats a boss, and whoever knows it does half the time",
          arguments: FightDifficultyTests.levels)
    func atOneLevel(level: Int) async throws {
        for isBoss in [true, false] {
            let first = try await Self.share(.first) { $0.isBoss == isBoss && $1 == level }
            let known = try await Self.share(.tenth) { $0.isBoss == isBoss && $1 == level }
            // No boss is met below the first one's own level.
            guard known.fights > 0 else {
                #expect(isBoss && level < CreatureStrength.v7.bossOwnLevels[0])
                continue
            }
            let limits = isBoss ? 0.33...0.67 : 0.53...0.87
            #expect(limits.contains(known.share), "known: \(known.wins) of \(known.fights)")
            #expect(first.share <= known.share + 0.1, "first \(first.wins), known \(known.wins) of \(known.fights)")
            if isBoss { #expect(first.share <= 0.25, "first: \(first.wins) of \(first.fights)") }
        }
    }

    @Test("No creature is a gift or a wall to whoever knows it, a fight takes four to twelve turns, and knowing it helps",
          arguments: SpeciesRegistry.all)
    func oneCreature(species: Species) async throws {
        let first = try await Self.share(.first) { met, _ in met.id == species.id }
        let known = try await Self.share(.tenth) { met, _ in met.id == species.id }
        let limits = species.isBoss ? 0.33...0.67 : 0.55...0.87
        #expect(limits.contains(known.share), "\(known.wins) of \(known.fights)")
        #expect((4...12).contains(known.averageTurns), "\(known.averageTurns) turns")
        #expect(first.share < known.share, "first \(first.wins), known \(known.wins) of \(known.fights)")
    }

    @Test("In all, a stranger beats a boss one time in ten, whoever knows it half the time, and the rest three times in four")
    func inAll() async throws {
        let stranger = try await Self.share(.first) { met, _ in met.isBoss }
        let boss = try await Self.share(.tenth) { met, _ in met.isBoss }
        let ordinary = try await Self.share(.tenth) { met, _ in !met.isBoss }
        #expect((0.02...0.18).contains(stranger.share), "\(stranger.wins) of \(stranger.fights)")
        #expect((0.40...0.60).contains(boss.share), "\(boss.wins) of \(boss.fights)")
        #expect((0.62...0.82).contains(ordinary.share), "\(ordinary.wins) of \(ordinary.fights)")
    }

    @Test("Eighty levels over the smallest creatures is not safe")
    func overLevelled() async throws {
        let all = try await Self.share(.tenth) { !$0.isBoss && $0.tier == 1 && $1 == 90 }
        #expect(all.fights > 0 && all.share <= 0.95, "\(all.wins) of \(all.fights)")
    }

    @Test("Who you were thrashes you once you have gone soft, and falls to you once you are stronger and play well")
    func formerSelf() async throws {
        let soft = try await Self.formerSelf(.tenth, ahead: Self.softness)
        let even = try await Self.formerSelf(.tenth, ahead: 0)
        let stronger = try await Self.formerSelf(.tenth, ahead: -Self.softness)
        #expect(soft.share <= 0.15, "soft: \(soft.wins) of \(soft.fights)")
        #expect((0.38...0.62).contains(even.share), "even: \(even.wins) of \(even.fights)")
        #expect(stronger.share >= 0.75, "stronger: \(stronger.wins) of \(stronger.fights)")
        // Careless play loses to it too, and nearly always to a weaker one.
        let careless = try await Self.formerSelf(.careless, ahead: 0)
        let carelessAndStronger = try await Self.formerSelf(.careless, ahead: -Self.softness)
        #expect(careless.share <= 0.01, "\(careless.wins) of \(careless.fights)")
        #expect(carelessAndStronger.share <= 0.03, "\(carelessAndStronger.wins) of \(carelessAndStronger.fights)")
        // Whoever knows it does no worse than a stranger.
        let stranger = try await Self.formerSelf(.first, ahead: 0)
        let softStranger = try await Self.formerSelf(.first, ahead: Self.softness)
        #expect(stranger.share <= even.share + 0.1, "\(stranger.wins) of \(stranger.fights)")
        #expect(softStranger.share <= 0.15, "\(softStranger.wins) of \(softStranger.fights)")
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
    func brokenGear() async throws {
        let whole = try await Self.share(.tenth) { $0.isBoss && $1 % 10 == 0 }
        let bareBacked = try await Self.share(.tenth, .brokenArmour) { met, _ in met.isBoss }
        let broken = try await Self.share(.tenth, .broken) { met, _ in met.isBoss }
        #expect(bareBacked.share <= whole.share / 2, "\(bareBacked.wins) of \(bareBacked.fights), whole \(whole.wins)")
        #expect(broken.fights == whole.fights && broken.share <= 0.01, "\(broken.wins) of \(broken.fights)")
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

    // MARK: What a creature's strength reads

    @Test("A creature's strength reads the traveller's levels and nothing else, and it never takes fewer blows as they rise",
          arguments: SpeciesRegistry.all)
    func strengthReadsLevelsOnly(species: Species) throws {
        /// Hit points, and what defence takes off each blow at them.
        var most = 0
        for level in Self.everyLevel {
            let base = FightPlayer.tenth.input(against: .creature(species), level: level, rules: Self.rules)
            let met = try #require(base.opponent(rules: Self.rules))
            // Bare, hungry and unprayed for, as somebody who has just lost everything.
            let bare = FightPlayer.careless.input(
                against: .creature(species), level: level, rules: Self.rules, kit: .broken)
            let stripped = FightInput(
                character: bare.character, weapon: nil, armourDefence: 0, prayersUnlocked: [], bag: [],
                speciesID: species.id, seed: 9, rulesVersion: Self.rules.schemaVersion)
            #expect(stripped.opponent(rules: Self.rules) == met)
            let lasts = met.hitPoints * (100 + met.defence)
            // Within one in a hundred, which is what whole numbers drop.
            #expect(lasts * 100 >= most * 99, "level \(level): \(lasts) after \(most)")
            #expect(met.heaviestMoveIndex == species.heaviestMoveIndex)
            #expect(met.weakness == species.weakness && met.lean == species.lean && met.drops == species.drops)
            most = max(most, lasts)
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
        // Below 70 the other's is what it does straight after the opening one.
        let other = try #require(card.moves.indices.first { $0 != met.heaviestMoveIndex })
        #expect(card.moves[other].ceiling?.condition == "at your level now")
        let lower = Compendium.build(records: [counts], fightingLevel: 50, rules: Self.rules)
        let moves = try #require(lower.records.first { $0.speciesID == "anvil" }?.card).moves
        #expect(moves[other].ceiling?.condition == "unguarded after its opening blow at your level now")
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

    @Test("Below 70 a boss's opening blow has a second that nothing warns of: Block takes it, and only a critical fells a full bar",
          arguments: FightDifficultyTests.bosses)
    func secondBlow(boss: Species) throws {
        for level in CreatureStrength.v7.rowLevels where level >= CreatureStrength.v7.ownLevel(of: boss) {
            let input = FightPlayer.tenth.input(against: .creature(boss), level: level, rules: Self.rules)
            let met = try #require(input.opponent(rules: Self.rules))
            guard let times = met.secondBlowPercent else {
                #expect(level >= 70, "level \(level) has none")
                continue
            }
            #expect(level < 70 && times > 100)
            let strike = try #require(met.moves.indices.first { $0 != met.heaviestMoveIndex })
            #expect(met.moves[strike].tell == nil)
            /// The second blow before Block takes its part, once the opening one
            /// has been answered. Nil when that one was not survived.
            func blow(guarded: Bool, seed: UInt64) throws -> Int? {
                var state = try FightState(input: FightInput(
                    character: input.character, weapon: input.weapon, armourDefence: input.armourDefence,
                    prayersUnlocked: input.prayersUnlocked, bag: input.bag, speciesID: input.speciesID, seed: seed,
                    rulesVersion: input.rulesVersion))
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
            // More seeds than one: the opening blow is a critical in some, as in
            // 0, and then the Quarry King's fells a full bar through one Block.
            var seen = 0
            for seed in UInt64(0)...3 {
                guard let answered = try blow(guarded: true, seed: seed), let taken = try blow(guarded: false, seed: seed) else { continue }
                seen += 1
                // The same rolls, but for what whole numbers drop.
                #expect((answered * times / 100...(answered + 1) * times / 100).contains(taken),
                        "level \(level), seed \(seed): \(answered), then \(taken)")
                #expect(taken <= MaxHit.ceiling(of: met.moves[strike], species: met, rules: Self.rules).maximum)
            }
            #expect(seen > 0, "level \(level): the opening blow was never survived")
            let arithmetic = DamageArithmetic(rules: Self.rules)
            let most = arithmetic.damage(
                power: met.moves[strike].power, attackerMaxHit: met.maxHit,
                multipliersPercent: arithmetic.enemyMultipliersPercent(defenceBuffPercent: 0, unguardedPercent: times),
                variancePercent: DamageArithmetic.topVariancePercent, critical: false,
                defenderRating: input.character.defence + input.armourDefence)
            #expect(most < input.character.hitPoints, "level \(level): \(most) of \(input.character.hitPoints)")
        }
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
