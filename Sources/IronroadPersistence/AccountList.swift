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

    /// A player's open sign-in on one kind of device, or the last one to end.
    private struct SignIn: Sendable, Equatable {
        let device: String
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
        let signIns: [SignIn]
        let sharedKeysUsedAt: Date?
        let hevy: String?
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
            guard try SQLiteSignInStore.keepsDevices(in: db) else { throw ReadError.olderDatabase }
            func date(_ seconds: Double?) -> Date? { seconds.map(Date.init(timeIntervalSince1970:)) }
            func signIns(of user: String) throws -> [SignIn] {
                try SignInDevice.allCases.compactMap { device in
                    try Row.fetchOne(db, sql: """
                        SELECT last_used_at, ended_at, ended_reason FROM sign_in WHERE user_id = ? AND device = ?
                        ORDER BY ended_at IS NOT NULL, ended_at DESC LIMIT 1
                        """, arguments: [user, device.rawValue]).map { row in
                        SignIn(device: device.words, lastUsedAt: Date(timeIntervalSince1970: row["last_used_at"]),
                               ending: date(row["ended_at"]).map { SignIn.Ending(at: $0, reason: row["ended_reason"]) })
                    }
                }
            }
            let players = try Row.fetchAll(db, sql: """
                SELECT user_id, label, apple_subject IS NOT NULL AS linked, shared_keys_used_at, closed_at,
                       erase_requested_at IS NOT NULL AS erasing, state AS hevy
                FROM account LEFT JOIN hevy_connection USING (user_id) ORDER BY user_id <> ?, label, user_id
                """, arguments: [UserID.owner.rawValue]).map { row in
                Player(user: row["user_id"], label: row["label"], isLinkedToApple: row["linked"],
                       signIns: try signIns(of: row["user_id"]), sharedKeysUsedAt: date(row["shared_keys_used_at"]), hevy: row["hevy"],
                       closedAt: date(row["closed_at"]), isToBeErased: row["erasing"])
            }
            let waiting = try Row.fetchAll(db, sql: "SELECT words, requested_at FROM join_request ORDER BY requested_at, words")
                .map { Waiting(words: $0["words"], askedAt: Date(timeIntervalSince1970: $0["requested_at"])) }
            return AccountList(players: players, waiting: waiting)
        }
    }

    public var text: String {
        func time(_ date: Date?) -> String { date?.formatted(.iso8601) ?? "never" }
        func words(_ signIn: SignIn) -> String {
            let state = signIn.ending.map {
                "ended \(time($0.at)) (\(SignInEnd(rawValue: $0.reason)?.words ?? $0.reason))"
            } ?? "open"
            return "\(signIn.device) \(state), last used \(time(signIn.lastUsedAt))"
        }
        let players = players.map { player in
            var fields = [player.user, "label: \(player.label ?? "(none)")",
                          "Apple Account: \(player.isLinkedToApple ? "linked" : "not linked")",
                          "sign-in: \(player.signIns.isEmpty ? "never" : player.signIns.map(words).joined(separator: "; "))"]
            // They open nobody else's record.
            if player.user == UserID.owner.rawValue { fields.append("shared keys last used: \(time(player.sharedKeysUsedAt))") }
            if let hevy = player.hevy { fields.append("own Hevy: \(hevy)") }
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

private extension SignInDevice {
    var words: String {
        switch self {
        case .iPhone: "iPhone"
        case .iPad: "iPad"
        case .watch: "Watch"
        }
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
