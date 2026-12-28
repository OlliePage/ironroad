import Foundation
import GRDB
import IronroadCore
import IronroadServer

/// The commands that let people in, sign them out and close their accounts
/// (`docs/superpowers/specs/2026-12-22-sign-in-design.md`, section 5). Each is
/// one transaction, needs only the database, and takes effect on a running
/// server's next request. Each answers with what to tell Ollie.
///
/// Neither Apple's identifier nor a key is ever in an answer or an error.
public struct SQLiteAccountCommands: Sendable {
    /// Why a command changed nothing.
    public enum Refusal: Error, Sendable, Equatable, CustomStringConvertible {
        case olderDatabase
        case nobodyWaiting(words: String)
        case badLabel
        case labelTaken(String)
        case unknownAccount(String)
        case alreadyLinked(String)
        case toBeErased(String)
        case ownerStaysOpen
        case alreadyClosed(String)

        public var description: String {
            let reason = switch self {
            case .olderDatabase: "This database was last used by an older server. Start this build of the server on it first."
            case .nobodyWaiting(let words):
                "Nobody waiting has the words \(words). account-list shows who is. A request is forgotten after 14 days."
            case .badLabel: "A label is 1 to 40 characters on one line."
            case .labelTaken(let label): """
                Somebody already plays under the label \(label). If this is the same person, use account-link. If not, choose \
                another label.
                """
            case .unknownAccount(let user): "No player has the id \(user). account-list shows every account."
            case .alreadyLinked(let user): """
                \(user) already has an Apple Account linked. Add --replace only if this is the same person with another Apple \
                Account: it signs them out and gives their record to the new one.
                """
            case .toBeErased(let user): "\(user) has asked for their data to be erased, so nobody can be given it."
            case .ownerStaysOpen: "The owner's account cannot be closed."
            case .alreadyClosed(let user): "\(user) is closed already."
            }
            return "Nothing was changed. \(reason)"
        }
    }

    private let database: IronroadDatabase

    public init(database: IronroadDatabase) { self.database = database }

    // MARK: Letting people in

    /// Makes a new account for somebody who is waiting.
    public func admit(words: String, label: String, at date: Date) throws -> String {
        let label = label.trimmingCharacters(in: .whitespaces)
        // `account-list` gives each player one line, with tabs between its parts.
        guard (1...40).contains(label.count), label.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) && !CharacterSet.newlines.contains($0) })
        else { throw Refusal.badLabel }
        return try write { db in
            let labels = try String.fetchAll(db, sql: "SELECT label FROM account WHERE closed_at IS NULL AND label IS NOT NULL")
            if let taken = labels.first(where: { $0.lowercased() == label.lowercased() }) { throw Refusal.labelTaken(taken) }
            let subject = try takeRequest(words, in: db)
            let user = try UserID(UUID().uuidString.lowercased())
            let tag = (0..<32).map { _ in String(format: "%02x", UInt8.random(in: .min ... .max)) }.joined()
            let now = date.timeIntervalSince1970
            try db.execute(sql: """
                INSERT INTO account (user_id, local_tag, label, apple_subject, apple_linked_at, joined_at) VALUES (?, ?, ?, ?, ?, ?)
                """, arguments: [user.rawValue, tag, label, subject, now, now])
            try provisionDefaultNotificationPreferences(for: user, at: date, in: db)
            try insertDecaySpeed(.initial, startingAt: date, in: db, for: user)
            return "\(label) has been let in, with the id \(user). They can tap Sign in with Apple again now."
        }
    }

    /// Gives somebody who is waiting an account that is already there, and opens
    /// it again if it was closed. This is the only way to become the owner.
    public func link(words: String, to user: UserID, replacing: Bool, at date: Date) throws -> String {
        try write { db in
            let account = try account(user, in: db)
            guard !account.isToBeErased else { throw Refusal.toBeErased(user.rawValue) }
            let subject = try takeRequest(words, in: db)
            if replacing {
                try SQLiteSignInStore.endAll(for: user, because: .operator, at: date, in: db)
                try db.execute(sql: "UPDATE account SET apple_subject = NULL WHERE user_id = ?", arguments: [user.rawValue])
            }
            try db.execute(sql: """
                UPDATE account SET apple_subject = ?, apple_linked_at = ?, closed_at = NULL
                WHERE user_id = ? AND apple_subject IS NULL
                """, arguments: [subject, date.timeIntervalSince1970, user.rawValue])
            guard db.changesCount == 1 else { throw Refusal.alreadyLinked(user.rawValue) }
            return """
                \(account.name) is linked to that Apple Account\(account.isClosed ? ", and open again" : ""). They can tap Sign in \
                with Apple again now.
                """
        }
    }

    public func refuse(words: String) throws -> String {
        try write { db in
            _ = try takeRequest(words, in: db)
            return "The request from \(words) is gone. Nothing stops them asking again."
        }
    }

    /// Whose request it is, which is then no longer waiting.
    private func takeRequest(_ words: String, in db: Database) throws -> String {
        guard let subject = try String.fetchOne(db, sql: "SELECT apple_subject FROM join_request WHERE words = ?", arguments: [words])
        else { throw Refusal.nobodyWaiting(words: words) }
        try db.execute(sql: "DELETE FROM join_request WHERE words = ?", arguments: [words])
        return subject
    }

    // MARK: Signing out and closing

    public func signOut(_ user: UserID, at date: Date) throws -> String {
        try write { db in
            let account = try account(user, in: db)
            let hadWatchKey = try Row.fetchOne(db, sql: "SELECT 1 FROM watch_key WHERE user_id = ?", arguments: [user.rawValue]) != nil
            let ended = try SQLiteSignInStore.endAll(for: user, because: .operator, at: date, in: db)
            return (ended ? "\(account.name) is signed out." : "\(account.name) was not signed in.")
                + (hadWatchKey ? " Their Watch key was ended." : "") + (user == .owner ? Self.sharedKeys : "")
        }
    }

    /// - Parameter unlinking: For a restored backup, which may have brought back
    ///   people who had left. Nobody can sign in again until they are linked,
    ///   and the server reads nobody's Hevy until they give their key again.
    public func signOutEveryone(unlinking: Bool, at date: Date) throws -> String {
        try write { db in
            // By themselves, because one made with a shared key has no sign-in
            // to end with.
            try db.execute(sql: "DELETE FROM watch_key")
            let watchKeys = db.changesCount
            // Every account, and not only those signed in, so that no device is
            // left getting notifications.
            let ended = try String.fetchAll(db, sql: "SELECT user_id FROM account").filter {
                try SQLiteSignInStore.endAll(for: UserID($0), because: .operator, at: date, in: db)
            }.count
            var text = ended == 1 ? "1 player was signed out." : "\(ended) players were signed out."
            if unlinking {
                try db.execute(sql: "UPDATE account SET apple_subject = NULL WHERE apple_subject IS NOT NULL")
                let links = db.changesCount
                try db.execute(sql: "DELETE FROM join_request")
                text += """
                     \(links) Apple \(links == 1 ? "Account was" : "Accounts were") unlinked and \(db.changesCount) waiting \
                    \(db.changesCount == 1 ? "request" : "requests") cleared. Everyone has to sign in again and be given their own \
                    record with account-link, the owner first.
                    """
                // A backup brings back a key that its player had taken away.
                try db.execute(sql: "DELETE FROM hevy_connection")
                text += db.changesCount == 1 ? " 1 player's Hevy key was deleted." : " \(db.changesCount) players' Hevy keys were deleted."
            }
            return text + (watchKeys == 1 ? " 1 Watch key was ended." : " \(watchKeys) Watch keys were ended.") + Self.sharedKeys
        }
    }

    private static let sharedKeys = " If the shared keys are still on, they go on opening the owner's record."

    public func close(_ user: UserID, at date: Date) throws -> String {
        guard user != .owner else { throw Refusal.ownerStaysOpen }
        return try write { db in
            let account = try account(user, in: db)
            guard !account.isClosed else { throw Refusal.alreadyClosed(user.rawValue) }
            try SQLiteSignInStore.endAll(for: user, because: .closed, at: date, in: db)
            try SQLiteHevyConnectionStore.delete(for: user, in: db)
            let hadHevyKey = db.changesCount > 0
            try db.execute(sql: "UPDATE account SET apple_subject = NULL, closed_at = ? WHERE user_id = ?",
                           arguments: [date.timeIntervalSince1970, user.rawValue])
            return """
                \(account.name) is closed: they are signed out and their Apple Account no longer opens anything.\
                \(hadHevyKey ? " Their Hevy key was deleted." : "") Their record is \
                still here. account-link opens it again, and account-erase deletes it.
                """
        }
    }

    // MARK: -

    private struct Account {
        let name: String
        let isClosed: Bool
        let isToBeErased: Bool
    }

    private func account(_ user: UserID, in db: Database) throws -> Account {
        guard let row = try Row.fetchOne(db, sql: """
            SELECT label, closed_at IS NOT NULL AS closed, erase_requested_at IS NOT NULL AS erasing FROM account WHERE user_id = ?
            """, arguments: [user.rawValue]) else { throw Refusal.unknownAccount(user.rawValue) }
        let label: String? = row["label"]
        return Account(name: label.map { "\($0) (\(user))" } ?? user.rawValue, isClosed: row["closed"], isToBeErased: row["erasing"])
    }

    private func write(_ change: (Database) throws -> String) throws -> String {
        try database.writer.write { db in
            guard try SQLiteSignInStore.keepsDevices(in: db) else { throw Refusal.olderDatabase }
            return try change(db)
        }
    }
}
