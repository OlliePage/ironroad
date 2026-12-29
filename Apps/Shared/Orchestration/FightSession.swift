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

    /// With no rules given, the fight plays under the rules its ticket names,
    /// so a server still opening v2 fights and one opening v3 both work.
    public init(ticket: FightTicketPayload, revealState: RevealState, rules: CombatRules? = nil) throws {
        fightID = ticket.fightID
        species = ticket.species
        self.revealState = revealState
        state = try FightState(input: ticket.input, rules: rules)
        latestEvents = state.events
    }

    /// The same fight as far as these plays had taken it: one seed and the
    /// same plays always come to the same end.
    public init(ticket: FightTicketPayload, revealState: RevealState, replaying plays: [FightPlay]) throws {
        try self.init(ticket: ticket, revealState: revealState)
        for play in plays { latestEvents = try state.apply(play) }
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
        /// False for Catch Breath after a play this turn, for Block once raised
        /// and for a prayer that would do nothing now.
        public let isAvailable: Bool
        public var id: CardID { card.id }
        public var isPlayable: Bool { isAffordable && isAvailable }
    }

    public struct PrayerEntry: Sendable, Equatable, Identifiable {
        public let prayer: Prayer
        public let isUnlocked: Bool
        /// Lit, or under rules v6 played and not yet spent.
        public let isLit: Bool
        /// The switch can be lit, or under rules v6 the card can be played.
        public let canLight: Bool
        /// Only a switch can be put out again.
        public var isTappable: Bool { canLight || (isLit && prayer.cost == nil) }
        /// What stands under the seal: a switch's drain or a card's cost.
        public var chi: Int { prayer.cost ?? prayer.drain }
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
        /// Nil while hidden, as `resistances` is; an empty list is a species
        /// that resists nothing, and "None" one that is weak to nothing.
        public let weakness: String?
        public let resistances: [String]?

        public init(species: Species, sight: SpeciesSight) {
            lean = FightCopy.lean(species.lean)
            weakness = sight.showsWeakness ? species.weakness?.cardLabel ?? "None" : nil
            resistances = sight.showsResistances ? species.resistances.map(\.cardLabel) : nil
        }
    }

    /// What the enemy is winding up, shown at every reveal state
    /// (docs/product/2026-09-08-intent-only-combat.md). Under rules v2 an
    /// enemy only attacks, and each species has one heavier move.
    public enum AttackKind: Sendable, Equatable, CaseIterable {
        /// The species' heaviest move, the one `heaviestEvery` schedules.
        case heavy
        case strike

        public init(moveIndex: Int, of species: Species) {
            self = moveIndex == species.heaviestMoveIndex ? .heavy : .strike
        }
    }

    /// The kind is always shown; the move's name and gloss only once `sight`
    /// shows what moves mean.
    public enum IntentPanel: Sendable, Equatable {
        case staggered
        case unknown(kind: AttackKind, tell: String?)
        case revealed(kind: AttackKind, move: String, gloss: String, tell: String?)
    }

    public enum EnemyPose: Sendable, Equatable {
        case idle
        case windUp(AttackKind)
        case staggered
    }

    /// PLACEHOLDER until `fi-creature-art` registers each creature's wind-up
    /// drawing (docs/art/visual-standard.md): a transform on the existing
    /// art so the wind-up reads at all, anchored at the feet so the creature
    /// stays grounded. Held still under Reduce Motion, which VS-07 allows:
    /// the pose must stay readable, only the movement goes.
    public struct StagePose: Sendable, Equatable {
        public let scale: Double
        /// Positive leans away from the player, who stands to the left.
        public let leanDegrees: Double
        public let opacity: Double
        /// How far off the ground it is, in parts of its own height.
        public var rise = 0.0

        public static let idle = StagePose(scale: 1, leanDegrees: 0, opacity: 1)
        public static let strikeWindUp = StagePose(scale: 1.03, leanDegrees: 3, opacity: 1)
        public static let heavyWindUp = StagePose(scale: 1.06, leanDegrees: 7, opacity: 1)
        public static let staggered = StagePose(scale: 1, leanDegrees: -8, opacity: 0.85)

        public static func placeholder(for pose: EnemyPose) -> StagePose {
            switch pose {
            case .idle: idle
            case .windUp(.strike): strikeWindUp
            case .windUp(.heavy): heavyWindUp
            case .staggered: staggered
            }
        }

        /// A former self that has won, beat by beat: four leaps, to one side
        /// and then the other, each landing where it began. Its weapon is
        /// raised once it is drawn with one (`fi-former-self-art`).
        public static let cheer: [StagePose] = {
            let right = StagePose(scale: 1.12, leanDegrees: 9, opacity: 1, rise: 0.18)
            let left = StagePose(scale: 1.12, leanDegrees: -9, opacity: 1, rise: 0.18)
            return [idle, right, idle, left, idle, right, idle, left]
        }()
    }

    public var turn: Int { state.turn }
    public var hitPoints: Bar { Bar(current: state.characterHitPoints, maximum: state.input.character.hitPoints) }
    public var stamina: Bar { Bar(current: state.stamina, maximum: state.input.character.stamina) }
    public var chi: Bar { Bar(current: state.chi, maximum: state.input.character.chi) }
    public var enemyHitPoints: Bar { Bar(current: state.enemyHitPoints, maximum: species.hitPoints) }
    public var block: Int { state.block }
    public var isOver: Bool { state.isOver }
    public var outcome: FightOutcome? { state.outcome }

    /// Attacks, Block, Catch Breath and, under rules v6, the prayers. Food and
    /// potions live behind the Bag tile.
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
        case .prayer, .temper:
            // The state answers for these: the cost on the card is only the most it takes.
            switch state.prayerRefusal(card.id) {
            case nil: return HandEntry(card: card, isAffordable: true, isAvailable: true)
            case .chiUnaffordable?, .staminaUnaffordable?:
                return HandEntry(card: card, isAffordable: false, isAvailable: true)
            default: return HandEntry(card: card, isAffordable: true, isAvailable: false)
            }
        default: available = true
        }
        return HandEntry(card: card, isAffordable: state.stamina >= card.staminaCost, isAvailable: available)
    }

    /// Every prayer the fight's rules have, in unlock order; the screen dims the locked ones.
    public var prayers: [PrayerEntry] {
        PrayerRegistry.all(rules: state.rules).map { prayer in
            PrayerEntry(
                prayer: prayer,
                isUnlocked: state.input.prayersUnlocked.contains(prayer.id),
                isLit: state.litPrayers.contains(prayer.id),
                canLight: state.rules.prayersAreCards
                    ? state.prayerRefusal(.prayer(prayer.id)) == nil : state.canLight(prayer.id)
            )
        }
    }

    public var protectItem: ProtectItemPerk {
        ProtectItemPerk(level: state.rules.protectItemPrayerLevel,
                        isEarned: state.input.character.prayer >= state.rules.protectItemPrayerLevel)
    }

    /// What fights have taught, plus aura sight at the character's Prayer level
    /// when the fight was opened: the snapshot that Chi, the unlocked prayers
    /// and Protect Item already read. It cannot move while the fight stays
    /// open, and the encounter card uses the same field, so the two agree.
    public var sight: SpeciesSight {
        AuraSight.sight(prayerLevel: state.input.character.prayer, revealState: revealState)
    }

    public var traitLine: TraitLine { TraitLine(species: species, sight: sight) }

    /// Who the opponent is, when it is the player's own former self.
    public var formerSelf: FormerSelf? { state.input.formerSelf }

    public var intentPanel: IntentPanel {
        if state.enemyStaggered { return .staggered }
        guard let intent = state.intent else { return .staggered }
        let move = species.moves[intent]
        let kind = AttackKind(moveIndex: intent, of: species)
        if sight.showsMoveMeanings {
            return .revealed(kind: kind, move: move.name, gloss: FightCopy.gloss(for: kind), tell: move.tell)
        }
        return .unknown(kind: kind, tell: move.tell)
    }

    /// The enemy's intent is chosen at the start of every turn, so while the
    /// player chooses it is always winding something up.
    public var enemyPose: EnemyPose {
        if state.isOver { return .idle }
        if state.enemyStaggered { return .staggered }
        guard let intent = state.intent else { return .idle }
        return .windUp(AttackKind(moveIndex: intent, of: species))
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
        guard let prayer = PrayerRegistry.prayer(prayerID, rules: state.rules) else { return nil }
        return prayerID == "ward" ? "WARDED" : prayer.name.uppercased()
    }

    public var enemyConditions: [String] {
        state.enemyStaggered ? ["STAGGERED"] : []
    }

    public var tellLine: String { FightCopy.tellLine(for: latestEvents, species: species) }
    public var fleeLocked: Bool { state.runLocked }
    public var fleeLevel: Int { state.fleeUnlockLevel }
    public var fleeStaminaCost: Int { state.rules.fleeStaminaCost }
    /// The Stamina that every try to flee has taken, those that failed too.
    public var staminaSpentFleeing: Int {
        fleeStaminaCost * state.plays.filter { $0 == .run }.count
    }
    /// What was eaten and drunk, in the order it went. However the fight ends,
    /// it is gone from the bag.
    public var used: [ItemStack] {
        var order: [ItemID] = [], counts: [ItemID: Int] = [:]
        for case .play(let card) in state.plays {
            switch card {
            case .eat(let item), .drink(let item):
                if counts[item] == nil { order.append(item) }
                counts[item, default: 0] += 1
            default: break
            }
        }
        return order.map { ItemStack(itemID: $0, quantity: counts[$0] ?? 0) }
    }
    public var canFlee: Bool { !isOver && !fleeLocked && state.stamina >= fleeStaminaCost }
    /// Shown on the button once Flee is unlocked (docs/product/2026-09-08-
    /// intent-only-combat.md: "the stated Flee chance remain[s] numeric").
    public var fleeChancePercent: Int { state.escapeChancePercent }

    // MARK: Plays

    public mutating func play(_ card: CardID) throws {
        latestEvents = try state.apply(.play(card))
    }

    /// A tapped seal. Under rules v6 it plays the prayer's card, except that
    /// Temper has two cards and one seal: the choice is made in the hand.
    public mutating func setPrayer(_ prayerID: PrayerID, lit: Bool) throws {
        guard state.rules.prayersAreCards else {
            latestEvents = try state.apply(.pray(prayerID, lit: lit))
            return
        }
        if prayerID != PrayerRegistry.temper { try play(.prayer(prayerID)) }
    }

    public mutating func endTurn() throws {
        latestEvents = try state.apply(.endTurn)
    }

    public mutating func flee() throws {
        latestEvents = try state.apply(.run)
    }

    public mutating func loseByLeaving() { state.loseByLeaving() }

    /// The seed's plays and the log's fingerprint, once the fight is over.
    public func submitRequest() throws -> FightSubmitRequest? {
        guard state.isOver else { return nil }
        let log = try FightEngine.run(input: state.input, plays: state.plays)
        return FightSubmitRequest(plays: state.plays, fingerprint: try log.fingerprint())
    }
}
