import Foundation

/// How gear that adds XP wears out, and what mending it costs
/// (`docs/product/2026-12-28-points-and-wear.md`). A piece wears by one in each
/// workout it adds to: never by a day, and never in a run it adds nothing to.
/// It never breaks, comes off or leaves the bag, and one mending makes it as
/// good as new.
///
/// Only the lifting outfits wear so far. Weapons and armour that matter in
/// fights alone wait until fights are open and can be measured.
public enum GearWear {
    public enum Condition: String, Codable, Sendable, CaseIterable {
        case good, worn, battered
    }

    struct Step: Sendable, Equatable {
        let condition: Condition
        /// The workouts behind a piece when the step begins.
        let workouts: Int
        /// How much is left of what the piece adds.
        let share: Double
    }

    /// Each step in turn. The last one lasts until the piece is mended.
    static let steps = [
        Step(condition: .good, workouts: 0, share: 1),
        Step(condition: .worn, workouts: 20, share: 0.9),
        Step(condition: .battered, workouts: 40, share: 0.75)
    ]

    /// What mending one piece costs, in thousandths of a Kinetic: what a shop
    /// pays for one. No shop price is on record for Blackiron, so its 16 is
    /// this table's own. A spare copy of the same piece pays instead.
    static let mendThousandths: [OutfitGrade: Int64] = [.early: 2_000, .mid: 4_000, .late: 8_000, .end: 16_000]

    private static func step(after workouts: Int) -> Step { steps.last { $0.workouts <= workouts } ?? steps[0] }

    public static func condition(after workouts: Int) -> Condition { step(after: workouts).condition }

    /// The workouts at which a piece next loses strength. Nil at its weakest.
    public static func nextStep(after workouts: Int) -> Int? { steps.first { $0.workouts > workouts }?.workouts }

    /// What a piece multiplies XP by with so many workouts behind it. `full` is
    /// what it multiplies by when it is good, and comes back untouched while it is.
    public static func multiplier(_ full: Double, after workouts: Int) -> Double {
        let share = step(after: workouts).share
        return share == 1 ? full : 1 + (full - 1) * share
    }
}

// MARK: - At a campfire

/// `GET /mending`: the outfit pieces a player owns, and what each needs.
public struct MendingPayload: Codable, Sendable, Equatable {
    /// False while nothing wears: the switch is off, or the player has not
    /// rested at a campfire yet. There are no pieces then.
    public let canMend: Bool
    public let balanceThousandths: Int64
    /// The strongest grade first, each from head to feet.
    public let pieces: [MendingPiecePayload]

    public init(canMend: Bool, balanceThousandths: Int64, pieces: [MendingPiecePayload]) {
        self.canMend = canMend
        self.balanceThousandths = balanceThousandths
        self.pieces = pieces
    }
}

public struct MendingPiecePayload: Codable, Sendable, Equatable {
    public let itemID: ItemID
    public let condition: GearWear.Condition
    /// Behind it since it was last mended, and where it next loses strength.
    public let workouts: Int
    public let nextStepAt: Int?
    public let mendThousandths: Int64
    /// Copies in the bag besides the one kept.
    public let spares: Int

    public init(itemID: ItemID, condition: GearWear.Condition, workouts: Int, nextStepAt: Int?, mendThousandths: Int64, spares: Int) {
        self.itemID = itemID
        self.condition = condition
        self.workouts = workouts
        self.nextStepAt = nextStepAt
        self.mendThousandths = mendThousandths
        self.spares = spares
    }
}

public enum MendPayment: String, Codable, Sendable, CaseIterable {
    case kinetics
    /// Another copy of the same piece, which is used up.
    case spare
}

/// `POST /mending`. The same id sent again gets the first answer.
public struct MendRequest: Codable, Sendable, Equatable {
    /// Its own prefix, because a mending paid in Kinetics shares the shop's ledger.
    static let idPrefix = "mend-"

    /// `mend-` and a lowercase UUID.
    public let transactionID: String
    public let itemID: ItemID
    public let payWith: MendPayment

    public init(transactionID: String, itemID: ItemID, payWith: MendPayment) {
        self.transactionID = transactionID
        self.itemID = itemID
        self.payWith = payWith
    }

    public var isValid: Bool {
        guard transactionID.hasPrefix(Self.idPrefix), !itemID.rawValue.isEmpty, itemID.rawValue.utf8.count <= 128 else { return false }
        let id = String(transactionID.dropFirst(Self.idPrefix.count))
        return UUID(uuidString: id)?.uuidString.lowercased() == id
    }
}

public struct MendReceipt: Codable, Sendable, Equatable {
    public let itemID: ItemID
    public let payWith: MendPayment
    /// True when this id had already mended it.
    public let duplicate: Bool
    /// As everything stands now.
    public let mending: MendingPayload

    public init(itemID: ItemID, payWith: MendPayment, duplicate: Bool, mending: MendingPayload) {
        self.itemID = itemID
        self.payWith = payWith
        self.duplicate = duplicate
        self.mending = mending
    }
}
