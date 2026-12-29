import Foundation
import IronroadCore
import Testing

@testable import IronroadAppOrchestration

@Suite("Bestiary presentation")
struct BestiaryPresentationTests {

    // MARK: A creature the registry has never heard of

    /// Written out by hand, so its card can only come from what was sent, and
    /// so a test can send what `Compendium.build` would not. Its Max Hits
    /// arrive from the first meeting, moves and all, the earliest a server's
    /// rules allow; its escape figure and coins are numbers nothing else has.
    private static func trollCard(
        tells: Bool, table: [DropEntry]?, seen: [ItemID] = [], maxHits: Bool = true
    ) -> SpeciesCardPayload {
        let bite = MaxHitCeiling(rulesVersion: 4, maximum: 27, withoutCritical: 18)
        let stomp = MaxHitCeiling(rulesVersion: 4, maximum: 42, withoutCritical: 28)
        return SpeciesCardPayload(
            name: "Marsh Troll", kind: "Troll", tier: 2, lean: .maxHit, weakness: .fire, resistances: [],
            accuracy: 31, defence: 17, hitPoints: 1_250, escapeThreshold: 7_777,
            ceiling: maxHits ? stomp : nil,
            moves: [
                BestiaryMovePayload(name: "Bite", tell: nil, ceiling: maxHits ? bite : nil),
                BestiaryMovePayload(name: "Stomp", tell: tells ? "The troll draws breath." : nil,
                                    ceiling: maxHits ? stomp : nil)
            ],
            dropsSeen: seen,
            dropTable: table.map { DropTable(coinsMinimum: 6_666, coinsMaximum: 8_888, entries: $0) }
        )
    }

    private static func troll(
        _ state: RevealState, won: Int = 0, isBoss: Bool = false, card: SpeciesCardPayload?
    ) -> SpeciesRecordPayload {
        SpeciesRecordPayload(speciesID: "marsh_troll", art: "species_marsh_troll", isBoss: isBoss, revealState: state,
                             fought: won + 2, killed: won, killedYou: 1, walkedPast: 3, card: card)
    }

    private static func payload(_ records: [SpeciesRecordPayload]) -> CompendiumPayload {
        CompendiumPayload(records: records, speciesCount: records.count, encounteredCount: records.count,
                          killedCount: records.count, killedRepeatedlyThreshold: 5)
    }

    /// The troll's card from an answer that matches `state`.
    private static func shown(
        _ state: RevealState, won: Int = 0, isBoss: Bool = false,
        seen: [ItemID] = [], table: [DropEntry] = [], maxHits: Bool = true
    ) throws -> BestiaryPresentation.Card {
        let known = state == .killedRepeatedly
        let card = trollCard(tells: known, table: known ? table : nil, seen: seen, maxHits: maxHits)
        let book = try BestiaryPresentation(payload: payload([troll(state, won: won, isBoss: isBoss, card: card)]))
        return try #require(book.slots.first?.card)
    }

    // MARK: Creatures the registry knows, through the server's own builder

    private static func counts(_ id: SpeciesID, fought: Int, won: Int, seen: [ItemID] = []) -> SpeciesRecordCounts {
        SpeciesRecordCounts(speciesID: id, fought: fought, killed: won, killedYou: 0, dropsSeen: seen)
    }

    private static func slot(
        _ counts: SpeciesRecordCounts, rules: CombatRules = .v6
    ) throws -> BestiaryPresentation.Slot {
        let book = try BestiaryPresentation(payload: Compendium.build(records: [counts], rules: rules))
        return try #require(book.slots.first { $0.id == counts.speciesID.rawValue })
    }

    // MARK: Reading what is on the page

    /// Every string anywhere in `value` but the three names no screen writes
    /// out, found by reflection so that a field added later cannot hide.
    private static func strings(in value: Any) -> [String] {
        if let text = value as? String { return [text] }
        return Mirror(reflecting: value).children.flatMap { child -> [String] in
            ["id", "art", "itemID"].contains(child.label) ? [] : strings(in: child.value)
        }
    }

    /// Whole words in any case: "Pie" is not in "PIERCE".
    private static func holds(_ texts: [String], _ phrase: String) -> Bool {
        let pattern = "(?<![A-Za-z])\(NSRegularExpression.escapedPattern(for: phrase))(?![A-Za-z])"
        return texts.contains { $0.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil }
    }

    // MARK: The book

    @Test("One slot for each creature, and a count of those met")
    func slots() throws {
        let sent = Compendium.build(records: [
            Self.counts("fell_wolf", fought: 1, won: 0), Self.counts("anvil", fought: 2, won: 1)
        ])
        let book = try BestiaryPresentation(payload: sent)
        #expect(BestiaryPresentation.title == "Bestiary")
        #expect(book.slots.count == sent.records.count)
        #expect(Set(book.slots.map { [$0.id, $0.art] }) == Set(sent.records.map { [$0.speciesID, $0.art] }))
        #expect(Set(book.slots.filter { $0.card != nil }.map(\.id)) == ["anvil", "fell_wolf"])
        #expect(book.metCount == 2)
        #expect(book.metText == "2 / \(SpeciesRegistry.all.count) MET")
    }

    /// The server lists the bosses first and the rest by tier. In that order
    /// every silhouette between The Anvil and a Moor Bandit is a boss and none
    /// after the bandit is, and each creature met makes that plainer.
    @Test("A creature keeps one place whatever order is sent, and the place does not say it is a boss")
    func places() throws {
        let sent = Compendium.build(records: [])
        let book = try BestiaryPresentation(payload: sent)
        let turned = CompendiumPayload(
            records: sent.records.reversed(), speciesCount: sent.speciesCount, encounteredCount: sent.encounteredCount,
            killedCount: sent.killedCount, killedRepeatedlyThreshold: sent.killedRepeatedlyThreshold
        )
        #expect(try BestiaryPresentation(payload: turned) == book)
        // Worked out outside the app, so an order that changed at each launch
        // would show.
        let some = ["moor_bandit", "reeve", "anvil", "moss_witch", "fell_wolf"]
        #expect(book.slots.map(\.id).filter(some.contains) == some)

        // Going down the book, one block of bosses would change over twice at
        // most.
        let bosses = Set(SpeciesRegistry.bosses.map(\.id.rawValue))
        let isBoss = book.slots.map { bosses.contains($0.id) }
        #expect(zip(isBoss, isBoss.dropFirst()).filter { $0 != $1 }.count > 2)
    }

    @Test("A slot not yet met is its drawing and nothing else", arguments: SpeciesRegistry.all.map(\.id))
    func undiscovered(id: SpeciesID) throws {
        let slot = try Self.slot(Self.counts(id, fought: 0, won: 0))
        #expect(slot.art == SpeciesRegistry.species(id)?.art)
        #expect(slot.card == nil)
        #expect(Self.strings(in: slot).isEmpty)
        #expect(slot.visibleText.isEmpty)
        // Nothing beside the card can say more, such as that it is a boss.
        #expect(Mirror(reflecting: slot).children.map(\.label) == ["id", "art", "card", "walkedPast"])
    }

    @Test("Walking past is counted beside won and lost, teaches nothing, and is counted on a dark shape too")
    func walkedPast() throws {
        func slot(_ id: SpeciesID, fought: Int, won: Int = 0, walkedPast: Int) throws -> BestiaryPresentation.Slot {
            try Self.slot(SpeciesRecordCounts(
                speciesID: id, fought: fought, killed: won, killedYou: 0, dropsSeen: [], walkedPast: walkedPast))
        }
        let seen = try slot("moor_bandit", fought: 0, walkedPast: 1_250)
        #expect(seen.card == nil)
        #expect(seen.visibleText == ["Walked past 1,250"])

        let fought = try slot("moor_bandit", fought: 3, won: 1, walkedPast: 3)
        #expect(fought.walkedPast == nil, "its card says so")
        #expect(fought.card?.record.map(\.visibleText)
            == [["Won", "1"], ["Lost", "0"], ["Fled", "2"], ["Walked past", "3"]])
        #expect(try slot("moor_bandit", fought: 1, walkedPast: 0).card?.record.last?.visibleText == ["Walked past", "0"])
        #expect(try slot("anvil", fought: 1, walkedPast: 0).card?.record.map(\.label) == ["Won", "Lost", "Fled"],
                "nobody can walk past a boss")
        // The number met is of creatures fought.
        #expect(try BestiaryPresentation(payload: Compendium.build(records: [SpeciesRecordCounts(
            speciesID: "moor_bandit", fought: 0, killed: 0, killedYou: 0, dropsSeen: [], walkedPast: 3)])).metCount == 0)
    }

    // MARK: A card in each state

    @Test("The first meeting shows who it is, how it fights and how the fights went, with ? for the rest")
    func firstMeeting() throws {
        let card = try Self.shown(.encountered)
        #expect(!card.isBoss)
        #expect(card.visibleText == [
            "Marsh Troll", "Troll • Tier 2", "HITS HARD • WEAK: FIRE • RESISTS: NONE",
            "Hit points", "1,250", "Accuracy", "31", "Defence", "17",
            "Max Hit 42 with a critical, 28 without. Before your defence and Block.",
            "Won", "0", "Lost", "1", "Fled", "1", "Walked past", "3",
            "0 / 5 wins to learn the rest",
            "Bite", "Warning", "?", "Max Hit ?",
            "Stomp", "Warning", "?", "Max Hit ?",
            "Drops", "?"
        ])
    }

    @Test("The trait line and the Max Hit are the fight's own, word for word", arguments: SpeciesRegistry.all.map(\.id))
    func fightWords(id: SpeciesID) throws {
        let species = try #require(SpeciesRegistry.species(id))
        let card = try #require(try Self.slot(Self.counts(id, fought: 1, won: 0)).card)
        let met = AuraSight.sight(prayerLevel: LevelCurve.minimumLevel, revealState: .encountered)
        #expect(card.traitLine == FightCopy.traitText(for: FightSession.TraitLine(species: species, sight: met)))
        #expect(card.maxHit == FightCopy.maxHitLine(MaxHit.ceiling(of: species, rules: .v6)))
    }

    @Test("A win adds the drops seen, by name alone, and nothing about the moves")
    func afterAWin() throws {
        let met = try Self.shown(.encountered)
        let beaten = try Self.shown(.killed, won: 2, seen: ["stew", "rusted_dirk"])
        #expect(beaten.drops.title == "Drops seen")
        #expect(beaten.drops.rows.map(\.itemID) == ["stew", "rusted_dirk"])
        #expect(beaten.drops.rows.map(\.name) == ["Stew", "Rusted Dirk"])
        #expect(beaten.drops.rows.allSatisfy { $0.isSeen && $0.quantity == nil && $0.rate == nil })
        #expect(beaten.drops.note == nil)
        #expect(beaten.moves == met.moves)
    }

    @Test("Knowing everything adds each move's Max Hit and warning, and every drop with how many and how often")
    func everythingKnown() throws {
        let card = try Self.shown(.killedRepeatedly, won: 6, isBoss: true, seen: ["bread", "coins", "stew"], table: [
            DropEntry(itemID: "stew", minimum: 1, maximum: 3, perMille: 600), DropEntry(itemID: "plate_helm", perMille: 25)
        ])
        #expect(card.isBoss)
        #expect(card.visibleText == [
            "Marsh Troll", "Boss • Troll • Tier 2", "HITS HARD • WEAK: FIRE • RESISTS: NONE",
            "Hit points", "1,250", "Accuracy", "31", "Defence", "17",
            "Max Hit 42 with a critical, 28 without. Before your defence and Block.",
            "Won", "6", "Lost", "1", "Fled", "1",
            "Bite", "Warning", "None", "Max Hit 27 with a critical, 18 without. Before your defence and Block.",
            "Stomp", "Warning", "The troll draws breath.",
            "Max Hit 42 with a critical, 28 without. Before your defence and Block.",
            // Bread has dropped before but is not in the table now: the find
            // stays on the card, with no rate to give.
            "Drops", "Stew", "1 to 3", "60%", "Plate Helm", "1", "2.5%", "Bread"
        ])
        #expect(card.drops.rows.map(\.isSeen) == [true, false, true])
        #expect(card.drops.note == nil)
    }

    @Test("The state sent decides what shows, never the counts beside it")
    func stateDecides() throws {
        let behind = try Self.shown(.killed, won: 9)
        #expect(behind.moves.map(\.warning.value) == ["?", "?"])
        #expect(behind.drops.title == "Drops seen")
        let ahead = try Self.shown(.killedRepeatedly, won: 1)
        #expect(ahead.moves.map(\.warning.value) == ["None", "The troll draws breath."])
        #expect(ahead.progress == nil)
    }

    @Test("A boss gives up everything at its first win; anything else counts its wins towards five", arguments: [
        (id: "anvil", won: 0, known: false, progress: nil),
        (id: "anvil", won: 1, known: true, progress: nil),
        (id: "moor_bandit", won: 0, known: false, progress: "0 / 5 wins to learn the rest"),
        (id: "moor_bandit", won: 1, known: false, progress: "1 / 5 wins to learn the rest"),
        (id: "moor_bandit", won: 4, known: false, progress: "4 / 5 wins to learn the rest"),
        (id: "moor_bandit", won: 5, known: true, progress: nil)
    ] as [(id: SpeciesID, won: Int, known: Bool, progress: String?)])
    func wins(id: SpeciesID, won: Int, known: Bool, progress: String?) throws {
        let card = try #require(try Self.slot(Self.counts(id, fought: 6, won: won)).card)
        #expect(card.progress == progress)
        #expect(card.moves.allSatisfy { $0.warning.value == "?" } == !known)
        #expect(card.drops.rows.contains { $0.rate != nil } == known)
    }

    @Test("The number of wins needed is the server's")
    func threshold() throws {
        let card = try Self.slot(Self.counts("moor_bandit", fought: 2, won: 1),
                                 rules: CombatRules(killedRepeatedlyThreshold: 3)).card
        #expect(card?.progress == "1 / 3 wins to learn the rest")
    }

    /// Before 22 December 2026 a boss took five wins like anything else, and
    /// before 23 September no Max Hit was sent.
    @Test("An older server's beaten boss shows what that server sent, with no count towards five")
    func olderServer() throws {
        let beaten = try Self.shown(.killed, won: 1, isBoss: true, seen: ["iron_maul"], maxHits: false)
        #expect(beaten.typeLine == "Boss • Troll • Tier 2")
        #expect(beaten.progress == nil)
        #expect(beaten.maxHit == nil)
        #expect(beaten.moves.map(\.warning.value) == ["?", "?"])
        #expect(beaten.moves.map(\.maxHit) == ["Max Hit ?", "Max Hit ?"])
        #expect(beaten.drops.rows.map(\.name) == ["Iron Maul"])

        let known = try Self.shown(.killedRepeatedly, won: 5, isBoss: true, maxHits: false)
        #expect(known.maxHit == nil)
        #expect(known.moves.map(\.maxHit) == [nil, nil])
        #expect(known.moves.map(\.warning.value) == ["None", "The troll draws breath."])
    }

    // MARK: Drops

    @Test("Not known, none yet and none at all each read differently", arguments: [
        (state: .encountered, title: "Drops", note: "?"),
        (state: .killed, title: "Drops seen", note: "None yet"),
        (state: .killedRepeatedly, title: "Drops", note: "None")
    ] as [(state: RevealState, title: String, note: String)])
    func noDrops(state: RevealState, title: String, note: String) throws {
        let drops = try Self.shown(state).drops
        #expect(drops.title == title)
        #expect(drops.rows.isEmpty)
        #expect(drops.note == note)
    }

    @Test("Coins alone read as no drops, and neither their name nor their range shows")
    func coinsOnly() throws {
        let beaten = try Self.shown(.killed, won: 1, seen: ["coins"])
        #expect(beaten.drops.note == "None yet")
        let known = try Self.shown(.killedRepeatedly, won: 5, seen: ["coins"], table: [
            DropEntry(itemID: "coins", minimum: 6_666, maximum: 8_888, perMille: 1_000)
        ])
        #expect(known.drops.note == "None")
        for card in [beaten, known] {
            #expect(card.drops.rows.isEmpty)
            for hidden in ["coins", "6666", "6,666", "8888", "8,888"] {
                #expect(!Self.holds(Self.strings(in: card), hidden), "\(hidden)")
            }
        }
    }

    @Test("A creature this build does not know shows from its card; an item it does not know is left out")
    func unknownToThisBuild() throws {
        try #require(SpeciesRegistry.species("marsh_troll") == nil)
        try #require(ItemCatalog.item("moon_dust") == nil)
        let beaten = try Self.shown(.killed, won: 1, seen: ["moon_dust", "stew"])
        #expect(beaten.name == "Marsh Troll")
        #expect(beaten.drops.rows.map(\.name) == ["Stew"])
        let dust = DropEntry(itemID: "moon_dust", perMille: 500)
        let known = try Self.shown(.killedRepeatedly, won: 5, table: [dust, DropEntry(itemID: "stew", perMille: 300)])
        #expect(known.drops.rows.map(\.name) == ["Stew"])

        // With no name to give, saying "None" would be untrue.
        for drops in [try Self.shown(.killed, won: 1, seen: ["moon_dust"]).drops,
                      try Self.shown(.killedRepeatedly, won: 5, table: [dust]).drops] {
            #expect(drops.rows.isEmpty)
            #expect(drops.note == "?")
        }
    }

    @Test("A rate per thousand reads as a percentage", arguments: [
        (perMille: 1, rate: "0.1%"), (perMille: 20, rate: "2%"), (perMille: 25, rate: "2.5%"),
        (perMille: 60, rate: "6%"), (perMille: 350, rate: "35%"), (perMille: 1_000, rate: "100%")
    ])
    func rates(perMille: Int, rate: String) throws {
        let card = try Self.shown(.killedRepeatedly, won: 5, table: [DropEntry(itemID: "stew", perMille: perMille)])
        #expect(card.drops.rows.map(\.rate) == [rate])
    }

    @Test("A quantity is one figure, or the least and the most", arguments: [
        (minimum: 1, maximum: 1, quantity: "1"), (minimum: 2, maximum: 2, quantity: "2"),
        (minimum: 2, maximum: 4, quantity: "2 to 4")
    ])
    func quantities(minimum: Int, maximum: Int, quantity: String) throws {
        let entry = DropEntry(itemID: "stew", minimum: minimum, maximum: maximum, perMille: 500)
        #expect(try Self.shown(.killedRepeatedly, won: 5, table: [entry]).drops.rows.map(\.quantity) == [quantity])
    }

    @Test("Armour a win may leave is a row for each grade, and a creature met again says when it falls")
    func gear() throws {
        func drops(_ id: SpeciesID, won: Int, seen: [ItemID] = []) throws -> BestiaryPresentation.Drops {
            let sent = Compendium.build(records: [Self.counts(id, fought: won, won: won, seen: seen)], outfits: .live)
            let book = try BestiaryPresentation(payload: sent)
            return try #require(book.slots.first { $0.id == id.rawValue }?.card).drops
        }
        let bandit = try drops("moor_bandit", won: 5, seen: ["leather_jerkin"])
        let row = try #require(bandit.rows.first { $0.name.hasPrefix("Any ") })
        #expect(row.name == "Any Leather piece" && row.quantity == "1" && row.rate != nil && row.isSeen)
        #expect(bandit.rows.filter { $0.name == "Leather Jerkin" }.map(\.rate) == [nil], "found, and its old rate is gone")
        #expect(bandit.gearNote != nil)

        let boss = try drops("anvil", won: 1)
        let grades = boss.rows.filter { $0.name.hasPrefix("Any ") }
        #expect(grades.map(\.name) == ["Any Leather piece", "Any Ironbound piece"])
        #expect(grades.allSatisfy { !$0.isSeen })
        #expect(boss.gearNote == nil, "a boss is beaten once")
        #expect(try drops("moor_bandit", won: 1).rows.isEmpty)
    }

    @Test("What else a win may leave has a row and a chance for each thing, and one for all the junk")
    func finds() throws {
        func drops(_ id: SpeciesID, won: Int, seen: [ItemID] = []) throws -> BestiaryPresentation.Drops {
            let sent = Compendium.build(records: [Self.counts(id, fought: won, won: won, seen: seen)], outfits: .live)
            let book = try BestiaryPresentation(payload: sent)
            return try #require(book.slots.first { $0.id == id.rawValue }?.card).drops
        }
        let bandit = try drops("moor_bandit", won: 5, seen: ["sandbag_cosh", "odd_glove"])
        let cosh = bandit.rows.filter { $0.name == "Sandbag Cosh" }
        #expect(cosh.map(\.rate) == ["1 in 60"] && cosh.first?.isSeen == true, "one row, though it has been found")
        #expect(bandit.rows.first { $0.name == "Heather Kilt" }?.rate == "1 in 3,000")
        #expect(!bandit.rows.contains { $0.name == "Larch Caber" }, "found only in harder country")
        let junk = try #require(bandit.rows.last)
        #expect(junk.name == "Odds and ends" && junk.rate == "1 in 4" && junk.isSeen)
        #expect(!Self.strings(in: bandit).contains("Bent Collar Clip"))

        let king = try drops("quarry_king", won: 1)
        #expect(king.rows.first { $0.name == "Wheelwright's Axle" }?.rate == "1 in 25")
        #expect(try drops("moor_bandit", won: 1).rows.isEmpty, "nothing before the creature is known")
    }

    // MARK: Nothing early, and some things never

    /// The builder holds most of this back itself, so it also runs under rules
    /// that send every move's Max Hit from the first meeting.
    @Test("No state shows what only a later one earns", arguments: SpeciesRegistry.all.map(\.id))
    func nothingEarly(id: SpeciesID) throws {
        let species = try #require(SpeciesRegistry.species(id))
        let table = try species.drops.entries.map { (id: $0.itemID, name: try #require(ItemCatalog.item($0.itemID)).name) }
        let seen = try #require(table.first)
        for rules in [CombatRules.v6, CombatRules(moveMaxHitRevealState: .encountered)] {
            for (fought, won) in [(0, 0), (2, 0), (3, 1), (8, 4), (9, 5)] {
                let step = "\(id.rawValue), \(won) wins from \(fought)"
                let known = won >= (species.isBoss ? 1 : 5)
                let slot = try Self.slot(Self.counts(id, fought: fought, won: won, seen: [seen.id]), rules: rules)
                let text = Self.strings(in: slot)
                let moveText = Self.strings(in: slot.card?.moves ?? [])
                // The registry of words and the copy rules read `visibleText`.
                #expect(slot.visibleText.sorted() == text.sorted(), "\(step)")

                #expect(Self.holds(text, species.name) == (fought > 0), "\(step)")
                for tell in species.moves.compactMap(\.tell) {
                    #expect(Self.holds(text, tell) == known, "\(step)")
                }
                // A creature's own Max Hit is its heaviest move's, so a move's
                // is looked for among the moves.
                #expect(moveText.contains { $0.contains(where: \.isNumber) } == known, "\(step)")
                for move in species.moves {
                    let line = FightCopy.maxHitLine(MaxHit.ceiling(of: move, species: species, rules: rules))
                    #expect(moveText.contains(line) == known, "\(step)")
                }
                for item in table {
                    #expect(Self.holds(text, item.name) == (known || (won > 0 && item.id == seen.id)), "\(step): \(item.name)")
                }
                #expect(text.contains { $0.contains("%") } == known, "\(step)")
            }
        }
    }

    @Test("The server first sends a move's Max Hit in the state the card shows it")
    func maxHitRulesAgree() {
        #expect(CombatRules.default.moveMaxHitRevealState == .killedRepeatedly,
                "The card waits for this state itself, so BestiaryPresentation.Move has to change too")
    }

    @Test("No state shows an id, or the escape figure Flee no longer uses", arguments: [
        RevealState.encountered, .killed, .killedRepeatedly
    ])
    func neverShown(state: RevealState) throws {
        let text = Self.strings(in: try Self.shown(
            state, won: 1, seen: state == .encountered ? [] : ["rusted_dirk"],
            table: [DropEntry(itemID: "plate_helm", perMille: 25)]
        ))
        for hidden in ["marsh_troll", "species_marsh_troll", "rusted_dirk", "plate_helm", "7777", "7,777"] {
            #expect(!Self.holds(text, hidden), "\(hidden)")
        }
    }

    // MARK: Answers it refuses

    @Test("A creature listed twice, or a card that does not match its state, refuses the book", arguments: [
        (what: "a creature listed twice", records: [troll(.undiscovered, card: nil), troll(.undiscovered, card: nil)]),
        (what: "a card before the first meeting",
         records: [troll(.undiscovered, card: trollCard(tells: false, table: nil))]),
        (what: "no card after the first meeting", records: [troll(.encountered, card: nil)]),
        (what: "drops seen before a win",
         records: [troll(.encountered, card: trollCard(tells: false, table: nil, seen: ["stew"]))]),
        (what: "a warning before everything is known",
         records: [troll(.killed, won: 1, card: trollCard(tells: true, table: nil))]),
        (what: "the full table before everything is known",
         records: [troll(.killed, won: 1, card: trollCard(tells: false, table: []))]),
        (what: "no full table once everything is known",
         records: [troll(.killedRepeatedly, won: 5, card: trollCard(tells: true, table: nil))])
    ])
    func refused(what: String, records: [SpeciesRecordPayload]) {
        #expect(throws: BestiaryPresentation.InvalidPayload.self, "\(what)") {
            try BestiaryPresentation.validate(Self.payload(records))
        }
        #expect(throws: BestiaryPresentation.InvalidPayload.self, "\(what)") {
            try BestiaryPresentation(payload: Self.payload(records))
        }
    }

    /// Shown, these would read "0%", "-2.-5%", "100.1%", "0 to 1" and "3 to 1".
    @Test("One drop that could not happen refuses the book", arguments: [
        DropEntry(itemID: "stew", perMille: 0), DropEntry(itemID: "stew", perMille: -25),
        DropEntry(itemID: "stew", perMille: 1_001), DropEntry(itemID: "stew", minimum: 0, perMille: 500),
        DropEntry(itemID: "stew", minimum: 3, maximum: 1, perMille: 500)
    ])
    func impossibleDrop(entry: DropEntry) {
        #expect(throws: BestiaryPresentation.InvalidPayload.self) {
            try Self.shown(.killedRepeatedly, won: 5, table: [DropEntry(itemID: "bread", perMille: 300), entry])
        }
    }

    // MARK: The preview and the words

    @Test("The preview book has a creature in each state and a beaten boss")
    func preview() throws {
        let cards = BestiaryPresentation.preview.slots.map(\.card)
        #expect(cards.contains(nil))
        let creatures = cards.compactMap { $0 }.filter { !$0.isBoss }
        #expect(creatures.map(\.drops.title) == ["Drops", "Drops seen", "Drops"])
        #expect(creatures.map(\.drops.rows.isEmpty) == [true, false, false])
        #expect(creatures.map { $0.progress == nil } == [false, false, true])
        let bosses = cards.compactMap { $0 }.filter(\.isBoss)
        #expect(bosses.count == 1)
        // Some of its drops found and some not, each with its rate.
        let drops = try #require(bosses.first).drops.rows
        #expect(Set(drops.map(\.isSeen)) == [true, false])
        #expect(drops.allSatisfy { $0.rate != nil })
    }

    @Test("The score with your former selves leads, then every meeting, the latest first; before the first there are none")
    func formerSelves() throws {
        #expect(try BestiaryPresentation(payload: Compendium.build(records: [])).formerSelves.isEmpty)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        // 1 May 2027, and the days after it.
        func day(_ days: Double) -> Date { Date(timeIntervalSince1970: 1_809_172_800 + days * 86_400) }
        let book = try BestiaryPresentation(payload: Compendium.build(records: [], formerSelves: [
            FormerSelfRecordPayload(ending: .walkedPast, totalLevel: 553, totalLevelNow: 512, date: day(0)),
            FormerSelfRecordPayload(ending: .lost, totalLevel: 553, totalLevelNow: 512, date: day(1)),
            FormerSelfRecordPayload(ending: .lost, totalLevel: 553, totalLevelNow: 553, date: day(2)),
            FormerSelfRecordPayload(ending: .fled, totalLevel: 512, totalLevelNow: 513, date: day(3)),
            FormerSelfRecordPayload(ending: .won, totalLevel: 553, totalLevelNow: 552, date: day(4)),
            FormerSelfRecordPayload(ending: .won, totalLevel: 512, totalLevelNow: 553, date: day(370))
        ]), now: day(370), calendar: calendar)
        #expect(book.formerSelves == [
            "You 2, who you were 2.",
            "Outgrown. Beaten by 41 total levels. 5 May.",
            "Won. 1 total level down. 5 May 2027.",
            "Fled. 1 total level up. 4 May 2027.",
            "Beaten by who you were. The same total level. 3 May 2027.",
            "Beaten by who you were. 41 total levels down. 2 May 2027.",
            "Walked past. 41 total levels down. 1 May 2027."
        ])
        #expect(book.slots.count == SpeciesRegistry.all.count)
        #expect(book.metCount == 0)
    }

    @Test("Every word the book can show is registered and passes the copy rules")
    func registeredCopyPassesPolicy() throws {
        BestiaryPresentation.registerDisplayStrings()
        let entries = DisplayCopyRegistry.allDisplayStrings().filter { $0.context == "bestiary" }.map(\.text)
        let titles = [BestiaryPresentation.title, BestiaryPresentation.landsTitle, BestiaryPresentation.movesTitle,
                      BestiaryPresentation.formerSelvesTitle]
        #expect(Set(entries).isSuperset(of: titles))
        #expect(entries.contains { $0.hasSuffix(" MET") })
        for (fought, won, outfits) in [(1, 0, nil), (1, 1, nil), (5, 5, nil), (5, 5, OutfitLadder.live)] as [(Int, Int, OutfitLadder?)] {
            let book = try BestiaryPresentation(payload: Compendium.build(
                records: SpeciesRegistry.all.map { Self.counts($0.id, fought: fought, won: won) }, outfits: outfits
            ))
            let words = book.slots.flatMap(\.visibleText).filter { !$0.allSatisfy(\.isNumber) }
            let missing = Set(words).subtracting(entries)
            #expect(missing.isEmpty, "\(won) wins: \(missing.sorted())")
        }
        for text in entries {
            #expect(DisplayCopyPolicy.violations(in: text, context: "bestiary").isEmpty, "\(text)")
            #expect(FightSurfaceStyle.violations(in: text).isEmpty, "\(text)")
            #expect(DeveloperWords.found(in: text).isEmpty, "\(text)")
        }
        let lands = DisplayCopyRegistry.allDisplayStrings().filter { $0.context == "biomes" }.map(\.text)
        #expect(lands.count == WorldRegistry.biomes.count * 2)
        for text in lands {
            #expect(DisplayCopyPolicy.violations(in: text, context: "biomes").isEmpty, "\(text)")
        }
    }

    @Test("The lands walked are the server's own words, and an older server's silence is an empty page")
    func lands() throws {
        let walked = try BestiaryPresentation(payload: Compendium.build(records: [], walkedBiomes: ["lowland_moor"]))
        #expect(walked.lands.map(\.id) == ["lowland_moor"])
        #expect(try BestiaryPresentation(payload: Self.payload([])).lands.isEmpty)
    }
}
