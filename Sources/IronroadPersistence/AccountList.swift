import Foundation
import GRDB
import IronroadCore
import IronroadServer

/// `account-list`: who plays here, and who is waiting to be let in. It needs
/// only the database, so it cannot say how sign-in is set on the server.
///
/// It leaves out Apple's identifiers and the tags that name players' files, and
/// when anyone joined, which for the owner is only when their row was made.
public struct AccountList: Sendable, Equatable {
    public enum ReadError: Error, Sendable, Equatable, CustomStringConvertible {
        case olderDatabase

        public var description: String {
            """
            This database was last used by an older server, so it has no accounts or sign-ins to list. Start this build of \
            the server on it, or on a copy, first.
            """
        }
    }

    /// A player's open sign-in, or the last one to end.
    private struct SignIn: Sendable, Equatable {
        let lastUsedAt: Date
        let ending: Ending?

        struct Ending: Sendable, Equatable {
            let at: Date
            let reason: String
        }
    }

    private struct Player: Sendable, Equatable {
        let user: String
        let label: String?
        let isLinkedToApple: Bool
        let signIn: SignIn?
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
            guard try db.tableExists("sign_in") else { throw ReadError.olderDatabase }
            func date(_ seconds: Double?) -> Date? { seconds.map(Date.init(timeIntervalSince1970:)) }
            func signIn(of user: String) throws -> SignIn? {
                try Row.fetchOne(db, sql: """
                    SELECT last_used_at, ended_at, ended_reason FROM sign_in WHERE user_id = ?
                    ORDER BY ended_at IS NOT NULL, ended_at DESC LIMIT 1
                    """, arguments: [user]).map { row in
                    SignIn(lastUsedAt: Date(timeIntervalSince1970: row["last_used_at"]),
                           ending: date(row["ended_at"]).map { SignIn.Ending(at: $0, reason: row["ended_reason"]) })
                }
            }
            let players = try Row.fetchAll(db, sql: """
                SELECT user_id, label, apple_subject IS NOT NULL AS linked, shared_keys_used_at, closed_at,
                       erase_requested_at IS NOT NULL AS erasing
                FROM account ORDER BY user_id <> ?, label, user_id
                """, arguments: [UserID.owner.rawValue]).map { row in
                Player(user: row["user_id"], label: row["label"], isLinkedToApple: row["linked"],
                       signIn: try signIn(of: row["user_id"]), sharedKeysUsedAt: date(row["shared_keys_used_at"]),
                       closedAt: date(row["closed_at"]), isToBeErased: row["erasing"])
            }
            let waiting = try Row.fetchAll(db, sql: "SELECT words, requested_at FROM join_request ORDER BY requested_at, words")
                .map { Waiting(words: $0["words"], askedAt: Date(timeIntervalSince1970: $0["requested_at"])) }
            return AccountList(players: players, waiting: waiting)
        }
    }

    public var text: String {
        func time(_ date: Date?) -> String { date?.formatted(.iso8601) ?? "never" }
        func words(_ signIn: SignIn?) -> String {
            guard let signIn else { return "never" }
            let state = signIn.ending.map {
                "ended \(time($0.at)) (\(SignInEnd(rawValue: $0.reason)?.words ?? $0.reason))"
            } ?? "open"
            return "\(state), last used \(time(signIn.lastUsedAt))"
        }
        let players = players.map { player in
            var fields = [player.user, "label: \(player.label ?? "(none)")",
                          "Apple Account: \(player.isLinkedToApple ? "linked" : "not linked")",
                          "sign-in: \(words(player.signIn))"]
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

private extension SignInEnd {
    var words: String {
        switch self {
        case .signedOut: "signed out"
        case .replaced: "a newer sign-in took over"
        case .unused: "not used for 180 days"
        case .expired: "a year old"
        case .apple: "removed at Apple"
        case .operator: "by a command"
        case .closed: "the account was closed"
        }
    }
}
