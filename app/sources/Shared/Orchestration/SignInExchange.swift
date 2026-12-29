import Foundation
import IronroadCore

/// The three keys the server gives a player it has let in, and whose they are.
public struct SignInKeys: Equatable, Sendable {
    public let accountTag: String
    public let readKey: String
    /// What this device makes changes with. On a Watch it is a Watch's own narrow
    /// key, which opens only what a Watch may do.
    public let appWriteKey: String
    public let notificationWriteKey: String

    public init(accountTag: String, readKey: String, appWriteKey: String, notificationWriteKey: String) {
        self.accountTag = accountTag
        self.readKey = readKey
        self.appWriteKey = appWriteKey
        self.notificationWriteKey = notificationWriteKey
    }
}

public enum SignInAnswer: Equatable, Sendable {
    case signedIn(SignInKeys)
    /// Not let in yet. The words tell Ollie which request is theirs.
    case waiting([String])
}

/// Why a sign-in stopped, in the words the player reads.
public enum SignInProblem: Error, Equatable, Sendable, CaseIterable {
    case offline, appleUnreachable, appleFailed, refused, tookTooLong, notOpenYet, waitingListFull, tooManyNew, switchedOff, unexpected
    /// Asked to delete an account: with somebody else's Apple Account, or as the owner.
    case notTheirAccount, ownerStays

    /// Nothing this player does will let them in for now.
    public var isShut: Bool { self == .notOpenYet || self == .waitingListFull || self == .switchedOff }

    public var message: String {
        switch self {
        case .offline: "Ironroad can't be reached. Check your connection, then try again."
        case .appleUnreachable: "Apple can't be reached. Try again soon."
        case .appleFailed: "Apple couldn't sign you in. Check that you are signed in to your Apple Account in the Settings app, then try again."
        case .refused: "That sign-in was not accepted. Try again."
        case .tookTooLong: "That took too long. Try again."
        case .notOpenYet: "Ironroad is not open to other players yet."
        case .waitingListFull: "Too many people are waiting to be let in. Try again later."
        case .tooManyNew: "Too many new players joined today. Try again tomorrow."
        case .switchedOff: "Signing in is not open yet."
        case .unexpected: "Something went wrong. Try again soon."
        case .notTheirAccount: "That is not the Apple Account you play with. Try again with that one."
        case .ownerStays: "This account runs the server, so it can't be deleted here."
        }
    }
}

/// What the phone says to one server to sign a player in and out
/// (`docs/superpowers/specs/2026-12-22-sign-in-design.md`, section 1).
///
/// Apple's note, the ticket and the keys pass through here and are never logged.
public struct SignInExchange: Sendable {
    /// Posts to a path, with a key if there is one, and throws only when no
    /// answer came.
    public typealias Post = @Sendable (_ path: String, _ body: Data, _ key: String?) async throws -> (status: Int, body: Data)

    public struct Challenge: Decodable, Equatable, Sendable {
        let schemaVersion: Int
        public let nonce: String
        public let ticket: String
    }

    private static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return encoder
    }

    private let address: String
    private let device: SignInDevice
    private let post: Post

    /// - Parameters:
    ///   - address: The server's address exactly as `ServerWorld` has it. It goes
    ///     into what Apple signs, so that a note made for one server is useless
    ///     to another.
    ///   - device: An iPhone and an iPad are signed in side by side, so the
    ///     server has to know which this is.
    public init(address: String, device: SignInDevice, post: @escaping Post) {
        self.address = address
        self.device = device
        self.post = post
    }

    public func challenge() async throws -> Challenge {
        let answer = try await send("/auth/apple/challenge", Data())
        guard answer.status == 200 else { throw Self.problem(answer) }
        guard let challenge = try? JSONDecoder().decode(Challenge.self, from: answer.body), challenge.schemaVersion == 1,
              !challenge.nonce.isEmpty, !challenge.ticket.isEmpty else { throw SignInProblem.unexpected }
        return challenge
    }

    /// What Apple is asked to sign.
    public func appleNonce(for challenge: Challenge) -> String {
        SHA256.hexDigest(Array("\(address)\n\(challenge.nonce)".utf8))
    }

    public func signIn(_ challenge: Challenge, identityToken: String) async throws -> SignInAnswer {
        struct Note: Encodable {
            let schemaVersion = 1
            let ticket: String
            let identityToken: String
            let device: SignInDevice
        }
        let answer = try await send("/auth/apple/sign-in",
                                    Self.encoder.encode(Note(ticket: challenge.ticket, identityToken: identityToken, device: device)))
        guard answer.status == 200 || answer.status == 202 else { throw Self.problem(answer) }
        guard let reply = try? JSONDecoder().decode(Reply.self, from: answer.body), reply.schemaVersion == 1,
              let result = reply.answer(status: answer.status, for: device) else { throw SignInProblem.unexpected }
        return result
    }

    /// Tells the server that a sign-in is over. False means "ask again later".
    public func signOut(_ owed: OwedSignOut) async -> Bool {
        struct Goodbye: Encodable {
            let schemaVersion = 1
            let reason: OwedSignOut.Reason
        }
        guard owed.address == address, let body = try? Self.encoder.encode(Goodbye(reason: owed.reason)),
              let answer = try? await post("/auth/sign-out", body, owed.appWriteKey) else { return false }
        // 401: the key no longer opens anything, which is all this is for.
        return answer.status == 204 || answer.status == 401
    }

    /// Has the player's account deleted, with their own key and a fresh note.
    ///
    /// - Returns: Whether Apple has forgotten them too. If not, they take
    ///   Ironroad off their Apple Account themselves.
    public func deleteAccount(_ challenge: Challenge, identityToken: String, authorizationCode: String?,
                              appWriteKey: String) async throws -> Bool {
        struct Note: Encodable {
            let schemaVersion = 1
            let ticket: String
            let identityToken: String
            let authorizationCode: String?
        }
        struct Started: Decodable { let appleHasForgotten: Bool }
        let note = Note(ticket: challenge.ticket, identityToken: identityToken, authorizationCode: authorizationCode)
        let answer = try await send("/account/delete", Self.encoder.encode(note), appWriteKey)
        // 401: the account went before, and the answer to that was lost.
        if answer.status == 401 { return false }
        guard answer.status == 202 else {
            let problem = Self.problem(answer)
            throw problem == .refused ? SignInProblem.notTheirAccount : problem
        }
        return (try? JSONDecoder().decode(Started.self, from: answer.body))?.appleHasForgotten == true
    }

    /// What `GET /account` says. A server from before it says nothing of the kind.
    public static func canBeDeleted(_ answer: (status: Int, body: Data)) -> Bool {
        struct Account: Decodable { let canBeDeleted: Bool }
        return answer.status == 200 && (try? JSONDecoder().decode(Account.self, from: answer.body))?.canBeDeleted == true
    }

    // MARK: Answers

    private struct Reply: Decodable {
        let schemaVersion: Int
        let status: String
        let words: [String]?
        let accountTag, readKey, appWriteKey, notificationWriteKey, watchKey: String?

        func answer(status code: Int, for device: SignInDevice) -> SignInAnswer? {
            switch (code, status) {
            case (202, "waiting"):
                guard let words, !words.isEmpty, !words.contains(where: \.isEmpty) else { return nil }
                return .waiting(words)
            case (200, "signedIn"):
                // Half a set of keys would leave a phone that can read and not
                // write, or that does not know whose files are whose.
                guard let accountTag, AccountTag.isWellFormed(accountTag), let readKey, let notificationWriteKey,
                      [readKey, notificationWriteKey].allSatisfy(AccountTag.isPersonal),
                      let changes = device == .watch ? watchKey : appWriteKey,
                      device == .watch ? WatchGrant.isWatchKey(changes) : AccountTag.isPersonal(changes) else { return nil }
                return .signedIn(SignInKeys(accountTag: accountTag, readKey: readKey, appWriteKey: changes,
                                            notificationWriteKey: notificationWriteKey))
            default:
                return nil
            }
        }
    }

    private func send(_ path: String, _ body: Data, _ key: String? = nil) async throws -> (status: Int, body: Data) {
        do { return try await post(path, body, key) } catch { throw SignInProblem.offline }
    }

    private static func problem(_ answer: (status: Int, body: Data)) -> SignInProblem {
        struct Failure: Decodable {
            struct Detail: Decodable { let code: String }
            let error: Detail
        }
        switch (try? JSONDecoder().decode(Failure.self, from: answer.body))?.error.code {
        case "sign_in_refused": return .refused
        case "owner_stays": return .ownerStays
        case "ticket_expired": return .tookTooLong
        case "apple_unreachable": return .appleUnreachable
        case "not_open_yet": return .notOpenYet
        case "waiting_list_full": return .waitingListFull
        case "too_many_new_players": return .tooManyNew
        case "sign_in_unavailable": return .switchedOff
        // A server from before sign-in has no such address.
        default: return answer.status == 404 ? .switchedOff : .unexpected
        }
    }
}

/// A sign-out the server has not heard about. The phone forgets everything else
/// at once, and keeps this until the server answers, even if somebody else has
/// signed in by then.
public struct OwedSignOut: Codable, Equatable, Sendable {
    public enum Reason: String, Codable, Sendable {
        /// The player tapped Sign out.
        case player
        /// Apple says that Ironroad was removed from their Apple Account.
        case apple
    }

    public let address: String
    public let appWriteKey: String
    public let reason: Reason

    public init(address: String, appWriteKey: String, reason: Reason) {
        self.address = address
        self.appWriteKey = appWriteKey
        self.reason = reason
    }
}
