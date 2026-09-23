import IronroadCore
import Testing

@testable import IronroadAppOrchestration

@Suite("Fight copy")
struct FightCopyTests {
    static let bandit = SpeciesRegistry.species("moor_bandit")!
    static let anvil = SpeciesRegistry.species("anvil")!

    @Test("Events read as one plain line each")
    func lines() {
        #expect(FightCopy.line(for: .attacked(actor: .character, move: "Punch", hit: true, damage: 7, critical: false, effectiveness: .neutral), species: Self.bandit)
            == "Punch hits Moor Bandit for 7.")
        #expect(FightCopy.line(for: .attacked(actor: .character, move: "Punch", hit: true, damage: 9, critical: true, effectiveness: .superEffective), species: Self.bandit)
            == "Punch hits Moor Bandit for 9. A critical. Super effective.")
        #expect(FightCopy.line(for: .attacked(actor: .character, move: "Punch", hit: false, damage: 0, critical: false, effectiveness: nil), species: Self.bandit)
            == "Punch misses.")
        #expect(FightCopy.line(for: .attacked(actor: .enemy, move: "Cosh", hit: true, damage: 5, critical: false, effectiveness: nil), species: Self.bandit)
            == "Cosh hits you for 5.")
        #expect(FightCopy.line(for: .blocked(absorbed: 12), species: Self.bandit) == "Blocked 12.")
        #expect(FightCopy.line(for: .reeled, species: Self.anvil) == "The Anvil reels and does nothing.")
        // "Prayer" is itself a banned word (the Prayer skill's raw value; see
        // `vocabulary()` below), so the line reads "seal" — the addendum's
        // own term for the icon — rather than "prayer".
        #expect(FightCopy.line(for: .prayersFaded, species: Self.bandit) == "Your Chi runs dry. Every seal goes out.")
        #expect(FightCopy.line(for: .ended(.knockedOut), species: Self.bandit) == "You are knocked out.")
        #expect(FightCopy.line(for: .turnStarted(turn: 3), species: Self.bandit) == nil)
        #expect(FightCopy.line(for: .chiDrained(amount: 2, chi: 10), species: Self.bandit) == nil)
    }

    @Test("The tell line is the last thing worth saying, and the gloss marks the heaviest move")
    func tellLineAndGloss() {
        let events: [FightEvent] = [
            .turnEnded(turn: 1),
            .attacked(actor: .enemy, move: "Cosh", hit: true, damage: 5, critical: false, effectiveness: nil),
            .turnStarted(turn: 2),
            .staminaRegained(amount: 2, stamina: 7),
            .tell(text: "The bandit circles.")
        ]
        #expect(FightCopy.tellLine(for: events, species: Self.bandit) == "The bandit circles.")
        #expect(FightCopy.tellLine(for: [.turnStarted(turn: 1)], species: Self.bandit) == "")
        let heavy = Self.anvil.moves.max { $0.power < $1.power }!
        let light = Self.anvil.moves.min { $0.power < $1.power }!
        #expect(FightCopy.gloss(for: heavy, of: Self.anvil) == "Big damage, unless blocked.")
        #expect(FightCopy.gloss(for: light, of: Self.anvil) == "A blow.")
        #expect(FightCopy.lean(.maxHit) == "Hits hard")
        #expect(FightCopy.lean(.accuracy) == "Hits often")
        #expect(FightCopy.lean(.defence) == "Hard to hurt")
    }

    @Test("Max Hit leads with the critical ceiling and states its baseline")
    func maxHitLine() {
        #expect(FightCopy.maxHitLine(MaxHitCeiling(rulesVersion: 2, maximum: 42, withoutCritical: 28))
            == "Max Hit 42 with a critical, 28 without. Before your defence and Block.")
        #expect(FightCopy.maxHitLine(MaxHitCeiling(rulesVersion: 2, maximum: 28, withoutCritical: 28))
            == "Max Hit 28. Before your defence and Block.")
    }

    @Test("A multi-hit total and a conditional peak are labelled as such, never as a plain hit")
    func maxHitLabels() {
        #expect(FightCopy.maxHitLine(MaxHitCeiling(rulesVersion: 2, maximum: 60, withoutCritical: 40, hits: 3))
            == "Max Hit 60 in total over 3 hits with criticals, 40 without. Before your defence and Block.")
        #expect(FightCopy.maxHitLine(
            MaxHitCeiling(rulesVersion: 2, maximum: 63, withoutCritical: 42, condition: "while it rages")
        ) == "Max Hit 63 while it rages with a critical, 42 without. Before your defence and Block.")
    }

    @Test("Every creature's and every move's Max Hit line passes the fight's vocabulary rule")
    func maxHitVocabulary() {
        for species in SpeciesRegistry.all {
            let ceilings = [MaxHit.ceiling(of: species)] + species.moves.map { MaxHit.ceiling(of: $0, species: species) }
            for ceiling in ceilings {
                let line = FightCopy.maxHitLine(ceiling)
                #expect(FightSurfaceStyle.violations(in: line).isEmpty, "\(line)")
            }
        }
    }

    @Test("Every line the copy can produce passes the banned-vocabulary scan")
    func vocabulary() {
        var samples: [String] = []
        for species in SpeciesRegistry.all {
            let events: [FightEvent] = [
                .attacked(actor: .character, move: "Punch", hit: true, damage: 3, critical: true, effectiveness: .notVeryEffective),
                .attacked(actor: .enemy, move: species.moves[0].name, hit: false, damage: 0, critical: false, effectiveness: nil),
                .blockRaised(points: 4), .blocked(absorbed: 4), .staggered, .reeled,
                .caughtBreath(restored: 3, stamina: 5), .ate(item: "stew", healed: 30),
                .drank(item: "strength_draught", effect: .strength, percent: 20, turns: 3),
                .prayerLit("ward"), .prayerSnuffed("ward"), .prayersFaded, .redeemed(healed: 10),
                .ranAway(success: false, chancePercent: 50), .ranAway(success: true, chancePercent: 50),
                .buffExpired(effect: .accuracy), .ended(.won(drops: [])), .ended(.knockedOut), .ended(.fled)
            ]
            samples += events.compactMap { FightCopy.line(for: $0, species: species) }
            samples += species.moves.map { FightCopy.gloss(for: $0, of: species) }
            samples.append(FightCopy.lean(species.lean))
        }
        for sample in samples {
            #expect(FightSurfaceStyle.violations(in: sample).isEmpty, "\(sample)")
        }
    }

    @Test("registerDisplayStrings() samples every FightCopy.line event kind, across every species, into the fightCopy context, and every sample passes the app-wide speech rule")
    func registersWithTheDisplayCopyRegistry() {
        FightCopy.registerDisplayStrings()
        let entries = DisplayCopyRegistry.allDisplayStrings().filter { $0.context == "fightCopy" }

        // One sample per species for every event kind `FightCopy.line`
        // renders a sentence for (`vocabulary()` above enumerates the same
        // set), plus a gloss per move and a lean line, so this is well over
        // one sample per species, not a lone smoke-test string.
        #expect(entries.count > SpeciesRegistry.all.count * 15)

        for entry in entries {
            let violations = DisplayCopyPolicy.violations(in: entry.text, context: entry.context)
            #expect(violations.isEmpty, "\(entry.context): \"\(entry.text)\" contains \(violations)")
        }

        // A representative line from several different event kinds is
        // actually present, not just that *some* strings landed under the
        // context.
        #expect(entries.map(\.text).contains("Blocked 4."))
        #expect(entries.map(\.text).contains("You are knocked out."))
        #expect(entries.map(\.text).contains("You get away."))
        #expect(entries.map(\.text).contains("Your Chi runs dry. Every seal goes out."))
        #expect(entries.map(\.text).contains("Hits hard"))
        #expect(entries.map(\.text).contains(FightCopy.maxHitLine(MaxHit.ceiling(of: Self.anvil))))
    }
}
