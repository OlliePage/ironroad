import Foundation
import IronroadCore

/// What the bestiary shows: a slot for every creature and, for each one met, a
/// card of what fights against it have earned. Pure, so the rules the phone
/// applies to a `GET /fights/records` read are tested without SwiftUI.
///
/// The book is built from that read alone, never from `SpeciesRegistry`, which
/// knows what the player has not earned. "?" is only ever "not known yet", as
/// it is in the fight; "None" is known to be nothing.
public struct BestiaryPresentation: Sendable, Equatable {
    public struct InvalidPayload: Error, Equatable {}

    public static let title = "Bestiary"
    /// Over the score with the former selves met, and a line for each.
    public static let formerSelvesTitle = "Your former selves"
    private static let unknown = "?"

    public struct Slot: Sendable, Equatable, Identifiable {
        /// The id and the drawing's key both name the creature, so neither is
        /// ever written out.
        public let id: String
        public let art: String
        /// Nil until the creature is met: the slot is then a silhouette that
        /// does not open, and neither what is beside it nor where it stands
        /// says more, not even that it is a boss.
        public let card: Card?
        /// "Walked past 3", in place of the name of a creature seen on the road
        /// and never fought. Nil once it has a card, which counts them itself.
        public let walkedPast: String?

        init(_ record: SpeciesRecordPayload, winsNeeded: Int) {
            id = record.speciesID
            art = record.art
            card = record.card.map { Card(record, $0, winsNeeded: winsNeeded) }
            let passed = record.walkedPast ?? 0
            walkedPast = card == nil && passed > 0 ? "\(Card.walkedPast) \(CountFormat.whole(passed))" : nil
        }

        var visibleText: [String] { card?.visibleText ?? [walkedPast].compactMap(\.self) }
    }

    /// A label and what goes beside it.
    public struct Fact: Sendable, Equatable {
        public let label: String
        public let value: String

        init(_ label: String, _ value: String) {
            self.label = label
            self.value = value
        }

        init(_ label: String, _ count: Int) { self.init(label, CountFormat.whole(count)) }

        var visibleText: [String] { [label, value] }
    }

    public struct Card: Sendable, Equatable {
        public let name: String
        /// "Boss • Construct • Tier 1".
        public let typeLine: String
        public let isBoss: Bool
        /// The fight's own line, word for word and in its capitals: how it
        /// fights, what it is weak to and what it resists.
        public let traitLine: String
        /// Hit points, accuracy and defence.
        public let stats: [Fact]
        /// Nil when the server is too old to send it.
        public let maxHit: String?
        /// Won, lost, fled and walked past. The last is left out for a boss,
        /// which nobody can walk past, and by a server too old to count it.
        public let record: [Fact]
        static let walkedPast = "Walked past"
        /// The wins so far and how many it takes. Nil once everything is known,
        /// and always for a boss, whose first win teaches all of it.
        public let progress: String?
        public let moves: [Move]
        public let drops: Drops

        init(_ record: SpeciesRecordPayload, _ card: SpeciesCardPayload, winsNeeded: Int) {
            let known = record.revealState == .killedRepeatedly
            name = card.name
            typeLine = (record.isBoss ? "Boss • " : "") + "\(card.kind) • Tier \(card.tier)"
            isBoss = record.isBoss
            traitLine = FightCopy.traitText(for: FightSession.TraitLine(card))
            stats = [Fact("Hit points", card.hitPoints), Fact("Accuracy", card.accuracy), Fact("Defence", card.defence)]
            maxHit = card.ceiling.map(FightCopy.maxHitLine)
            let endings = [Fact("Won", record.killed), Fact("Lost", record.killedYou), Fact("Fled", record.fled)]
            let passed = record.isBoss ? nil : record.walkedPast.map { Fact(Self.walkedPast, $0) }
            self.record = endings + [passed].compactMap(\.self)
            progress = known || record.isBoss
                ? nil : "\(CountFormat.whole(record.killed)) / \(CountFormat.whole(winsNeeded)) wins to learn the rest"
            moves = card.moves.map { Move($0, known: known) }
            drops = Drops(card, state: record.revealState, isBoss: record.isBoss)
        }

        var visibleText: [String] {
            var text = [name, typeLine, traitLine]
            text += stats.flatMap(\.visibleText)
            if let maxHit { text.append(maxHit) }
            text += record.flatMap(\.visibleText)
            if let progress { text.append(progress) }
            text += moves.flatMap(\.visibleText)
            return text + drops.visibleText
        }
    }

    public struct Move: Sendable, Equatable {
        public let name: String
        /// The line the fight shows before this move lands.
        public let warning: Fact
        /// Nil when the server is too old to send it.
        public let maxHit: String?

        /// The one place that decides what a move gives away. Its name shows
        /// from the first meeting, because the fight's log names each move once
        /// it lands (docs/superpowers/plans/2026-09-23-fi-telegraph.md). The
        /// rest is "?" for every move alike, so a card cannot show which one
        /// has a warning. The server holds a move's Max Hit back by a rule of
        /// its own, `CombatRules.moveMaxHitRevealState`: showing it sooner
        /// means changing both.
        init(_ move: BestiaryMovePayload, known: Bool) {
            name = move.name
            warning = Fact("Warning", known ? move.tell ?? "None" : unknown)
            maxHit = known ? move.ceiling.map(FightCopy.maxHitLine) : "Max Hit \(unknown)"
        }

        var visibleText: [String] {
            var text = [name] + warning.visibleText
            if let maxHit { text.append(maxHit) }
            return text
        }
    }

    public struct Drops: Sendable, Equatable {
        /// "Drops seen" after a win, while others may be still to come.
        public let title: String
        public let rows: [Drop]
        /// Stands in for the rows when there are none: "?" before the first
        /// win, "None yet" after it, "None" for a creature that drops nothing.
        public let note: String?
        /// Beside what a win over the same creature may not leave again: its
        /// armour and its finds.
        public let gearNote: String?

        init(_ card: SpeciesCardPayload, state: RevealState, isBoss: Bool) {
            let table = card.dropTable?.entries ?? []
            var rows = table.compactMap { Drop($0.itemID, entry: $0, isSeen: card.dropsSeen.contains($0.itemID)) }
            // A find that has since left the table stays: no state takes away
            // what the one before it showed.
            // One with a rate of its own is a row further down.
            let finds = card.finds ?? []
            let rated = Set(table.map(\.itemID) + finds.filter { $0.itemIDs.count == 1 }.flatMap(\.itemIDs))
            for itemID in card.dropsSeen where !rated.contains(itemID) {
                if let find = Drop(itemID, entry: nil, isSeen: true) { rows.append(find) }
            }
            var gear = (card.gear ?? []).compactMap { Drop($0, seen: card.dropsSeen) }
            gear += finds.compactMap { Drop($0, seen: card.dropsSeen) }
            rows += gear
            // A boss is only ever beaten once.
            gearNote = gear.isEmpty || isBoss ? nil : BestiaryPresentation.gearNote
            self.rows = rows
            title = state == .killed ? "Drops seen" : "Drops"

            // Something dropped that this build cannot name, so "None" would
            // be untrue.
            let isUnnamed = (card.dropsSeen + table.map(\.itemID)).contains { $0 != ItemCatalog.coins }
            if !rows.isEmpty {
                note = nil
            } else if state < .killed || isUnnamed {
                note = unknown
            } else {
                note = state == .killed ? "None yet" : "None"
            }
        }

        var visibleText: [String] {
            var text = [title] + rows.flatMap(\.visibleText)
            if let note { text.append(note) }
            if let gearNote { text.append(gearNote) }
            return text
        }
    }

    public struct Drop: Sendable, Equatable {
        /// For the item's picture; never written out.
        public let itemID: ItemID
        public let name: String
        /// "1", or "1 to 3". Nil until everything is known, as `rate` is.
        public let quantity: String?
        /// "2.5%", or "1 in 60" for a find.
        public let rate: String?
        /// False for a drop still to come.
        public let isSeen: Bool

        /// Nil for an item this build does not know, and for coins: they are
        /// gone from the game (Ollie, 24 September 2026), but old wins still
        /// list them. The table's coin range is never read at all.
        init?(_ itemID: ItemID, entry: DropEntry?, isSeen: Bool) {
            guard itemID != ItemCatalog.coins, let item = ItemCatalog.item(itemID) else { return nil }
            self.itemID = itemID
            name = item.name
            quantity = entry.map { $0.minimum == $0.maximum ? "\($0.minimum)" : "\($0.minimum) to \($0.maximum)" }
            rate = entry.map { Self.percentage(perMille: $0.perMille) }
            self.isSeen = isSeen
        }

        /// "Any Leather piece", under the picture of the first this build
        /// knows. Nil when it knows none of them.
        init?(_ gear: GearChancePayload, seen: [ItemID]) {
            guard let first = gear.itemIDs.first(where: { ItemCatalog.item($0) != nil }) else { return nil }
            itemID = first
            name = "Any \(gear.grade) piece"
            quantity = "1"
            rate = Self.percentage(perMille: gear.perMille)
            isSeen = gear.itemIDs.contains(where: seen.contains)
        }

        /// The item, or "Odds and ends" for the junk, which is one roll for any
        /// of them. Nil when this build knows none.
        init?(_ find: WildFind, seen: [ItemID]) {
            guard let first = find.itemIDs.first(where: { ItemCatalog.item($0) != nil }) else { return nil }
            itemID = first
            name = find.itemIDs.count == 1 ? ItemCatalog.name(of: first) : "Odds and ends"
            quantity = "1"
            rate = "1 in \(CountFormat.whole(find.oneIn))"
            isSeen = find.itemIDs.contains(where: seen.contains)
        }

        private static func percentage(perMille: Int) -> String {
            let tenths = perMille % 10
            return tenths == 0 ? "\(perMille / 10)%" : "\(perMille / 10).\(tenths)%"
        }

        var visibleText: [String] { [name] + [quantity, rate].compactMap { $0 } }
    }

    /// One for each creature, in the book's own order: see `place(of:)`.
    public let slots: [Slot]
    /// The kinds of land walked so far, each in the server's own words. Empty
    /// before the first walk and from a server too old to say.
    public let lands: [BiomeNotePayload]
    public static let landsTitle = "Lands you have walked"
    public static let movesTitle = "Moves"
    /// `FightGearOdds` and `WildFinds` are rolled once for each creature a walk meets.
    static let gearNote = "Armour, and anything marked 1 in so many, falls only from the first one you beat on each journey."
    /// The score between the player and who they were, then one line for each
    /// meeting, the latest first: the losses and the ones walked past as well
    /// as the wins. Empty until the first, and the book then says nothing of
    /// them: they are not a slot to fill, and meeting one is not announced.
    public let formerSelves: [String]

    public var metCount: Int { slots.filter { $0.card != nil }.count }
    public var metText: String { "\(metCount) / \(slots.count) MET" }

    /// Rejects what the server never sends and the book could not show
    /// honestly: a creature or a land listed twice, a card that holds more or
    /// less than its state has earned, or a drop that could not happen. A Max
    /// Hit is no reason to reject one: an older server sends none, and when
    /// they start is a fight rule.
    public static func validate(_ payload: CompendiumPayload) throws {
        guard Set(payload.records.map(\.speciesID)).count == payload.records.count,
              Set((payload.biomes ?? []).map(\.id)).count == (payload.biomes ?? []).count,
              payload.records.allSatisfy(cardMatchesState),
              payload.records.allSatisfy({ $0.card?.dropTable?.entries.allSatisfy(canHappen) ?? true })
        else { throw InvalidPayload() }
    }

    private static func cardMatchesState(_ record: SpeciesRecordPayload) -> Bool {
        let state = record.revealState
        guard let card = record.card else { return state == .undiscovered }
        let known = state == .killedRepeatedly
        if let gear = card.gear {
            guard known, gear.allSatisfy({ (1...1_000).contains($0.perMille) }) else { return false }
        }
        if let finds = card.finds {
            guard known, finds.allSatisfy({ $0.oneIn >= 1 && !$0.itemIDs.isEmpty }) else { return false }
        }
        return state != .undiscovered
            && (state >= .killed || card.dropsSeen.isEmpty)
            && (known || card.moves.allSatisfy { $0.tell == nil })
            && (card.dropTable != nil) == known
    }

    /// The limits every drop in the registry keeps.
    private static func canHappen(_ drop: DropEntry) -> Bool {
        (1...1_000).contains(drop.perMille) && drop.minimum >= 1 && drop.minimum <= drop.maximum
    }

    public init(payload: CompendiumPayload, now: Date = Date(), calendar: Calendar = .current) throws {
        try Self.validate(payload)
        slots = payload.records
            .sorted { Self.place(of: $0) < Self.place(of: $1) }
            .map { Slot($0, winsNeeded: payload.killedRepeatedlyThreshold) }
        lands = payload.biomes ?? []
        let met = payload.formerSelves ?? []
        formerSelves = met.isEmpty ? [] : [FightCopy.formerSelfScore(met)]
            + met.sorted { $0.date > $1.date }.map { FightCopy.formerSelfRecord($0, now: now, calendar: calendar) }
    }

    /// Where a creature stands in the book: a hash of its id, so it keeps one
    /// place and the place says nothing about it. The server lists the bosses
    /// first and the rest by tier; in that order the creatures already met
    /// would show which silhouettes are bosses. A name or an id would give
    /// away a first letter, and every boss's drawing key starts "boss_".
    private static func place(of record: SpeciesRecordPayload) -> UInt64 {
        FNV1a64.hash(record.speciesID.utf8)
    }

    /// For drawing the screen without a server: a creature in each state, a
    /// beaten boss and the Lowlands walked. The counts are made up.
    public static let preview = book([
        SpeciesRecordCounts(speciesID: "anvil", fought: 3, killed: 1, killedYou: 2, dropsSeen: ["iron_maul", "stew"]),
        SpeciesRecordCounts(speciesID: "moor_bandit", fought: 2, killed: 0, killedYou: 1, dropsSeen: []),
        SpeciesRecordCounts(speciesID: "bog_zombie", fought: 4, killed: 2, killedYou: 1, dropsSeen: ["bread"], walkedPast: 3),
        SpeciesRecordCounts(speciesID: "quarry_ghoul", fought: 0, killed: 0, killedYou: 0, dropsSeen: [], walkedPast: 2),
        SpeciesRecordCounts(speciesID: "fell_wolf", fought: 9, killed: 6, killedYou: 2, dropsSeen: ["quarry_blade", "stew"])
    ])

    /// Registers the book's words under `bestiary`, the same way
    /// `FightCopy.registerDisplayStrings()` registers the fight's lines: every
    /// creature's card when it is first met, after a win and fully known.
    public static func registerDisplayStrings() {
        DisplayCopyRegistry.register(context: "bestiary") {
            let fought = [0, 1, CombatRules.default.killedRepeatedlyThreshold].flatMap { won in
                let counts = SpeciesRegistry.all.map {
                    SpeciesRecordCounts(speciesID: $0.id, fought: won + 1, killed: won, killedYou: 1, dropsSeen: [],
                                        walkedPast: 1)
                }
                return [book(counts), book(counts, outfits: nil)]
            }
            let walkedPast = book(SpeciesRegistry.all.map {
                SpeciesRecordCounts(speciesID: $0.id, fought: 0, killed: 0, killedYou: 0, dropsSeen: [], walkedPast: 1)
            })
            let words = (fought + [walkedPast]).flatMap { [$0.metText] + $0.slots.flatMap(\.visibleText) }
            return [title, landsTitle, movesTitle, formerSelvesTitle] + Set(words).sorted()
        }
        // A table of its own: these name skills, which the fight's words, and
        // so the bestiary's, may not (the world contract, 9.4 as amended).
        DisplayCopyRegistry.register(context: "biomes") {
            WorldRegistry.biomes.map { BiomeNotePayload($0) }.flatMap { [$0.name, $0.line] }
        }
    }

    /// `Compendium.build` makes nothing `validate` rejects; the tests build
    /// every creature in every state.
    private static func book(_ counts: [SpeciesRecordCounts], outfits: OutfitLadder? = .live) -> BestiaryPresentation {
        try! BestiaryPresentation(payload: Compendium.build(records: counts, walkedBiomes: ["lowland_moor"], outfits: outfits))
    }
}

private extension FightSession.TraitLine {
    /// The bestiary's side of the line. A card is only sent once the creature
    /// is met, so nothing on it is hidden.
    init(_ card: SpeciesCardPayload) {
        lean = FightCopy.lean(card.lean)
        weakness = card.weakness.cardLabel
        resistances = card.resistances.map(\.cardLabel)
    }
}
