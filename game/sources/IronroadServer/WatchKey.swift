import Foundation
import IronroadCore

/// The key a Watch makes changes with: a short list of routes and nothing else
/// (`docs/superpowers/specs/2026-12-26-watch-key-design.md`). The iPhone asks
/// for it and passes it on, and it is never stronger than the key that asked.
///
/// Kept and hidden like a `PersonalKey`: the server has only its fingerprint,
/// and it does not print itself.
public struct WatchKey: Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    static let prefix = "irw1_"

    /// Only for the answer to the request that made it. It cannot be shown again.
    public let text: String

    public init() {
        text = Self.prefix + Base64URL.encode((0..<32).map { _ in UInt8.random(in: .min ... .max) })
    }

    /// Whether a header is one of these or nothing. No other credential may
    /// begin like one (`ServerConfiguration`), so each is looked up in one place.
    static func isOne(_ header: String) -> Bool { header.utf8.starts(with: prefix.utf8) }

    /// What is kept of a key, and what it is found by.
    public static func fingerprint(of header: String) -> Data { PersonalKey.fingerprint(of: header) }

    public var description: String { "<redacted Watch key>" }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: [:]) }
}

/// A Watch key that has not ended, found by its fingerprint.
public struct OpenWatchKey: Sendable, Equatable {
    public let user: UserID
    /// The sign-in it goes with. Nil if it was made with a shared key.
    public let signInID: String?
    /// The fingerprint of the app-write key that asked for it. With no sign-in,
    /// the key is good only while that is still the server's shared one. The
    /// store cannot know, so whoever reads this has to check.
    public let madeBy: Data
    /// As last written down, which is up to a day behind.
    public let lastUsedAt: Date?

    public init(user: UserID, signInID: String?, madeBy: Data, lastUsedAt: Date?) {
        self.user = user
        self.signInID = signInID
        self.madeBy = madeBy
        self.lastUsedAt = lastUsedAt
    }
}

/// Every player's Watch keys: one at most that their iPhone asked for, and one
/// at most from signing in on the Watch itself. Each also ends with the sign-in
/// that made it, which `SignInStore` sees to.
public protocol WatchKeyStore: Sendable {
    /// Nil if unknown, its sign-in has ended or run out, or the account is closed.
    func watchKey(fingerprint: Data, at date: Date) async throws -> OpenWatchKey?
    /// Makes the key a player's iPhone asks for, in place of any earlier one. Nil if the caller's
    /// sign-in is no longer open or the account is closed, and then nothing has
    /// changed: a request that arrives late must not end the key of the sign-in
    /// that has taken its place.
    ///
    /// - Parameter madeBy: The fingerprint of the app-write key that asked.
    func makeWatchKey(for caller: Caller, madeBy: Data, at date: Date) async throws -> WatchKey?
    /// Ends both, and with its own the Watch's sign-in.
    func endWatchKey(for user: UserID, at date: Date) async throws
    /// Notes that the player's key worked, at most once a day.
    func noteWatchKeyUse(for user: UserID, at date: Date) async throws
}
