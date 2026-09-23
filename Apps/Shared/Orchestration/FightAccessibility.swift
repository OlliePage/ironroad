import Foundation
import IronroadCore

/// What the fight's colour-coded marks show besides colour, and what VoiceOver
/// says for the plates, cards, seals, splashes and Flee (rules S and C,
/// docs/superpowers/specs/2026-09-23-accessibility-design.md). Every word
/// passes `FightSurfaceStyle`, and nothing here states a number for the
/// enemy's coming move (docs/product/2026-09-08-intent-only-combat.md).
public enum FightAccessibility {
    /// The pixel-art halo drawn on an unlocked prayer seal.
    public static let haloGlyph = "halo"
    public static let lockGlyph = "lock.fill"
    public static let staminaGlyph = "wind"

    // MARK: Plates and figures

    public static func yourPlate(_ session: FightSession) -> String {
        var parts = [
            "You: \(session.hitPoints.current) of \(session.hitPoints.maximum) hit points",
            "Stamina \(session.stamina.current) of \(session.stamina.maximum)",
            "Chi \(session.chi.current) of \(session.chi.maximum)"
        ]
        if session.block > 0 { parts.append("Block \(session.block)") }
        parts += session.conditions.map { $0.lowercased() }
        return parts.joined(separator: ", ")
    }

    public static func enemyPlate(_ session: FightSession) -> String {
        var parts = [
            "\(session.species.name), tier \(session.species.tier)",
            "\(session.enemyHitPoints.current) of \(session.enemyHitPoints.maximum) hit points",
            session.traitLine.lean.lowercased()
        ]
        parts.append(session.traitLine.weakness.map { "weak to \($0.lowercased())" } ?? "weakness unknown")
        parts += session.enemyConditions.map { $0.lowercased() }
        return parts.joined(separator: ", ")
    }

    /// The creature on the stage. Its pose is held still under Reduce Motion
    /// (VS-07), so a stagger is said as well as shown.
    public static func enemyFigure(_ session: FightSession) -> String {
        session.species.name + (session.state.enemyStaggered ? ", staggered" : "")
    }

    /// One pip of the Stamina row: spent pips are hollow as well as dull.
    public static func staminaPip(isFull: Bool) -> StateCue {
        isFull ? StateCue(tone: .fightStamina, pattern: .filled) : StateCue(tone: .subdued, pattern: .hollow)
    }

    // MARK: Cards

    public static func card(_ entry: FightSession.HandEntry) -> String {
        let card = entry.card
        var parts = ["\(card.name), \(card.kind.displayName.lowercased())"]
        if let type = card.damageType { parts.append(type.cardLabel.lowercased()) }
        parts.append("costs \(card.staminaCost) Stamina")
        parts.append(card.effect)
        if let count = card.count { parts.append("\(count) left") }
        return parts.joined(separator: ", ")
    }

    public static func cardValue(_ entry: FightSession.HandEntry) -> String {
        if entry.isPlayable { return "" }
        return entry.isAffordable ? "unavailable this turn" : "unaffordable"
    }

    /// The cost badge: an unaffordable cost is struck through as well as red.
    /// [ASSUMPTION] A2.
    public static func cost(_ entry: FightSession.HandEntry) -> StateCue {
        StateCue(
            tone: entry.isAffordable ? .fightStamina : .decayText,
            glyph: staminaGlyph,
            text: "\(entry.card.staminaCost)",
            pattern: entry.isAffordable ? nil : .struckThrough
        )
    }

    // MARK: Seals

    /// A prayer seal's ring: solid when lit, dashed until then, the map's own
    /// convention for ground reached and ground ahead. [ASSUMPTION] A2.
    public static func seal(_ entry: FightSession.PrayerEntry) -> StateCue {
        guard entry.isUnlocked else {
            return StateCue(tone: .subdued, glyph: lockGlyph, text: "\(entry.prayer.unlockLevel)", pattern: .dashedOutline)
        }
        return StateCue(
            tone: entry.isLit ? .fightChi : .subdued,
            glyph: haloGlyph,
            text: "\(entry.prayer.drain)",
            pattern: entry.isLit ? .solidOutline : .dashedOutline
        )
    }

    /// Checked with `FightSurfaceStyle.violations(lockLabel:)`: a locked seal
    /// names the skill level it needs.
    public static func sealLabel(_ entry: FightSession.PrayerEntry) -> String {
        guard entry.isUnlocked else {
            return "\(entry.prayer.name), locked, needs prayer \(entry.prayer.unlockLevel)"
        }
        var label = "\(entry.prayer.name), drains \(entry.prayer.drain) Chi a turn"
        if !entry.isLit && !entry.canLight { label += ", not enough Chi" }
        return label
    }

    public static func sealValue(_ entry: FightSession.PrayerEntry) -> String {
        entry.isLit ? "lit" : "unlit"
    }

    public static func protectItem(_ perk: FightSession.ProtectItemPerk) -> StateCue {
        perk.isEarned
            ? StateCue(tone: .fightChi, glyph: "lock.open.fill", text: "KEPT")
            : StateCue(tone: .subdued, glyph: lockGlyph, text: "\(perk.level)")
    }

    public static func protectItemLabel(_ perk: FightSession.ProtectItemPerk) -> String {
        perk.isEarned
            ? "Protect Item: a fourth item is kept on death"
            : "Protect Item, locked, needs prayer \(perk.level)"
    }

    // MARK: Intent

    /// The intent panel's symbol: the stagger sparkle is gold, a coming
    /// attack red, and each has its own glyph.
    public static func intentSymbol(_ panel: FightSession.IntentPanel) -> StateCue {
        StateCue(tone: panel == .staggered ? .levelUp : .decayText, glyph: FightCopy.intentText(for: panel).symbol)
    }

    // MARK: Splashes

    /// A number or word that lands on a figure after a strike resolves.
    public struct Splash: Sendable, Equatable {
        public let text: String
        public let tone: CueTone
        public let spoken: String

        public var cue: StateCue { StateCue(tone: tone, text: text) }
    }

    /// Your strike on the enemy, from the latest play's events.
    public static func enemySplash(_ events: [FightEvent]) -> Splash? {
        for event in events.reversed() {
            guard case .attacked(actor: .character, _, let hit, let damage, let critical, let effectiveness) = event else {
                continue
            }
            guard hit else { return Splash(text: "MISS", tone: .muted, spoken: "Miss") }
            var text = "\(damage)"
            var spoken = "\(damage) damage"
            if critical {
                text += " CRIT"
                spoken += ", critical"
            }
            switch effectiveness {
            case .superEffective?:
                text += "\nSUPER EFFECTIVE"
                spoken += ", super effective"
            case .notVeryEffective?:
                text += "\nNOT VERY EFFECTIVE"
                spoken += ", not very effective"
            default: break
            }
            return Splash(text: text, tone: critical ? .levelUp : .decayText, spoken: spoken)
        }
        return nil
    }

    /// The enemy's strike on you, and any Block that absorbed it.
    public static func characterSplash(_ events: [FightEvent]) -> Splash? {
        var absorbed: Int?
        for event in events.reversed() {
            if case .blocked(let points) = event { absorbed = points }
            guard case .attacked(actor: .enemy, _, let hit, let damage, _, _) = event else { continue }
            guard hit else { return Splash(text: "MISS", tone: .muted, spoken: "Miss") }
            if let absorbed {
                return Splash(
                    text: "BLOCKED \(absorbed)" + (damage > 0 ? "\n\(damage)" : ""),
                    tone: .fightGuard,
                    spoken: "Blocked \(absorbed)" + (damage > 0 ? ", \(damage) damage" : "")
                )
            }
            return Splash(text: "\(damage)", tone: .decayText, spoken: "\(damage) damage")
        }
        return nil
    }

    // MARK: Flee

    public static func flee(locked: Bool, level: Int) -> StateCue {
        locked
            ? StateCue(tone: .subdued, glyph: lockGlyph, text: "\(level)")
            : StateCue(tone: .cream, text: "FLEE")
    }

    /// Checked with `FightSurfaceStyle.violations(lockLabel:)`, as the seals.
    public static func fleeLabel(locked: Bool, level: Int) -> String {
        locked ? "Flee, locked, needs escape \(level)" : "Flee"
    }
}
