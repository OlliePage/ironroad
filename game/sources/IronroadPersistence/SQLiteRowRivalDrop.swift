import Foundation
import GRDB
import IronroadCore
import IronroadServer

/// The race ledger calls these in the meeting and settlement transactions.
/// Reading eligibility never advances the season or settles an open wager.
enum SQLiteRowRivalDrop {
    private static func eligibleCalendar(in db: Database, for user: UserID) throws -> RivalCalendar? {
        guard let json = try String.fetchOne(db, sql: """
            SELECT career_json FROM rival_profile p
            WHERE p.user_id = ? AND p.state = 'active' AND NOT EXISTS (
                SELECT 1 FROM bag_item b WHERE b.user_id = p.user_id AND b.item_id = ? AND b.quantity > 0
            )
            """, arguments: [user.rawValue, RivalWardrobe.riverItem]) else { return nil }
        return try? JSONDecoder().decode(RivalCalendar.self, from: Data(json.utf8))
    }

    static func candidate(in db: Database, for user: UserID) throws -> String? {
        try eligibleCalendar(in: db, for: user)?.riverLoss
    }

    /// Only for a verified win. The ledger supplies the loss identity frozen
    /// at the meeting. A subsequent loss of the same gloves has a new identity.
    static func transfer(in db: Database, for user: UserID, candidate: String, at now: Date = .now) throws -> String? {
        var returned: String?
        try db.inSavepoint {
            guard var calendar = try eligibleCalendar(in: db, for: user),
                  let item = try calendar.returnRiverPiece(candidate, in: db, at: now, for: user) else { return .commit }
            let json = String(decoding: try JSONEncoder().encode(calendar), as: UTF8.self)
            try db.execute(sql: "UPDATE rival_profile SET career_json = ? WHERE user_id = ? AND state = 'active'",
                           arguments: [json, user.rawValue])
            guard db.changesCount == 1 else { throw RivalError.stale }
            returned = item
            return .commit
        }
        return returned
    }
}
