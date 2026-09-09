import Foundation
import IronroadCore

public struct FightTicket: Sendable, Equatable {
    public let fightID: Int64
    public let input: FightInput
    public let species: Species

    public init(fightID: Int64, input: FightInput, species: Species) {
        self.fightID = fightID
        self.input = input
        self.species = species
    }
}

public enum FightRejection: String, Sendable, Equatable {
    case notFound
    case alreadySubmitted
    case invalidPlays
    case replayMismatch
    /// Opened under a rules version the engine no longer supports.
    case staleRules
}

public enum FightSubmission: Sendable, Equatable {
    case accepted(FightResultPayload)
    case rejected(FightRejection)
}

/// Opens a fight by snapshotting its inputs against a server-issued seed,
/// replays a submission through the engine, and records what happened.
public protocol FightStore: Sendable {
    /// Nil when the species is unknown.
    func open(
        speciesID: SpeciesID,
        levelsBySkill: [Skill: Int],
        seed: UInt64,
        at date: Date,
        for user: UserID
    ) async throws -> FightTicket?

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
}

public extension FightStore {
    func hasOpenFight(for user: UserID) async throws -> Bool? { nil }
}

public enum BagUpdateResult: Sendable, Equatable {
    case updated(BagPayload)
    case unknownItem
    case notOwned
    case wrongSlot
    case requirementNotMet(EquipRequirement)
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

    /// What is lying where the character last fell, after rot.
    func pile(at date: Date, for user: UserID) async throws -> PilePayload

    /// Moves what remains of every open pile into the bag.
    func recoverPile(at date: Date, for user: UserID) async throws -> PilePayload
}
