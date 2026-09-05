import Foundation
import IronroadCore

/// The fight screen's model: `FightState` and every row the screen draws
/// from it, derived so the views hold no fight logic. A value type; the
/// coordinator owns the network and the phase.
public struct FightSession: Sendable, Equatable {
    public let fightID: Int64
    public let species: Species
    public let revealState: RevealState
    public private(set) var state: FightState
    /// The events of the most recent play, for the tell line and the splashes.
    public private(set) var latestEvents: [FightEvent]

    public init(ticket: FightTicketPayload, revealState: RevealState, rules: CombatRules = .default) throws {
        fightID = ticket.fightID
        species = ticket.species
        self.revealState = revealState
        state = try FightState(input: ticket.input, rules: rules)
        latestEvents = state.events
    }

    // MARK: Rows

    public struct Bar: Sendable, Equatable {
        public let current: Int
        public let maximum: Int
        public init(current: Int, maximum: Int) {
            self.current = current
            self.maximum = maximum
        }
    }

    public struct HandEntry: Sendable, Equatable, Identifiable {
        public let card: Card
        public let isAffordable: Bool
        /// False for Catch Breath after a play this turn and for Block once raised.
        public let isAvailable: Bool
        public var id: CardID { card.id }
        public var isPlayable: Bool { isAffordable && isAvailable }
    }

    public struct PrayerEntry: Sendable, Equatable, Identifiable {
        public let prayer: Prayer
        public let isUnlocked: Bool
        public let isLit: Bool
        public let canLight: Bool
        public var id: PrayerID { prayer.id }
    }

    public struct ProtectItemPerk: Sendable, Equatable {
        public let level: Int
        public let isEarned: Bool
        public init(level: Int, isEarned: Bool) {
            self.level = level
            self.isEarned = isEarned
        }
    }

    public struct TraitLine: Sendable, Equatable {
        public let lean: String
        /// Nil until the compendium has encountered the species.
        public let weakness: String?
        public let resistances: [String]?
    }

    public enum IntentPanel: Sendable, Equatable {
        case staggered
        case unknown(tell: String?)
        case revealed(move: String, gloss: String, tell: String?)
    }

    public var turn: Int { state.turn }
    public var hitPoints: Bar { Bar(current: state.characterHitPoints, maximum: state.input.character.hitPoints) }
    public var stamina: Bar { Bar(current: state.stamina, maximum: state.input.character.stamina) }
    public var chi: Bar { Bar(current: state.chi, maximum: state.input.character.chi) }
    public var enemyHitPoints: Bar { Bar(current: state.enemyHitPoints, maximum: species.hitPoints) }
    public var block: Int { state.block }
    public var isOver: Bool { state.isOver }
    public var outcome: FightOutcome? { state.outcome }

    /// Attacks, Block and Catch Breath. Food and potions live behind the Bag tile.
    public var hand: [HandEntry] {
        state.hand.filter { $0.kind != .food && $0.kind != .potion }.map(entry)
    }

    public var bagCards: [HandEntry] {
        state.hand.filter { $0.kind == .food || $0.kind == .potion }.map(entry)
    }

    private func entry(_ card: Card) -> HandEntry {
        let available: Bool
        switch card.id {
        case .catchBreath: available = state.playsThisTurn == 0
        case .block: available = state.block == 0
        default: available = true
        }
        return HandEntry(card: card, isAffordable: state.stamina >= card.staminaCost, isAvailable: available)
    }

    /// Every prayer in the registry, in unlock order; the screen dims the locked ones.
    public var prayers: [PrayerEntry] {
        PrayerRegistry.all.map { prayer in
            PrayerEntry(
                prayer: prayer,
                isUnlocked: state.input.prayersUnlocked.contains(prayer.id),
                isLit: state.litPrayers.contains(prayer.id),
                canLight: state.canLight(prayer.id)
            )
        }
    }

    public var protectItem: ProtectItemPerk {
        ProtectItemPerk(level: state.rules.protectItemPrayerLevel,
                        isEarned: state.input.character.prayer >= state.rules.protectItemPrayerLevel)
    }

    public var traitLine: TraitLine {
        let revealed = revealState != .undiscovered
        return TraitLine(
            lean: FightCopy.lean(species.lean),
            weakness: revealed ? species.weakness.cardLabel : nil,
            resistances: revealed ? species.resistances.map(\.cardLabel) : nil
        )
    }

    public var intentPanel: IntentPanel {
        if state.enemyStaggered { return .staggered }
        guard let intent = state.intent else { return .staggered }
        let move = species.moves[intent]
        if revealState == .killedRepeatedly {
            return .revealed(move: move.name, gloss: FightCopy.gloss(for: move, of: species), tell: move.tell)
        }
        return .unknown(tell: move.tell)
    }

    /// Lit prayers, as the plate's condition word. Ward reads "WARDED" — the
    /// world contract's own example, alongside "Staggered" (fights-monsters-
    /// and-loot.md's compendium table; the fight-screen addendum's plate
    /// mock reads `condition WARDED`) — so it is not a bare upper-casing of
    /// the prayer's name.
    public var conditions: [String] {
        state.litPrayers.compactMap(conditionLabel)
    }

    private func conditionLabel(_ prayerID: PrayerID) -> String? {
        guard let prayer = PrayerRegistry.prayer(prayerID) else { return nil }
        return prayerID == "ward" ? "WARDED" : prayer.name.uppercased()
    }

    public var enemyConditions: [String] {
        state.enemyStaggered ? ["STAGGERED"] : []
    }

    public var tellLine: String { FightCopy.tellLine(for: latestEvents, species: species) }
    public var fleeLocked: Bool { state.runLocked }
    public var fleeLevel: Int { species.escapeThreshold }

    // MARK: Plays

    public mutating func play(_ card: CardID) throws {
        latestEvents = try state.apply(.play(card))
    }

    public mutating func setPrayer(_ prayerID: PrayerID, lit: Bool) throws {
        latestEvents = try state.apply(.pray(prayerID, lit: lit))
    }

    public mutating func endTurn() throws {
        latestEvents = try state.apply(.endTurn)
    }

    public mutating func flee() throws {
        latestEvents = try state.apply(.run)
    }

    /// The seed's plays and the log's fingerprint, once the fight is over.
    public func submitRequest() throws -> FightSubmitRequest? {
        guard state.isOver else { return nil }
        let log = try FightEngine.run(input: state.input, plays: state.plays)
        return FightSubmitRequest(plays: state.plays, fingerprint: try log.fingerprint())
    }
}
