import Foundation
import GRDB
import IronroadCore

/// What a player has sold and bought, in whole thousandths of a Kinetic. It
/// stands apart from `kinetics_forge`, which holds what workouts forged:
/// `reconcileKinetics` works every forge out again after a correction, and a
/// sale is a thing that happened once and never replays. Rows are only added.
func migrateKineticsLedger(in db: Database) throws {
    try db.execute(sql: """
        CREATE TABLE kinetics_ledger (
            id             INTEGER PRIMARY KEY AUTOINCREMENT,
            user_id        TEXT NOT NULL,
            transaction_id TEXT NOT NULL,
            kind           TEXT NOT NULL,
            item_id        TEXT NOT NULL,
            quantity       INTEGER NOT NULL CHECK (quantity > 0),
            thousandths    INTEGER NOT NULL CHECK (thousandths <> 0),
            occurred_at    DOUBLE NOT NULL,
            UNIQUE (user_id, transaction_id)
        )
        """)
}

/// One sale or purchase. `thousandths` is above zero for a sale and below it
/// for a purchase.
struct KineticsLedgerEntry: Sendable, Equatable {
    let kind: ShopTransactionKind
    let itemID: String
    let quantity: Int
    let thousandths: Int64
}

func recordKinetics(_ entry: KineticsLedgerEntry, transactionID: String, at date: Date, in db: Database, for user: UserID) throws {
    try db.execute(
        sql: """
            INSERT INTO kinetics_ledger (user_id, transaction_id, kind, item_id, quantity, thousandths, occurred_at)
            VALUES (?, ?, ?, ?, ?, ?, ?)
            """,
        arguments: [user.rawValue, transactionID, entry.kind.rawValue, entry.itemID, entry.quantity, entry.thousandths,
                    date.timeIntervalSince1970]
    )
}

func readKinetics(transactionID: String, in db: Database, for user: UserID) throws -> KineticsLedgerEntry? {
    guard let row = try Row.fetchOne(
        db, sql: "SELECT kind, item_id, quantity, thousandths FROM kinetics_ledger WHERE user_id = ? AND transaction_id = ?",
        arguments: [user.rawValue, transactionID]
    ), let kind = ShopTransactionKind(rawValue: row["kind"]) else { return nil }
    return KineticsLedgerEntry(kind: kind, itemID: row["item_id"], quantity: row["quantity"], thousandths: row["thousandths"])
}

/// Sales less purchases, plus each settled wager once.
func kineticsLedgerThousandths(in db: Database, for user: UserID) throws -> Int64 {
    let shop = try Int64.fetchOne(db, sql: "SELECT COALESCE(SUM(thousandths), 0) FROM kinetics_ledger WHERE user_id = ?",
                                 arguments: [user.rawValue]) ?? 0
    return try shop + rookTransfers(in: db, for: user)
}

/// The true balance, which a correction can take below zero.
func kineticsBalanceThousandths(in db: Database, for user: UserID) throws -> Int64 {
    try Kinetics.balanceThousandths(bankedUnits: bankedKineticsUnits(in: db, for: user),
                                    ledgerThousandths: kineticsLedgerThousandths(in: db, for: user))
}

/// The one way a wallet is made, for every screen that shows one.
func kineticsWallet(in db: Database, for user: UserID) throws -> KineticsWallet {
    try Kinetics.wallet(bankedUnits: bankedKineticsUnits(in: db, for: user),
                        ledgerThousandths: kineticsLedgerThousandths(in: db, for: user))
}
