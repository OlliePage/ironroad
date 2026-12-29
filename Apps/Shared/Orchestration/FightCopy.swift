import Foundation
import IronroadCore

/// Every sentence the fight screen says, from the log's events. Plain lines,
/// UK English, and every one passes `FightSurfaceStyle`.
public enum FightCopy {
    public static func lean(_ lean: Lean) -> String {
        switch lean {
        case .maxHit: "Hits hard"
        case .accuracy: "Hits often"
        case .defence: "Hard to hurt"
        }
    }

    /// The trait line, word for word, on the encounter card and on the plate in
    /// the fight. "?" is only ever "not known yet".
    public static func traitText(for line: FightSession.TraitLine) -> String {
        let weakness = line.weakness ?? "?"
        let resistances = line.resistances.map { $0.isEmpty ? "None" : $0.joined(separator: ", ") } ?? "?"
        return "\(line.lean) • Weak: \(weakness) • Resists: \(resistances)".uppercased()
    }

    /// The encounter card's line on the carried weapon: its damage types, and
    /// whether one of them is the weakness once the trait line names it.
    public static func weaponLine(_ weapon: ItemID?, against species: Species, sight: SpeciesSight) -> String {
        let moves = FightHand.attackMoves(weapon: weapon)
        let name = weapon.flatMap { ItemCatalog.item($0)?.name } ?? "Bare hands"
        let types = Set(moves.map { $0.type.cardLabel.lowercased() }).sorted().joined(separator: " and ")
        guard sight.showsWeakness else { return "\(name): \(types). Its weakness is unknown." }
        guard species.weakness != nil else { return "\(name): \(types). It has no weakness." }
        let hitsWeakness = moves.contains { $0.type == species.weakness }
        return "\(name): \(types). " + (hitsWeakness ? "It hits the weakness." : "It does not hit the weakness.")
    }

    /// Under a former self's name on its card, where a creature's kind and tier
    /// stand.
    public static let formerSelfLine = "As you were \(FormerSelf.daysBack) days ago"

    /// The card's two totals and what lies between them, whichever way it goes.
    public static func formerSelfTotals(_ former: FormerSelf) -> String {
        let margin = former.totalLevelNow - former.totalLevel
        let standing = margin == 0 ? "You are level with it."
            : "You are \(CountFormat.whole(abs(margin))) \(margin > 0 ? "up" : "down")."
        return "Total level \(CountFormat.whole(former.totalLevel)) then, "
            + "\(CountFormat.whole(former.totalLevelNow)) now. \(standing)"
    }

    /// How a meeting with one ended, over the margin and in the bestiary.
    public static func formerSelfEnding(
        _ ending: FormerSelfRecordPayload.Ending, totalLevel: Int, totalLevelNow: Int
    ) -> String {
        switch ending {
        case .won: totalLevelNow > totalLevel ? "Outgrown" : "Won"
        case .lost: "Beaten by who you were"
        case .fled: "Fled"
        case .walkedPast: "Walked past"
        }
    }

    /// What was between the two of them. For a win by the stronger it is the
    /// whole reward, and for a loss it is what the loss was by.
    public static func formerSelfMargin(
        _ ending: FormerSelfRecordPayload.Ending, totalLevel: Int, totalLevelNow: Int
    ) -> String {
        let margin = totalLevelNow - totalLevel
        guard margin != 0 else { return "The same total level." }
        let levels = "\(CountFormat.whole(abs(margin))) total level\(abs(margin) == 1 ? "" : "s")"
        if ending == .won, margin > 0 { return "Beaten by \(levels)." }
        return "\(levels) \(margin > 0 ? "up" : "down")."
    }

    /// Where the one that won stands next.
    public static func formerSelfStandsAgain(at place: String) -> String {
        "It stands on the road again, on the way to \(place)."
    }

    /// The bestiary's line for one meeting: how it ended, by how much and when.
    public static func formerSelfRecord(_ record: FormerSelfRecordPayload, now: Date, calendar: Calendar) -> String {
        let ending = formerSelfEnding(record.ending, totalLevel: record.totalLevel, totalLevelNow: record.totalLevelNow)
        let margin = formerSelfMargin(record.ending, totalLevel: record.totalLevel, totalLevelNow: record.totalLevelNow)
        return "\(ending). \(margin) \(RaceWords.day(record.date, now: now, calendar: calendar))."
    }

    /// The score between the player and who they were.
    public static func formerSelfScore(_ records: [FormerSelfRecordPayload]) -> String {
        let won = records.filter { $0.ending == .won }.count
        let lost = records.filter { $0.ending == .lost }.count
        return "You \(CountFormat.whole(won)), who you were \(CountFormat.whole(lost))."
    }

    /// What fleeing took. It moves nobody back along the road.
    public static func flightCost(stamina: Int, used: [ItemStack]) -> String {
        var costs: [String] = []
        if stamina > 0 { costs.append("Fleeing took \(CountFormat.whole(stamina)) Stamina.") }
        if !used.isEmpty { costs.append("You used up \(ItemCatalog.names(of: used)).") }
        return costs.isEmpty ? "It cost you nothing but the fight." : costs.joined(separator: " ")
    }

    /// Shown when the server will not hand back the open fight, because it was
    /// started under newer rules than this build plays.
    public static let needsNewerApp =
        "Your open fight was started in a newer version of Ironroad. Update the app to finish it."

    /// Shown when the server cannot read a finished fight, as one from before a
    /// play this build knows cannot.
    public static let notRecorded = "The server could not read this fight, so nothing was recorded."

    /// Shown when the server holds this fight otherwise than the phone does.
    public static let playsNotKept = "What you played last was not saved. The fight goes on from the last play that was."

    /// Shown when the server refuses an ending that it lacks some plays of.
    public static let playsMissing = "Part of this fight had not been saved. Try again."

    /// On the card of a fight still open: the moment it is lost.
    public static func lostIfOpen(at date: Date, now: Date, calendar: Calendar) -> String {
        let time = calendar.dateComponents([.hour, .minute], from: date)
        let clock = String(format: "%02d:%02d", time.hour ?? 0, time.minute ?? 0)
        return "If it is still open on \(RaceWords.day(date, now: now, calendar: calendar)) at \(clock), you have lost it."
    }

    /// Why a fight was lost that nobody came back to.
    public static let lostByLeaving = "You left this fight open for \(OpenFight.daysUntilLost) days, so you lost it."

    /// What the intent panel says once fights or aura sight have shown what the
    /// move means.
    public static func gloss(for kind: FightSession.AttackKind) -> String {
        switch kind {
        case .heavy: "Big damage, unless blocked."
        case .strike: "A blow."
        }
    }

    public static func attackKindLabel(_ kind: FightSession.AttackKind) -> String {
        switch kind {
        case .heavy: "Heavy attack"
        case .strike: "Strike"
        }
    }

    /// Everything the intent panel shows.
    /// Intent only (docs/product/2026-09-08-intent-only-combat.md): the kind
    /// is always there, the move's name and gloss once learned, and never a
    /// predicted number.
    public struct IntentText: Sendable, Equatable {
        public let header: String
        /// An SF Symbol name.
        public let symbol: String
        /// Nil while the enemy reels.
        public let kind: String?
        /// The move's name, "?" until it is learned, or "Staggered".
        public let name: String
        public let gloss: String?
        public let tell: String?

        public var visibleText: [String] { [header, kind, name, gloss, tell].compactMap { $0 } }
    }

    public static func intentSymbol(_ kind: FightSession.AttackKind) -> String {
        switch kind {
        case .heavy: "burst.fill"
        case .strike: "bolt.fill"
        }
    }

    public static func intentText(for panel: FightSession.IntentPanel) -> IntentText {
        let header = "INTENT"
        switch panel {
        case .staggered:
            return IntentText(
                header: header, symbol: "sparkles", kind: nil, name: "Staggered", gloss: nil, tell: nil
            )
        case .unknown(let kind, let tell):
            let label = attackKindLabel(kind)
            return IntentText(
                header: header, symbol: intentSymbol(kind), kind: label, name: "?", gloss: nil, tell: tell
            )
        case .revealed(let kind, let move, let gloss, let tell):
            let label = attackKindLabel(kind)
            return IntentText(
                header: header, symbol: intentSymbol(kind), kind: label, name: move, gloss: gloss, tell: tell
            )
        }
    }

    /// A bestiary ceiling as one line. The
    /// critical figure leads, because the ordinary top is not the ceiling
    /// (docs/product/2026-09-08-intent-only-combat.md), and the baseline is
    /// stated so the figure is not read as what reaches the player.
    public static func maxHitLine(_ ceiling: MaxHitCeiling) -> String {
        var line = "Max Hit \(ceiling.maximum)"
        if ceiling.hits > 1 { line += " in total over \(ceiling.hits) hits" }
        if let condition = ceiling.condition { line += " \(condition)" }
        if ceiling.maximum > ceiling.withoutCritical {
            line += ceiling.hits > 1 ? " with criticals" : " with a critical"
            line += ", \(ceiling.withoutCritical) without"
        }
        return line + ". Before your defence and Block."
    }

    /// The last event worth a sentence, or an empty line. What a prayer did to
    /// the enemy's move counts as the last: nothing else on the screen says it,
    /// and the tell that can follow it is on the intent panel as well.
    public static func tellLine(for events: [FightEvent], species: Species) -> String {
        let answers = events.filter { event in
            switch event {
            case .negated, .quickened: true
            default: false
            }
        }
        for event in (events + answers).reversed() {
            if let line = line(for: event, species: species) { return line }
        }
        return ""
    }

    public static func line(for event: FightEvent, species: Species) -> String? {
        switch event {
        case .turnStarted, .turnEnded, .staminaRegained, .played, .chiDrained, .chiSpent:
            return nil
        case .tell(let text):
            return text
        case .attacked(let actor, let move, let hit, let damage, let critical, let effectiveness):
            switch actor {
            case .character:
                guard hit else { return "\(move) misses." }
                var line = "\(move) hits \(species.name) for \(damage)."
                if critical { line += " A critical." }
                switch effectiveness {
                case .superEffective?: line += " Super effective."
                case .notVeryEffective?: line += " Not very effective."
                default: break
                }
                return line
            case .enemy:
                return hit ? "\(move) hits you for \(damage)." : "\(move) misses you."
            }
        case .blockRaised(let points):
            return "Block \(points) raised."
        case .blocked(let absorbed):
            return "Blocked \(absorbed)."
        case .staggered:
            return "\(species.name) staggers."
        case .reeled:
            return "\(species.name) reels and does nothing."
        case .caughtBreath(let restored, _):
            return "You catch your breath. Stamina +\(restored)."
        case .ate(let item, let healed):
            return "You eat the \(itemName(item)). +\(healed)."
        case .drank(let item, let effect, let percent, let turns):
            return "You drink the \(itemName(item)). \(effect.cardLabel) +\(percent)% for \(turns) turns."
        case .prayerLit(let prayer):
            return "\(prayerName(prayer)) lit."
        case .prayerSnuffed(let prayer):
            return "\(prayerName(prayer)) put out."
        case .prayersFaded:
            // "Prayer" is itself a banned word (the Prayer skill's raw
            // value), so the plate's own term for the icon — "seal"
            // (the addendum's "round seals") — stands in for it here.
            return "Your Chi runs dry. Every seal goes out."
        case .redeemed(let healed):
            return "Redemption. +\(healed)."
        case .negated(let move):
            return "\(move) does nothing."
        case .secondWind(let healed):
            return "Second Wind. +\(healed)."
        case .tempered(let trade, let amount, _, _):
            switch trade {
            case .staminaToChi: return "Temper. Chi +\(amount)."
            case .chiToStamina: return "Temper. Stamina +\(amount)."
            }
        case .quickened:
            return "Quickening. You act again."
        case .ranAway(let success, _):
            return success ? "You get away." : "You cannot get away."
        case .buffExpired(let effect):
            return "\(effect.cardLabel) wears off."
        case .ended(let outcome):
            switch outcome {
            case .won: return "\(species.name) falls."
            case .knockedOut: return "You are knocked out."
            case .fled: return "You get away."
            }
        }
    }

    private static func itemName(_ id: ItemID) -> String {
        ItemCatalog.name(of: id).lowercased()
    }

    private static func prayerName(_ id: PrayerID) -> String {
        PrayerRegistry.everyVersion.first { $0.id == id }?.name ?? id.rawValue
    }

    /// Registers a sample of every line `line(for:species:)` can produce,
    /// across every species, with `DisplayCopyRegistry` under context
    /// `fightCopy` — the orchestration target's own contribution, alongside
    /// Core's registered tables. The app calls this once at launch (G4);
    /// `FightCopyTests.registersWithTheDisplayCopyRegistry` calls it
    /// directly and checks the result against `DisplayCopyPolicy`.
    public static func registerDisplayStrings() {
        DisplayCopyRegistry.register(context: "fightCopy") { allSampleLines() }
    }

    /// Every event kind `line(for:species:)` renders a sentence for
    /// (`turnStarted`, `turnEnded`, `staminaRegained`, `played`, `chiDrained`
    /// and `chiSpent` return `nil` and are skipped; `tell` is left out of the
    /// sampled events below, not because it returns `nil` — it returns its
    /// text — but because that text is a species move's own display
    /// string, already sampled by `FightSurfaceStyle.allDisplayStrings()`),
    /// sampled once per species so the drop table, move names and enemy
    /// names in the interpolated lines vary too, plus one `lean(_:)` line
    /// per species and its trait and weapon lines at each step of aura sight;
    /// and once, every gloss, every intent the panel can show and the line for
    /// a fight that needs a newer app.
    private static func allSampleLines() -> [String] {
        let former = FormerSelf(
            character: CombatStatistics.project(levelsBySkill: [:], weapon: nil), weapon: nil, armourDefence: 0,
            totalLevel: 512, totalLevelNow: 553
        )
        let records = FormerSelfRecordPayload.Ending.allCases.flatMap { ending in
            [512, 553, 554].map {
                FormerSelfRecordPayload(ending: ending, totalLevel: 553, totalLevelNow: $0, date: .distantPast)
            }
        }
        var samples = [
            formerSelfLine, formerSelfTotals(former), formerSelfStandsAgain(at: "the campfire"), formerSelfScore(records)
        ]
        samples += [
            flightCost(stamina: 0, used: []),
            flightCost(stamina: 10, used: [ItemStack(itemID: "stew", quantity: 2), ItemStack(itemID: "bread", quantity: 1)])
        ]
        samples += records.map { formerSelfRecord($0, now: .distantPast, calendar: .current) }
        for species in SpeciesRegistry.all + [former.species(rules: .default)] {
            let events: [FightEvent] = [
                .attacked(
                    actor: .character, move: "Punch", hit: true, damage: 3,
                    critical: true, effectiveness: .notVeryEffective
                ),
                .attacked(
                    actor: .enemy, move: species.moves[0].name, hit: false, damage: 0,
                    critical: false, effectiveness: nil
                ),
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
            samples += events.compactMap { line(for: $0, species: species) }
            samples.append(lean(species.lean))
            for level in [LevelCurve.minimumLevel, AuraSight.weaknessPrayerLevel, AuraSight.resistancesPrayerLevel] {
                let sight = AuraSight.sight(prayerLevel: level)
                samples.append(traitText(for: FightSession.TraitLine(species: species, sight: sight)))
                samples.append(weaponLine(nil, against: species, sight: sight))
            }
            samples.append(maxHitLine(MaxHit.ceiling(of: species)))
            samples += species.moves.map { maxHitLine(MaxHit.ceiling(of: $0, species: species)) }
            let panels = species.moves.indices.flatMap { index -> [FightSession.IntentPanel] in
                let kind = FightSession.AttackKind(moveIndex: index, of: species)
                let move = species.moves[index]
                return [
                    .unknown(kind: kind, tell: move.tell),
                    .revealed(kind: kind, move: move.name, gloss: gloss(for: kind), tell: move.tell)
                ]
            }
            for panel in panels + [.staggered] {
                let text = intentText(for: panel)
                samples += text.visibleText.filter { $0 != text.tell }
            }
        }
        samples += FightSession.AttackKind.allCases.map { gloss(for: $0) }
        samples.append(needsNewerApp)
        samples += [notRecorded, playsNotKept, playsMissing, lostByLeaving]
        samples.append(lostIfOpen(at: .distantPast, now: .distantPast, calendar: .current))
        return samples
    }
}
