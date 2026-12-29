import Foundation
import IronroadCore

public struct FightTicket: Sendable, Equatable {
    public let fightID: Int64
    public let input: FightInput
    public let species: Species
    /// Every play of it kept so far, in order.
    public let plays: [FightPlay]
    /// When it is lost if it is still open. Nil for a fight opened before v118.
    public let lostAt: Date?

    public init(fightID: Int64, input: FightInput, species: Species, plays: [FightPlay] = [], lostAt: Date? = nil) {
        self.fightID = fightID
        self.input = input
        self.species = species
        self.plays = plays
        self.lostAt = lostAt
    }
}

public extension FightTicketPayload {
    init(_ ticket: FightTicket) {
        self.init(fightID: ticket.fightID, seed: SeedHex.encode(ticket.input.seed), input: ticket.input,
                  species: ticket.species, plays: ticket.plays, lostAt: ticket.lostAt)
    }
}

public enum FightRejection: String, Sendable, Equatable {
    case notFound
    /// Already over, and this is not the submission that ended it, or it
    /// ended before v81, when no result was kept: see `FightStore.submit`.
    case alreadySubmitted
    case invalidPlays
    /// The end of a fight, sent before every play of it has been kept, or one
    /// that does not go on from what is kept.
    case turnsMissing
    case replayMismatch
    /// Opened under a rules version the engine no longer supports.
    case staleRules
    /// Closed without a result: left open before encounters were enforced.
    case abandoned
}

/// Decision 10: issuing a seed opens an encounter, and no other may open
/// until it ends by a win, a death or a Flee.
public enum FightOpening: Sendable, Equatable {
    case opened(FightTicket)
    /// Refused: this encounter is still open. Carried so a caller can resume
    /// it with its original seed and board.
    case encounterOpen(FightTicket)
    /// Refused: a boss this player has already beaten in the region they are
    /// in. It stays dead (`fi-bosses`).
    case bossDefeated
    case unknownSpecies
    /// Refused: nothing of that species waits on the leg named, or on any leg
    /// of the latest walk when none is. Knocked out since that walk, the
    /// traveller has met nothing.
    case notMet
}

/// What sending the plays of an open fight came to.
public enum FightKeeping: Sendable, Equatable {
    /// Every play now held. The caller's own list when it went on from what
    /// was held, and the plays already held when it did not.
    case kept([FightPlay])
    case rejected(FightRejection)
}

public enum FightSubmission: Sendable, Equatable {
    case accepted(FightResultPayload)
    case rejected(FightRejection)
}

/// Thrown by `FightStore.open` instead of returning `.opened`: decision 18
/// reads v3 damage from the wielded weapon's lifting skills
/// (`CombatStatistics.maxHitByAttack`), so a snapshot the engine could not
/// score for a single attack must never open, or it would sit as the one
/// open encounter and block every fight after it.
public enum FightOpenError: Error, Equatable, Sendable {
    case unplayable(UnplayableReason)

    public enum UnplayableReason: Equatable, Sendable {
        /// v3 needs one maxHit figure per attack card and the snapshot has
        /// none, with no specific weapon to blame.
        case missingMaxHitByAttack
        /// The worn weapon has no row in `DamageSkills.byWeapon`, or no
        /// `ItemCatalog` entry, so v3 has nothing to price its attacks with.
        case unknownWeapon(ItemID)
    }
}

/// Opens a fight by snapshotting its inputs against a server-issued seed,
/// replays a submission through the engine, and records what happened.
public protocol FightStore: Sendable {
    /// Opens an encounter under `rules` unless one is already open, the
    /// species is a boss the player has beaten in the region they are in, or
    /// the player has not met it where they say it is. The
    /// checks and the insert share one write transaction. `bodyMassKilograms`
    /// is the seven-day average v5 reads for hit points (decision 19); nil
    /// means the rules' reference mass. `leg` is where the phone says the
    /// fight is, kept only when the traveller could be there: a pile must
    /// never lie somewhere they have not been.
    func open(
        speciesID: SpeciesID,
        onLeg leg: Int?,
        levelsBySkill: [Skill: Int],
        bodyMassKilograms: Double?,
        rules: CombatRules,
        seed: UInt64,
        at date: Date,
        for user: UserID
    ) async throws -> FightOpening

    /// The open encounter as `open` issued it, with every play kept since, or nil.
    func openEncounter(for user: UserID) async throws -> FightTicket?

    /// What the encounter card shows before the player commits: the numbers
    /// `open` would snapshot now, with no seed and nothing written. Nil when
    /// the species is unknown.
    func preview(
        speciesID: SpeciesID,
        levelsBySkill: [Skill: Int],
        bodyMassKilograms: Double?,
        rules: CombatRules,
        for user: UserID
    ) async throws -> FightPreviewPayload?

    /// Keeps the plays of an open fight as they are made, so that any device
    /// takes it up where it was. `plays` is the whole fight so far: what goes
    /// on from the plays already held is added, once, and a list that does not
    /// changes nothing. What is eaten or drunk leaves the bag here.
    func keepPlays(
        fightID: Int64, plays: [FightPlay], at date: Date, for user: UserID
    ) async throws -> FightKeeping

    /// A fight still open at its `lostAt` is lost, with all that a loss costs,
    /// from that time on. Nothing watches the clock, so whatever next asks
    /// about the road, the bag or a fight calls this first.
    func loseFightLeftOpen(at date: Date, for user: UserID) async throws

    /// Replays the plays and pays what they earned, once. Refused until every
    /// one of them has been kept (`keepPlays`). The same plays and
    /// fingerprint again, which is what a phone sends when the answer was
    /// lost, are accepted with the first result and change nothing.
    func submit(
        fightID: Int64,
        plays: [FightPlay],
        fingerprint: String,
        at date: Date,
        for user: UserID
    ) async throws -> FightSubmission

    /// Nil means this store cannot confirm whether a fight is open.
    func hasOpenFight(for user: UserID) async throws -> Bool?

    /// One entry per species the user has fought, derived from the log.
    func records(for user: UserID) async throws -> [SpeciesRecordCounts]

    /// Every meeting with a former self that is over, oldest first: won, lost,
    /// got away from or walked past.
    func formerSelves(for user: UserID) async throws -> [FormerSelfRecordPayload]
}

public extension FightStore {
    func hasOpenFight(for user: UserID) async throws -> Bool? { nil }
    func formerSelves(for user: UserID) async throws -> [FormerSelfRecordPayload] { [] }

    /// For tests, whose fights are plain attacks: under rules v6, the last under
    /// which those can win, at the reference body mass. The routes never call
    /// these: they pass what the phone can play (`CombatRules.forClient`) and
    /// the player's body-mass average.
    func open(
        speciesID: SpeciesID, onLeg leg: Int? = nil, levelsBySkill: [Skill: Int], seed: UInt64, at date: Date,
        for user: UserID
    ) async throws -> FightOpening {
        try await open(speciesID: speciesID, onLeg: leg, levelsBySkill: levelsBySkill, bodyMassKilograms: nil,
                       rules: .v6, seed: seed, at: date, for: user)
    }

    func open(
        speciesID: SpeciesID, levelsBySkill: [Skill: Int], rules: CombatRules, seed: UInt64,
        at date: Date, for user: UserID
    ) async throws -> FightOpening {
        try await open(speciesID: speciesID, onLeg: nil, levelsBySkill: levelsBySkill, bodyMassKilograms: nil,
                       rules: rules, seed: seed, at: date, for: user)
    }

    func preview(
        speciesID: SpeciesID, levelsBySkill: [Skill: Int], for user: UserID
    ) async throws -> FightPreviewPayload? {
        try await preview(speciesID: speciesID, levelsBySkill: levelsBySkill, bodyMassKilograms: nil,
                          rules: .v6, for: user)
    }

    func preview(
        speciesID: SpeciesID, levelsBySkill: [Skill: Int], rules: CombatRules, for user: UserID
    ) async throws -> FightPreviewPayload? {
        try await preview(speciesID: speciesID, levelsBySkill: levelsBySkill, bodyMassKilograms: nil,
                          rules: rules, for: user)
    }
}

public enum BagUpdateResult: Sendable, Equatable {
    case updated(BagPayload)
    case unknownItem
    case notOwned
    case wrongSlot
    case requirementNotMet(EquipRequirement)
    /// It has worn to 0 and has to be repaired first (`GearWear`).
    case broken
}

public enum GearRepairResult: Sendable, Equatable {
    /// The bag as it is now: also what the same request sent again is answered with.
    case repaired(BagPayload)
    case refused(GearRepairRefusal)
    /// This `transactionID` already paid for something else.
    case conflict
}

public protocol BagStore: Sendable {
    func bag(for user: UserID) async throws -> BagPayload

    /// Wears `itemID` in `slot`, or clears the slot when nil. The requirement
    /// is checked against `levelsBySkill` here and nowhere else.
    func wear(
        itemID: ItemID?,
        slot: WornSlot,
        levelsBySkill: [Skill: Int],
        at date: Date,
        for user: UserID
    ) async throws -> BagUpdateResult

    /// Spends Kinetics to make a worn piece read 100 again.
    func repair(_ request: GearRepairRequest, at date: Date, for user: UserID) async throws -> GearRepairResult

    /// What is lying on the road from every fight lost, after rot.
    func pile(at date: Date, for user: UserID) async throws -> PilePayload

    /// Moves what remains of every pile the traveller has reached into the
    /// bag, and answers with that. A pile still ahead stays where it is.
    func recoverPile(at date: Date, for user: UserID) async throws -> PilePayload
}
