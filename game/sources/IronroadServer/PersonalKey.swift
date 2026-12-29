import Crypto
import Foundation

/// A player's own key, which their iPhone or Watch sends as the whole
/// `Authorization` header (`docs/superpowers/specs/2026-12-22-sign-in-design.md`,
/// section 3).
///
/// Whoever holds one is that player, so the server keeps only its fingerprint
/// and a key does not print itself. The empty mirror is for `dump`, which looks
/// inside a value.
public struct PersonalKey: Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    static let prefix = "irk1_"

    /// Only for the answer to the sign-in that made it. It cannot be shown again.
    public let text: String

    init() {
        text = Self.prefix + Base64URL.encode((0..<32).map { _ in UInt8.random(in: .min ... .max) })
    }

    /// Whether a header is one of these or nothing. No other credential may
    /// begin like one (`ServerConfiguration`), so each is looked up in one place.
    static func isOne(_ header: String) -> Bool { header.utf8.starts(with: prefix.utf8) }

    /// What is kept of a key, and what it is found by. A key is 32 random bytes,
    /// which nobody can guess their way back to, so no slow hash is needed.
    public static func fingerprint(of header: String) -> Data { Data(SHA256.hash(data: Data(header.utf8))) }

    public var description: String { "<redacted player's key>" }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: [:]) }
}

/// The three keys of one sign-in, made new each time.
public struct SignInKeys: Sendable {
    public let read = PersonalKey()
    public let appWrite = PersonalKey()
    public let notificationWrite = PersonalKey()

    public init() {}

    /// Each key with the one scope it opens.
    public var byScope: [(scope: AppAuthenticator.Scope, key: PersonalKey)] {
        [(.read, read), (.appWrite, appWrite), (.notificationWrite, notificationWrite)]
    }
}
