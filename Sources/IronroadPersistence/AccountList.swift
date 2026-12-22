import Foundation
import GRDB
import IronroadCore

/// `account-list`: who plays here, and who is waiting to be let in. It needs
/// only the database, so it cannot say how sign-in is set on the server.
///
/// It leaves out Apple's identifiers and the tags that name players' files, and
/// when anyone joined, which for the owner is only when their row was made.
public struct AccountList: Sendable, Equatable {
    public enum ReadError: Error, Sendable, Equatable, CustomStringConvertible {
        case noAccountTable

        public var description: String {
            "This database has no table of accounts yet. Start this build of the server on it, or on a copy, first."
        }
    }

    private struct Player: Sendable, Equatable {
        let user: String
        let label: String?
        let isLinkedToApple: Bool
        let sharedKeysUsedAt: Date?
        let closedAt: Date?
        let isToBeErased: Bool
    }

    private struct Waiting: Sendable, Equatable {
        let words: String
        let askedAt: Date
    }

    private let players: [Player]
    private let waiting: [Waiting]

    /// Only looks: it refuses a database that is not there, and never migrates one.
    public static func read(databasePath: String) throws -> AccountList {
        try IronroadDatabase.existing(path: databasePath, readOnly: true).writer.read { db in
            guard try db.tableExists("account") else { throw ReadError.noAccountTable }
            func date(_ seconds: Double?) -> Date? { seconds.map(Date.init(timeIntervalSince1970:)) }
            let players = try Row.fetchAll(db, sql: """
                SELECT user_id, label, apple_subject IS NOT NULL AS linked, shared_keys_used_at, closed_at,
                       erase_requested_at IS NOT NULL AS erasing
                FROM account ORDER BY user_id <> ?, label, user_id
                """, arguments: [UserID.owner.rawValue]).map { row in
                Player(user: row["user_id"], label: row["label"], isLinkedToApple: row["linked"],
                       sharedKeysUsedAt: date(row["shared_keys_used_at"]), closedAt: date(row["closed_at"]),
                       isToBeErased: row["erasing"])
            }
            let waiting = try Row.fetchAll(db, sql: "SELECT words, requested_at FROM join_request ORDER BY requested_at, words")
                .map { Waiting(words: $0["words"], askedAt: Date(timeIntervalSince1970: $0["requested_at"])) }
            return AccountList(players: players, waiting: waiting)
        }
    }

    public var text: String {
        func time(_ date: Date?) -> String { date?.formatted(.iso8601) ?? "never" }
        let players = players.map { player in
            var fields = [player.user, "label: \(player.label ?? "(none)")",
                          "Apple Account: \(player.isLinkedToApple ? "linked" : "not linked")"]
            // They open nobody else's record.
            if player.user == UserID.owner.rawValue { fields.append("shared keys last used: \(time(player.sharedKeysUsedAt))") }
            if let closedAt = player.closedAt {
                fields.append("closed: \(time(closedAt))\(player.isToBeErased ? ", to be erased" : "")")
            }
            return fields.joined(separator: "\t")
        }
        let waiting = waiting.map { "\($0.words)\tasked: \(time($0.askedAt))" }
        return """
            Players
            \(players.isEmpty ? "(none: the server makes the owner's account when it starts)" : players.joined(separator: "\n"))

            Waiting to be let in
            \(waiting.isEmpty ? "(nobody)" : waiting.joined(separator: "\n"))
            """
    }
}
