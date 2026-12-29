import Foundation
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

    @Test("Each prayer's card says what it did, and the names of the older switches still read")
    func prayerLines() {
        func line(_ event: FightEvent) -> String? { FightCopy.line(for: event, species: Self.anvil) }
        #expect(line(.prayerLit("stone_skin")) == "Stone Skin lit.")
        #expect(line(.prayerSnuffed("quickening")) == "Quickening put out.")
        #expect(line(.prayerLit("ward")) == "Ward lit.")
        #expect(line(.negated(move: "Hammerfall")) == "Hammerfall does nothing.")
        #expect(line(.secondWind(healed: 7)) == "Second Wind. +7.")
        #expect(line(.tempered(.staminaToChi, amount: 2, stamina: 3, chi: 9)) == "Temper. Chi +2.")
        #expect(line(.tempered(.chiToStamina, amount: 1, stamina: 4, chi: 8)) == "Temper. Stamina +1.")
        #expect(line(.quickened) == "Quickening. You act again.")
        #expect(line(.chiSpent(amount: 6, chi: 47)) == nil, "the bar shows it")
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
        #expect(FightCopy.gloss(for: .heavy) == "Big damage, unless blocked.")
        #expect(FightCopy.gloss(for: .strike) == "A blow.")
        #expect(FightCopy.lean(.maxHit) == "Hits hard")
        #expect(FightCopy.lean(.accuracy) == "Hits often")
        #expect(FightCopy.lean(.defence) == "Hard to hurt")
    }

    @Test("What a prayer did to the enemy's move is said before a buff wearing off or the next tell",
          arguments: [
            (answer: FightEvent.quickened, line: "Quickening. You act again."),
            (answer: .negated(move: "Lunge"), line: "Lunge does nothing.")
          ])
    func prayerAnswers(answer: FightEvent, line: String) {
        let events: [FightEvent] = [
            .turnEnded(turn: 3), answer, .buffExpired(effect: .strength), .turnStarted(turn: 4),
            .staminaRegained(amount: 2, stamina: 7), .tell(text: "The bandit crouches low.")
        ]
        #expect(FightCopy.tellLine(for: events, species: Self.bandit) == line)
    }

    @Test("A fight this build is too old to play says to update the app, in words the fight screen allows")
    func needsNewerApp() {
        #expect(FightCopy.needsNewerApp
            == "Your open fight was started in a newer version of Ironroad. Update the app to finish it.")
        #expect(FightSurfaceStyle.violations(in: FightCopy.needsNewerApp).isEmpty)
    }

    @Test("A finished fight the server cannot read says that nothing was recorded")
    func notRecorded() {
        #expect(FightCopy.notRecorded == "The server could not read this fight, so nothing was recorded.")
        #expect(FightSurfaceStyle.violations(in: FightCopy.notRecorded).isEmpty)
    }

    @Test("An open fight says to the minute when it is lost, and one that was lost so says why")
    func leftOpen() throws {
        var london = Calendar(identifier: .gregorian)
        london.timeZone = try #require(TimeZone(identifier: "Europe/London"))
        let date = try #require(london.date(from: DateComponents(year: 2027, month: 1, day: 5, hour: 14, minute: 5)))
        #expect(FightCopy.lostIfOpen(at: date, now: date, calendar: london)
            == "If it is still open on 5 January at 14:05, you have lost it.")
        #expect(FightCopy.lostByLeaving == "You left this fight open for 7 days, so you lost it.")
    }

    @Test("The intent panel names the kind at every state, and the move only once it is learned")
    func intentText() {
        let unknown = FightCopy.intentText(for: .unknown(kind: .heavy, tell: "The Anvil rears up."))
        #expect(unknown.header == "INTENT")
        #expect(unknown.kind == "Heavy attack")
        #expect(unknown.name == "?")
        #expect(unknown.gloss == nil)
        #expect(unknown.tell == "The Anvil rears up.")

        let quiet = FightCopy.intentText(for: .unknown(kind: .strike, tell: nil))
        #expect(quiet.kind == "Strike")
        #expect(quiet.symbol != unknown.symbol)

        let revealed = FightCopy.intentText(for: .revealed(
            kind: .heavy, move: "Hammerfall", gloss: "Big damage, unless blocked.", tell: "The Anvil rears up."
        ))
        #expect(revealed.kind == "Heavy attack")
        #expect(revealed.name == "Hammerfall")
        #expect(revealed.gloss == "Big damage, unless blocked.")
        #expect(revealed.symbol == unknown.symbol)

        let staggered = FightCopy.intentText(for: .staggered)
        #expect(staggered.kind == nil)
        #expect(staggered.name == "Staggered")
    }

    @Test("No intent the panel can show states a number")
    func intentHasNoNumbers() throws {
        var panels: [FightSession.IntentPanel] = [.staggered]
        try FightSessionTests.everyPendingMove { _, _, _, session in panels.append(session.intentPanel) }
        #expect(panels.count > SpeciesRegistry.all.count * RevealState.allCases.count)
        for panel in panels {
            let text = FightCopy.intentText(for: panel)
            for string in text.visibleText {
                #expect(string.rangeOfCharacter(from: .decimalDigits) == nil, "\(panel): \(string)")
                #expect(FightSurfaceStyle.violations(in: string).isEmpty, "\(panel): \(string)")
            }
        }
    }

    /// The Anvil with nothing it resists. No species in the registry is like
    /// this, but the type allows it and a blank would read as a fault.
    static let unresisting = Species(
        id: anvil.id, name: anvil.name, kind: anvil.kind, tier: anvil.tier, biomes: anvil.biomes,
        lean: anvil.lean, weakness: anvil.weakness, resistances: [],
        maxHit: anvil.maxHit, accuracy: anvil.accuracy, defence: anvil.defence, hitPoints: anvil.hitPoints,
        moves: anvil.moves, pattern: anvil.pattern, escapeThreshold: anvil.escapeThreshold,
        art: anvil.art, drops: anvil.drops, isBoss: anvil.isBoss
    )

    @Test("The trait line reads ? for what is not known yet and NONE for a species that resists nothing",
          arguments: [
            (prayer: 39, state: RevealState.undiscovered, weakness: "?", anvil: "?", unresisting: "?"),
            (prayer: 40, state: .undiscovered, weakness: "CRUSH", anvil: "?", unresisting: "?"),
            (prayer: 60, state: .undiscovered, weakness: "CRUSH", anvil: "SLASH, PIERCE", unresisting: "NONE"),
            (prayer: 1, state: .encountered, weakness: "CRUSH", anvil: "SLASH, PIERCE", unresisting: "NONE")
          ])
    func traitText(prayer: Int, state: RevealState, weakness: String, anvil: String, unresisting: String) {
        let sight = AuraSight.sight(prayerLevel: prayer, revealState: state)
        for (species, resistances) in [(Self.anvil, anvil), (Self.unresisting, unresisting)] {
            #expect(FightCopy.traitText(for: FightSession.TraitLine(species: species, sight: sight))
                == "HITS HARD • WEAK: \(weakness) • RESISTS: \(resistances)")
        }
    }

    @Test("The weapon line speaks of the weakness from the moment the trait line names it")
    func weaponLine() {
        let hidden = AuraSight.sight(prayerLevel: 39, revealState: .undiscovered)
        #expect(FightCopy.weaponLine(nil, against: Self.anvil, sight: hidden)
            == "Bare hands: crush. Its weakness is unknown.")
        let seen = AuraSight.sight(prayerLevel: 40, revealState: .undiscovered)
        #expect(FightCopy.weaponLine(nil, against: Self.anvil, sight: seen)
            == "Bare hands: crush. It hits the weakness.")
        #expect(FightCopy.weaponLine("wood_axe", against: Self.anvil, sight: seen)
            == "Woodcutter's Axe: slash. It does not hit the weakness.")
    }

    @Test("Nothing shown of a species states a number, whatever the Prayer level and reveal state",
          arguments: [1, 39, 40, 59, 60, 79, 80, 99])
    func sightHasNoNumbers(prayer: Int) throws {
        try FightSessionTests.everyPendingMove(prayerLevel: prayer) { species, state, index, session in
            let shown = FightCopy.intentText(for: session.intentPanel).visibleText + [
                FightCopy.traitText(for: session.traitLine),
                FightCopy.weaponLine(nil, against: species, sight: session.sight)
            ]
            for string in shown {
                let context = "\(species.id.rawValue) \(state) move \(index): \(string)"
                #expect(string.rangeOfCharacter(from: .decimalDigits) == nil, "\(context)")
                #expect(FightSurfaceStyle.violations(in: string).isEmpty, "\(context)")
            }
        }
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
                .prayersFaded, .redeemed(healed: 10),
                .negated(move: species.moves[species.heaviestMoveIndex].name), .secondWind(healed: 10),
                .tempered(.staminaToChi, amount: 2, stamina: 3, chi: 9),
                .tempered(.chiToStamina, amount: 2, stamina: 5, chi: 7), .quickened,
                .ranAway(success: false, chancePercent: 50), .ranAway(success: true, chancePercent: 50),
                .buffExpired(effect: .accuracy), .ended(.won(drops: [])), .ended(.knockedOut), .ended(.fled)
            ] + PrayerRegistry.everyVersion.flatMap { [.prayerLit($0.id), .prayerSnuffed($0.id)] }
            samples += events.compactMap { FightCopy.line(for: $0, species: species) }
            samples += FightSession.AttackKind.allCases.map { FightCopy.gloss(for: $0) }
            samples.append(FightCopy.lean(species.lean))
        }
        for sample in samples {
            #expect(FightSurfaceStyle.violations(in: sample).isEmpty, "\(sample)")
        }
    }

    @Test("A former self's card says when and by how much, its trait line that nothing is hidden, and the ending what was between you")
    func formerSelf() throws {
        let former = FormerSelf(
            character: CombatStatistics.project(levelsBySkill: [:], weapon: nil), weapon: nil, armourDefence: 0,
            totalLevel: 512, totalLevelNow: 1_553
        )
        #expect(FightCopy.formerSelfLine == "As you were 90 days ago")
        #expect(FightCopy.formerSelfTotals(former) == "Total level 512 then, 1,553 now. You are 1,041 up.")
        func totals(then: Int, now: Int) -> String {
            FightCopy.formerSelfTotals(FormerSelf(
                character: former.character, weapon: nil, armourDefence: 0, totalLevel: then, totalLevelNow: now))
        }
        #expect(totals(then: 553, now: 512) == "Total level 553 then, 512 now. You are 41 down.")
        #expect(totals(then: 553, now: 553) == "Total level 553 then, 553 now. You are level with it.")

        func ending(_ ending: FormerSelfRecordPayload.Ending, then: Int, now: Int) -> [String] {
            [FightCopy.formerSelfEnding(ending, totalLevel: then, totalLevelNow: now),
             FightCopy.formerSelfMargin(ending, totalLevel: then, totalLevelNow: now)]
        }
        #expect(ending(.lost, then: 553, now: 512) == ["Beaten by who you were", "41 total levels down."])
        #expect(ending(.lost, then: 512, now: 513) == ["Beaten by who you were", "1 total level up."])
        #expect(ending(.won, then: 512, now: 553) == ["Outgrown", "Beaten by 41 total levels."])
        #expect(ending(.won, then: 512, now: 513) == ["Outgrown", "Beaten by 1 total level."])
        #expect(ending(.won, then: 553, now: 512) == ["Won", "41 total levels down."], "still weaker, whatever the cards did")
        #expect(ending(.fled, then: 553, now: 512) == ["Fled", "41 total levels down."])
        #expect(FightCopy.formerSelfStandsAgain(at: "The Causeway")
            == "It stands on the road again, on the way to The Causeway.")

        let species = former.species(rules: .default)
        let sight = AuraSight.sight(prayerLevel: 1, revealState: .killedRepeatedly)
        let traits = FightCopy.traitText(for: FightSession.TraitLine(species: species, sight: sight))
        #expect(traits.hasSuffix("WEAK: NONE • RESISTS: NONE"))
        #expect(FightCopy.weaponLine(nil, against: species, sight: sight) == "Bare hands: crush. It has no weakness.")
        for text in [FightCopy.formerSelfLine, FightCopy.formerSelfTotals(former), traits] {
            #expect(FightSurfaceStyle.violations(in: text).isEmpty, "\(text)")
        }
    }

    @Test("Fleeing says what it took, in plain words", arguments: [
        (stamina: 5, used: [], line: "Fleeing took 5 Stamina."),
        (stamina: 10, used: [ItemStack(itemID: "stew", quantity: 2), ItemStack(itemID: "bread", quantity: 1)],
         line: "Fleeing took 10 Stamina. You used up 2 × Stew, Bread."),
        (stamina: 0, used: [ItemStack(itemID: "stew", quantity: 1)], line: "You used up Stew."),
        (stamina: 0, used: [], line: "It cost you nothing but the fight.")
    ] as [(stamina: Int, used: [ItemStack], line: String)])
    func flightCost(stamina: Int, used: [ItemStack], line: String) {
        #expect(FightCopy.flightCost(stamina: stamina, used: used) == line)
        #expect(FightSurfaceStyle.violations(in: line).isEmpty)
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
        for line in ["Ward lit.", "Stone Skin lit.", "Quickening put out.", "Hammerfall does nothing.",
                     "Second Wind. +10.", "Temper. Chi +2.", "Temper. Stamina +2.", "Quickening. You act again.",
                     FightCopy.needsNewerApp, FightCopy.notRecorded] {
            #expect(entries.map(\.text).contains(line), "\(line)")
        }
        #expect(entries.map(\.text).contains("Hits hard"))
        #expect(entries.map(\.text).contains(FightCopy.maxHitLine(MaxHit.ceiling(of: Self.anvil))))
        #expect(entries.map(\.text).contains("HITS HARD • WEAK: CRUSH • RESISTS: ?"))
        #expect(entries.map(\.text).contains("Bare hands: crush. It hits the weakness."))
    }
}
