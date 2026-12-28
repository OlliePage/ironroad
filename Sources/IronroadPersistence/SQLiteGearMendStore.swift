import Foundation
import GRDB
import IronroadCore
import IronroadServer

/// One row for each mending, never rewritten. What a workout wore, and how worn
/// it was, is saved with the workout itself (`WornOutfitPiece`).
func migrateGearMending(in db: Database) throws {
    try db.execute(sql: """
        CREATE TABLE gear_mend (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            user_id TEXT NOT NULL,
            transaction_id TEXT NOT NULL,
            item_id TEXT NOT NULL,
            paid_with TEXT NOT NULL CHECK (paid_with IN ('kinetics', 'spare')),
            mended_at DOUBLE NOT NULL,
            UNIQUE (user_id, transaction_id)
        );
        CREATE INDEX idx_gear_mend_item ON gear_mend (user_id, item_id, mended_at);
        """)
}

/// The workouts behind each piece since it was last mended, or nil while
/// nothing wears: the switch is off, or the player has not rested at a campfire.
/// A campfire rested at stays theirs, so it mends from then on, wherever they are.
///
/// Nothing is counted up or stored. A workout counts while it stands, so
/// deleting one gives its wear back and editing one never counts it twice. One
/// that arrived while nothing wore says so itself, and never counts. Nor does
/// one that lifted nothing, or one from before the first rest.
func readGearWear(isOpen: Bool, in db: Database, for user: UserID) throws -> [ItemID: Int]? {
    guard isOpen, let firstRest = try Double.fetchOne(db, sql: """
        SELECT MIN(occurred_at) FROM journey_node_event WHERE user_id = ? AND kind = 'rest'
        """, arguments: [user.rawValue]) else { return nil }
    let rows = try Row.fetchAll(db, sql: """
        SELECT json_extract(piece.value, '$.itemID') AS worn_item, COUNT(*) AS workouts
        FROM workout_log log
        JOIN workout_scoring_input input ON input.user_id = log.user_id AND input.workout_id = log.workout_id
        JOIN json_each(input.input_json, '$.outfit.worn') piece
        WHERE log.user_id = ? AND log.deleted_at IS NULL AND log.ended_at > ?
          AND json_extract(piece.value, '$.wear') IS NOT NULL
          AND EXISTS (SELECT 1 FROM workout_set lift
                      WHERE lift.user_id = log.user_id AND lift.workout_id = log.workout_id AND lift.is_scored = 1)
          AND log.ended_at > COALESCE((SELECT MAX(mended_at) FROM gear_mend mend
                                       WHERE mend.user_id = log.user_id
                                         AND mend.item_id = json_extract(piece.value, '$.itemID')), 0)
        GROUP BY worn_item
        """, arguments: [user.rawValue, firstRest])
    return rows.reduce(into: [:]) { $0[ItemID(rawValue: $1["worn_item"])] = $1["workouts"] as Int }
}

/// Mending, over `gear_mend`, `kinetics_ledger` and `bag_item`. What it costs
/// and the mending itself are written together or not at all.
public struct SQLiteGearMendStore: GearMendStore {
    private let database: IronroadDatabase
    private let ladder: OutfitLadder?
    /// `IRONROAD_GEAR_WEAR`, where outfits count.
    private let isOpen: Bool

    public init(database: IronroadDatabase, ladder: OutfitLadder?, isOpen: Bool = false) {
        self.database = database
        self.ladder = ladder
        self.isOpen = isOpen && ladder != nil
    }

    public func wear(for user: UserID) async throws -> [ItemID: Int]? {
        guard isOpen else { return nil }
        return try await database.writer.read { try readGearWear(isOpen: isOpen, in: $0, for: user) }
    }

    public func mending(for user: UserID) async throws -> MendingPayload {
        try await database.writer.read { try mending(in: $0, for: user) }
    }

    public func mend(_ request: MendRequest, at date: Date, for user: UserID) async throws -> MendResult {
        try await database.writer.write { db in
            func receipt(duplicate: Bool) throws -> MendResult {
                .mended(MendReceipt(itemID: request.itemID, payWith: request.payWith, duplicate: duplicate,
                                    mending: try mending(in: db, for: user)))
            }
            // Before anything can refuse, so a retry gets its first answer.
            if let first = try Row.fetchOne(db, sql: "SELECT item_id, paid_with FROM gear_mend WHERE user_id = ? AND transaction_id = ?",
                                            arguments: [user.rawValue, request.transactionID]) {
                let item: String = first["item_id"], paidWith: String = first["paid_with"]
                guard item == request.itemID.rawValue, paidWith == request.payWith.rawValue else { return .conflict }
                return try receipt(duplicate: true)
            }
            guard isOpen, let ladder else { return .refused(.closed) }
            guard let wear = try readGearWear(isOpen: isOpen, in: db, for: user) else { return .refused(.noCampfire) }
            guard let price = ladder.mendThousandths(for: request.itemID) else { return .refused(.notMendable) }
            guard let held = try bagReadStacks(db, for: user).first(where: { $0.itemID == request.itemID }) else { return .refused(.notHeld) }
            guard GearWear.condition(after: wear[request.itemID] ?? 0) != .good else { return .refused(.stillGood) }

            switch request.payWith {
            case .spare:
                guard held.quantity > 1 else { return .refused(.noSpare) }
                try bagAdjust(db, item: request.itemID, by: -1, at: date, for: user)
            case .kinetics:
                guard try kineticsBalanceThousandths(in: db, for: user) >= price else { return .refused(.insufficientKinetics) }
                try recordKinetics(
                    KineticsLedgerEntry(kind: .mend, itemID: request.itemID.rawValue, quantity: 1, thousandths: -price),
                    transactionID: request.transactionID, at: date, in: db, for: user)
            }
            try db.execute(sql: "INSERT INTO gear_mend (user_id, transaction_id, item_id, paid_with, mended_at) VALUES (?, ?, ?, ?, ?)",
                           arguments: [user.rawValue, request.transactionID, request.itemID.rawValue, request.payWith.rawValue,
                                       date.timeIntervalSince1970])
            return try receipt(duplicate: false)
        }
    }

    private func mending(in db: Database, for user: UserID) throws -> MendingPayload {
        let balance = try kineticsWallet(in: db, for: user).balanceThousandths
        guard let ladder, let wear = try readGearWear(isOpen: isOpen, in: db, for: user) else {
            return MendingPayload(canMend: false, balanceThousandths: balance, pieces: [])
        }
        let held = Dictionary(uniqueKeysWithValues: try bagReadStacks(db, for: user).map { ($0.itemID, $0.quantity) })
        let pieces = OutfitGrade.allCases.reversed().flatMap(ladder.pieces(in:)).compactMap { item -> MendingPiecePayload? in
            guard let quantity = held[item.id], let price = ladder.mendThousandths(for: item.id) else { return nil }
            let workouts = wear[item.id] ?? 0
            return MendingPiecePayload(itemID: item.id, condition: GearWear.condition(after: workouts), workouts: workouts,
                                       nextStepAt: GearWear.nextStep(after: workouts), mendThousandths: price, spares: quantity - 1)
        }
        return MendingPayload(canMend: true, balanceThousandths: balance, pieces: pieces)
    }
}
