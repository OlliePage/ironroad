import Foundation
import GRDB
import IronroadCore
import IronroadServer

/// A player deleting their own account from the app
/// (`docs/superpowers/specs/2026-12-22-sign-in-design.md`, section 8). The
/// operator's way is `SQLiteAccountErasure`, whose row deletion this uses.
public struct SQLiteAccountDeletionStore: AccountDeletionStore {
    /// How long the `account` row stays. A request that was under way when they
    /// asked has long ended by then.
    private static let rowStays: TimeInterval = 60 * 60

    private let database: IronroadDatabase
    private let erasure: SQLiteAccountErasure

    public init(database: IronroadDatabase) {
        self.init(database: database, erasure: SQLiteAccountErasure(database: database))
    }

    /// Lets a test cut an erase short.
    init(database: IronroadDatabase, erasure: SQLiteAccountErasure) {
        (self.database, self.erasure) = (database, erasure)
    }

    public func close(_ user: UserID, askedBy subject: AppleSubject, at date: Date) async throws -> AccountClosing {
        guard user != .owner else { return .ownerStays }
        return try await database.writer.write { db in
            guard let linked = try Row.fetchOne(db, sql: "SELECT apple_subject FROM account WHERE user_id = ? AND closed_at IS NULL",
                                                arguments: [user.rawValue]) else { return .closedAlready }
            guard (linked["apple_subject"] as String?) == subject.value else { return .notTheirs }
            try SQLiteSignInStore.endAll(for: user, because: .closed, at: date, in: db)
            // Their Hevy key does not wait for the erase, which can fail and be
            // done again a day later. Without it the server stops reading.
            try SQLiteHevyConnectionStore.delete(for: user, in: db)
            // The name Ollie gave them goes at once too. The rest of the row says
            // nothing about them.
            try db.execute(sql: """
                UPDATE account SET apple_subject = NULL, apple_linked_at = NULL, label = NULL, closed_at = :now, erase_requested_at = :now
                WHERE user_id = :user
                """, arguments: ["now": date.timeIntervalSince1970, "user": user.rawValue])
            return .closed
        }
    }

    public func eraseRequested(at date: Date) async throws -> Int {
        let requests = try await database.writer.read { db in
            try Row.fetchAll(db, sql: """
                SELECT user_id, erase_requested_at FROM account WHERE erase_requested_at IS NOT NULL ORDER BY erase_requested_at, user_id
                """).map { (user: try UserID($0["user_id"]), at: $0["erase_requested_at"] as Double) }
        }
        var gone = 0
        var failure: (any Error)?
        for request in requests where request.user != .owner {
            do {
                try erasure.eraseWhileServing(request.user)
                guard date.timeIntervalSince1970 - request.at >= Self.rowStays else { continue }
                // If anything of theirs has come back since the line above, the
                // row stays, and the next pass does both again.
                if try erasure.removeAccount(request.user) { gone += 1 }
            } catch {
                failure = failure ?? error
            }
        }
        if let failure { throw failure }
        return gone
    }
}
