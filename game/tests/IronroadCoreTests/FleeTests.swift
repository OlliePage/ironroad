import Testing

@testable import IronroadCore

/// Decision 10a, `docs/product/2026-09-06-grill-session-decisions.md#10a-flee-
/// is-an-endurance-gamble`: `P(escape) = clamp(0.5 + (endurance − pursuit) ×
/// 0.01, 0.15, 0.90)`, a flat endurance floor below which Flee is locked for
/// every species, and a Stamina cost on every attempt. This lands in a new
/// `CombatRules.v4`, never in `v3`: v3 shipped to production on 27 September
/// ("Fight damage now comes from your wielded weapon's lifting skills") and a
/// real fight already open under it must keep replaying to the same result,
/// so it cannot pick up a second mechanic after the fact. v2 and v3's older,
/// free, per-species-threshold escape-statistic design is untouched and
/// covered by `FightStateTests` and `frozenAgainstMaster` below.
@Suite("Flee (decision 10a)")
struct FleeTests {

    /// No regen, so a failed attempt's Stamina spend is not masked by the
    /// next turn's regen: the point under test is the spend, not the regen.
    static func stats(escape: Int, stamina: Int) -> CombatStatistics {
        CombatStatistics(
            maxHit: 20, accuracy: 20, defence: 20, hitPoints: 500,
            stamina: stamina, staminaRegen: 0, escape: escape, prayer: 1, chi: 4,
            maxHitByAttack: [20, 20]
        )
    }

    static func input(escape: Int, species: SpeciesID, seed: UInt64 = 1, stamina: Int = 20) -> FightInput {
        FightInput(
            character: stats(escape: escape, stamina: stamina), weapon: nil, armourDefence: 0,
            prayersUnlocked: [], bag: [], speciesID: species, seed: seed,
            rulesVersion: CombatRules.v4.schemaVersion
        )
    }

    @Test("Pursuit rating follows tier alone: roughly 20, 45 and 70")
    func pursuitByTier() {
        for species in SpeciesRegistry.all {
            let expected = species.tier == 1 ? 20 : species.tier == 2 ? 45 : 70
            #expect(species.pursuitRating == expected, "\(species.id.rawValue)")
        }
    }

    @Test("P(escape) floors at 15%, far below the pursuit rating")
    func floorsAtFifteen() {
        let reeve = SpeciesRegistry.species("reeve")!  // tier 3, pursuit 70
        #expect(Flee.chancePercent(escape: 0, species: reeve, rules: .v4) == 15)
    }

    @Test("P(escape) caps at 90%, far above the pursuit rating")
    func capsAtNinety() {
        let bandit = SpeciesRegistry.species("moor_bandit")!  // tier 1, pursuit 20
        #expect(Flee.chancePercent(escape: 99, species: bandit, rules: .v4) == 90)
    }

    @Test("P(escape) is 50% at the pursuit rating, moves a point a level, and matches the design's own worked example")
    func middleOfTheClamp() {
        let bandit = SpeciesRegistry.species("moor_bandit")!  // tier 1, pursuit 20
        let reeve = SpeciesRegistry.species("reeve")!         // tier 3, pursuit 70
        #expect(Flee.chancePercent(escape: 20, species: bandit, rules: .v4) == 50)
        #expect(Flee.chancePercent(escape: 30, species: bandit, rules: .v4) == 60)
        #expect(Flee.chancePercent(escape: 10, species: bandit, rules: .v4) == 40)
        // "At endurance 40 that is 70 per cent against a tier-one bandit and
        // 20 per cent against a tier-three boss; at endurance 90 it caps at
        // 90 against the bandit and returns to 70 against the boss."
        #expect(Flee.chancePercent(escape: 40, species: bandit, rules: .v4) == 70)
        #expect(Flee.chancePercent(escape: 40, species: reeve, rules: .v4) == 20)
        #expect(Flee.chancePercent(escape: 90, species: bandit, rules: .v4) == 90)
        #expect(Flee.chancePercent(escape: 90, species: reeve, rules: .v4) == 70)
    }

    @Test("Flee is locked below the flat endurance floor, for every species, regardless of pursuit rating")
    func lockedBelowFloor() {
        let bandit = SpeciesRegistry.species("moor_bandit")!  // tier 1
        let reeve = SpeciesRegistry.species("reeve")!         // tier 3
        #expect(Flee.locked(escape: 49, species: bandit, rules: .v4))
        #expect(Flee.locked(escape: 49, species: reeve, rules: .v4))
        #expect(!Flee.locked(escape: 50, species: bandit, rules: .v4))
        #expect(!Flee.locked(escape: 50, species: reeve, rules: .v4))
    }

    @Test("A locked Flee refuses to roll, in a real fight")
    func lockedInAFight() throws {
        var state = try FightState(input: Self.input(escape: 19, species: "moor_bandit"))
        #expect(state.runLocked)
        #expect(state.fleeUnlockLevel == CombatRules.v4.fleeUnlockEnduranceLevel)
        #expect(throws: FightError.runLocked) { try state.apply(.run) }
    }

    @Test("A failed Flee spends Stamina and gives the monster a free, uncontested turn")
    func failedFleeCostsStaminaAndFreeTurn() throws {
        var found = false
        var seed: UInt64 = 1
        while !found && seed < 50 {
            // Escape 50 (the unlock floor itself) against the Reeve's pursuit
            // rating 70 is the lowest chance reachable while unlocked at
            // all -- 30%, since no species' pursuit exceeds 70 -- so most
            // seeds still fail.
            var state = try FightState(input: Self.input(escape: 50, species: "reeve", seed: seed))
            #expect(state.escapeChancePercent == 30)
            let staminaBefore = state.stamina
            let events = try state.apply(.run)
            guard case .ranAway(let success, let chance)? = events.first else {
                Issue.record("Run did not emit ranAway first")
                seed += 1
                continue
            }
            #expect(chance == 30)
            if !success {
                found = true
                #expect(state.stamina == staminaBefore - CombatRules.v4.fleeStaminaCost,
                        "every attempt spends Stamina, win or lose")
                #expect(events.contains { if case .turnEnded = $0 { true } else { false } },
                        "the turn ends, resuming the fight")
                #expect(events.contains { event in
                    if case .attacked(actor: .enemy, _, _, _, _, _) = event { true } else { false }
                }, "the monster gets a free turn")
                #expect(!state.isOver, "surviving the free turn, the character is still in the fight")
            }
            seed += 1
        }
        #expect(found, "expected at least one failed Flee within 50 seeds at a 30% chance")
    }

    @Test("A successful Flee ends the fight with no death and no pile, and still spends Stamina")
    func successfulFleeEndsTheFight() throws {
        var found = false
        var seed: UInt64 = 1
        while !found && seed < 200 {
            // Escape 90 caps the chance at 90% against a tier-one species.
            var state = try FightState(input: Self.input(escape: 90, species: "moor_bandit", seed: seed))
            #expect(state.escapeChancePercent == 90)
            let events = try state.apply(.run)
            if state.outcome == .fled {
                found = true
                #expect(events.contains(.ranAway(success: true, chancePercent: 90)))
                #expect(events.last == .ended(.fled))
                #expect(state.stamina == 20 - CombatRules.v4.fleeStaminaCost)
            }
            seed += 1
        }
        #expect(found, "expected at least one successful Flee within 200 seeds at a 90% chance")
    }

    @Test("Flee is affordable at unlock even when Conditioning is still level one")
    func affordableAtUnlockWithLowConditioning() throws {
        let stats = CombatStatistics.project(
            levelsBySkill: [.endurance: 50, .conditioning: 1], weapon: nil, rules: .v4
        )
        #expect(stats.stamina == 7)
        var state = try FightState(input: FightInput(
            character: stats, weapon: nil, armourDefence: 0,
            prayersUnlocked: [], bag: [], speciesID: "moor_bandit", seed: 7,
            rulesVersion: 4
        ))
        #expect(!state.runLocked)
        let events = try state.apply(.run)
        #expect(events.contains { if case .ranAway = $0 { true } else { false } })
    }

    @Test("Five Stamina buys an attempt and four refuses without changing the fight")
    func exactStaminaBoundary() throws {
        var affordable = try FightState(input: Self.input(escape: 50, species: "moor_bandit", stamina: 5))
        _ = try affordable.apply(.run)
        #expect(affordable.stamina == 0)
        var short = try FightState(input: Self.input(escape: 50, species: "moor_bandit", stamina: 4))
        let before = short
        #expect(throws: FightError.runUnaffordable) { try short.apply(.run) }
        #expect(short == before)
    }

    @Test("Flee refuses when Stamina cannot cover its cost, locked or not")
    func unaffordable() throws {
        var state = try FightState(input: Self.input(escape: 90, species: "moor_bandit", stamina: 2))
        #expect(!state.runLocked)
        #expect(throws: FightError.runUnaffordable) { try state.apply(.run) }
    }

    @Test("A Flee replays to the identical outcome, events and fingerprint")
    func replays() throws {
        // A completed fight is what `FightEngine.run` and a real submission
        // need; find a seed where the single Flee attempt resolves the fight
        // (escape 90 against moor_bandit's pursuit 20 caps the chance at 90%).
        var found: FightInput?
        var seed: UInt64 = 1
        while found == nil && seed < 200 {
            let candidate = Self.input(escape: 90, species: "moor_bandit", seed: seed)
            var state = try FightState(input: candidate)
            _ = try state.apply(.run)
            if state.isOver { found = candidate }
            seed += 1
        }
        let input = try #require(found, "expected a completed Flee within 200 seeds")

        let first = try FightEngine.run(input: input, plays: [.run])
        let second = try FightEngine.run(input: input, plays: [.run])
        #expect(first.events == second.events)
        #expect(first.outcome == second.outcome)
        #expect(try first.fingerprint() == (try second.fingerprint()))
    }

    // MARK: v3 stays exactly as shipped 27 September

    /// v3 is live in production; a real, already-open v3 fight must keep
    /// replaying to the same result forever. `CombatStatisticsTests.
    /// frozenRules` proves `CombatRules.v3` itself is unchanged field for
    /// field; this proves the *refactor* that introduced `Flee.locked`/
    /// `Flee.chancePercent` didn't change what v3's Run rolled, by checking
    /// them against the exact pre-refactor arithmetic
    /// (`clamp(50 + (escape − escapeThreshold) × 2, 10, 95)`, locked below
    /// `escapeThreshold`) worked out independently by hand here, not by
    /// calling the code under test. There is no pre-existing v3 fixture that
    /// exercises Run to replay byte-for-byte against (the one fight fixture
    /// in the repo, `moor-bandit-win.json`, is v2 and never runs); this is
    /// the strongest available proof without one.
    @Test("v3's Flee formula and lock are unchanged from their released values, independently of the v4 refactor")
    func frozenAgainstMaster() {
        #expect(!CombatRules.v3.fleeIsEnduranceGamble)

        let anvil = SpeciesRegistry.species("anvil")!  // escapeThreshold 30
        #expect(Flee.locked(escape: 10, species: anvil, rules: .v3))
        #expect(Flee.locked(escape: 29, species: anvil, rules: .v3))
        #expect(!Flee.locked(escape: 30, species: anvil, rules: .v3))
        #expect(Flee.chancePercent(escape: 0, species: anvil, rules: .v3) == 10)   // 50 + (0-30)*2 = -10, floored
        #expect(Flee.chancePercent(escape: 30, species: anvil, rules: .v3) == 50)  // at the threshold
        #expect(Flee.chancePercent(escape: 50, species: anvil, rules: .v3) == 90)  // 50 + (50-30)*2 = 90

        let bandit = SpeciesRegistry.species("moor_bandit")!  // escapeThreshold 5
        #expect(!Flee.locked(escape: 5, species: bandit, rules: .v3))
        #expect(Flee.locked(escape: 4, species: bandit, rules: .v3))
        #expect(Flee.chancePercent(escape: 40, species: bandit, rules: .v3) == 95)  // 50 + (40-5)*2 = 120, capped

        let reeve = SpeciesRegistry.species("reeve")!  // escapeThreshold 70
        #expect(Flee.chancePercent(escape: 70, species: reeve, rules: .v3) == 50)
        #expect(Flee.chancePercent(escape: 20, species: reeve, rules: .v3) == 10)  // 50 + (20-70)*2 = -50, floored

        // The v4-only fields have no effect on v3 at all.
        #expect(Flee.unlockLevel(species: anvil, rules: .v3) == anvil.escapeThreshold)
        #expect(Flee.unlockLevel(species: bandit, rules: .v3) == bandit.escapeThreshold)
    }

    @Test("A v3 Flee still replays deterministically and stays free, exactly as it did before v4 existed")
    func v3StaysFreeAndDeterministic() throws {
        var found: FightInput?
        var seed: UInt64 = 1
        while found == nil && seed < 200 {
            let candidate = FightInput(
                character: Self.stats(escape: 90, stamina: 20), weapon: nil, armourDefence: 0,
                prayersUnlocked: [], bag: [], speciesID: "moor_bandit", seed: seed,
                rulesVersion: CombatRules.v3.schemaVersion
            )
            var state = try FightState(input: candidate)
            let staminaBefore = state.stamina
            _ = try state.apply(.run)
            #expect(state.stamina == staminaBefore, "v3's Run has always been free")
            if state.isOver { found = candidate }
            seed += 1
        }
        let input = try #require(found, "expected a completed v3 Flee within 200 seeds")

        let first = try FightEngine.run(input: input, plays: [.run])
        let second = try FightEngine.run(input: input, plays: [.run])
        #expect(first.events == second.events)
        #expect(first.outcome == second.outcome)
        #expect(try first.fingerprint() == (try second.fingerprint()))
    }

    /// A real, seeded v3 fixture that attempts Flee immediately (level 40's
    /// escape statistic, 40, is far above moor_bandit's escapeThreshold, 5, so
    /// this particular seed escapes on turn one — a one-turn log is still a
    /// real, valid replay). Recorded from the first passing run on 28
    /// September, once builds were available again after the review that
    /// caught the flee gamble landing on live v3 by mistake; must never be
    /// re-recorded, because v3 is frozen. This is the literal
    /// fixture/fingerprint proof that `frozenAgainstMaster` above says the
    /// repo otherwise lacked.
    static let goldenInputV3Flee = FightInput(
        character: CombatStatistics.project(levelsBySkill: FightStateTests.uniform(40), weapon: nil, rules: .v3),
        weapon: nil, armourDefence: 0, prayersUnlocked: [], bag: [], speciesID: "moor_bandit",
        seed: 7, rulesVersion: CombatRules.v3.schemaVersion
    )
    static let goldenFingerprintV3Flee = "6ab49d5c82f35366"

    @Test("A v3 fixture that attempts Flee replays to its recorded fingerprint")
    func goldenV3FleeFixture() throws {
        var state = try FightState(input: Self.goldenInputV3Flee)
        try state.apply(.run)
        while !state.isOver {
            if state.stamina >= state.attackMoves[0].staminaCost {
                try state.apply(.play(.attack(0)))
            } else {
                try state.apply(.endTurn)
            }
        }
        #expect(state.outcome == .fled, "seed 7 escapes immediately at this escape statistic")
        let log = try FightEngine.run(input: Self.goldenInputV3Flee, plays: state.plays)
        let fingerprint = try log.fingerprint()
        #expect(fingerprint == Self.goldenFingerprintV3Flee, "recorded \(fingerprint)")
    }
}
