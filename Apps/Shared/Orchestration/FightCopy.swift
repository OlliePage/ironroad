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

    /// What the intent panel says once the compendium has revealed the move.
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

    /// Everything the intent panel shows, and what VoiceOver says for it.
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
        public let accessibilityLabel: String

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
        func spoken(_ parts: [String?]) -> String {
            parts.compactMap { $0 }.joined(separator: " ")
        }
        switch panel {
        case .staggered:
            return IntentText(
                header: header, symbol: "sparkles", kind: nil, name: "Staggered", gloss: nil, tell: nil,
                accessibilityLabel: "Intent: staggered, it makes no move."
            )
        case .unknown(let kind, let tell):
            let label = attackKindLabel(kind)
            return IntentText(
                header: header, symbol: intentSymbol(kind), kind: label, name: "?", gloss: nil, tell: tell,
                accessibilityLabel: spoken(["Intent: \(label.lowercased()).", "Move unknown.", tell])
            )
        case .revealed(let kind, let move, let gloss, let tell):
            let label = attackKindLabel(kind)
            return IntentText(
                header: header, symbol: intentSymbol(kind), kind: label, name: move, gloss: gloss, tell: tell,
                accessibilityLabel: spoken(["Intent: \(label.lowercased()).", "\(move).", gloss, tell])
            )
        }
    }

    /// A bestiary ceiling as one line, for sight and VoiceOver alike. The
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

    /// The last event worth a sentence, or an empty line.
    public static func tellLine(for events: [FightEvent], species: Species) -> String {
        for event in events.reversed() {
            if let line = line(for: event, species: species) { return line }
        }
        return ""
    }

    public static func line(for event: FightEvent, species: Species) -> String? {
        switch event {
        case .turnStarted, .turnEnded, .staminaRegained, .played, .chiDrained:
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
        (ItemCatalog.item(id)?.name ?? id.rawValue).lowercased()
    }

    private static func prayerName(_ id: PrayerID) -> String {
        PrayerRegistry.prayer(id)?.name ?? id.rawValue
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
    /// (`turnStarted`, `turnEnded`, `staminaRegained`, `played` and
    /// `chiDrained` return `nil` and are skipped; `tell` is left out of the
    /// sampled events below, not because it returns `nil` — it returns its
    /// text — but because that text is a species move's own display
    /// string, already sampled by `FightSurfaceStyle.allDisplayStrings()`),
    /// sampled once per species so the drop table, move names and enemy
    /// names in the interpolated lines vary too, plus one `lean(_:)` line
    /// per species; and once, every gloss and every intent the panel can show.
    private static func allSampleLines() -> [String] {
        var samples: [String] = []
        for species in SpeciesRegistry.all {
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
                .prayerLit("ward"), .prayerSnuffed("ward"), .prayersFaded, .redeemed(healed: 10),
                .ranAway(success: false, chancePercent: 50), .ranAway(success: true, chancePercent: 50),
                .buffExpired(effect: .accuracy), .ended(.won(drops: [])), .ended(.knockedOut), .ended(.fled)
            ]
            samples += events.compactMap { line(for: $0, species: species) }
            samples.append(lean(species.lean))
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
                samples += text.visibleText.filter { $0 != text.tell } + [text.accessibilityLabel]
            }
        }
        samples += FightSession.AttackKind.allCases.map { gloss(for: $0) }
        return samples
    }
}
