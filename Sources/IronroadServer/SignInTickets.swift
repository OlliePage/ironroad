import Crypto
import Foundation

/// The ticket every sign-in starts with
/// (`docs/superpowers/specs/2026-12-22-sign-in-design.md`, section 1).
///
/// A ticket is a random nonce and the second it stops working, signed with a
/// key that is made with this value and kept nowhere else. Handing one out
/// stores nothing, so a stranger has nothing to fill up, and a restart only
/// means asking again. All that is remembered is a ticket that has been used,
/// until it would have run out anyway.
public actor SignInTickets {
    /// What the phone is sent. Neither part may be logged, so it does not print
    /// itself. The empty mirror is for `dump`, which looks inside a value.
    public struct Issued: Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
        public let nonce: String
        public let ticket: String

        public var description: String { "<redacted sign-in ticket>" }
        public var debugDescription: String { description }
        public var customMirror: Mirror { Mirror(self, children: [:]) }
    }

    /// A ticket this server made, read back. It does not print itself either.
    struct Ticket: Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
        let nonce: String
        let expiresAt: Int64

        var description: String { "<redacted sign-in ticket>" }
        var debugDescription: String { description }
        var customMirror: Mirror { Mirror(self, children: [:]) }
    }

    /// Given to the one caller that used a ticket, so that nobody else can take
    /// the mark back. There is nothing secret in it.
    public struct Mark: Sendable {
        fileprivate let number: Int
    }

    private static let lifetime: TimeInterval = 10 * 60

    private let key = SymmetricKey(size: .bits256)
    private let now: @Sendable () -> Date
    /// Used tickets, by nonce.
    private var used: [String: (number: Int, expiresAt: Int64)] = [:]
    private var marksMade = 0

    public init(now: @escaping @Sendable () -> Date = Date.init) {
        self.now = now
    }

    public nonisolated func issue() -> Issued {
        let nonce = Base64URL.encode((0..<32).map { _ in UInt8.random(in: .min ... .max) })
        let expiresAt = Int64(now().timeIntervalSince1970 + Self.lifetime)
        let signed = "\(nonce).\(expiresAt)"
        let signature = HMAC<SHA256>.authenticationCode(for: Data(signed.utf8), using: key)
        return Issued(nonce: nonce, ticket: "\(signed).\(Base64URL.encode(signature))")
    }

    /// - Throws: `.ticketNotOurs` or `.ticketExpired`. Whether it has been used
    ///   is for `use` to say, once the note that came with it has passed.
    nonisolated func read(_ text: String) throws(SignInFailure) -> Ticket {
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        // The library compares signatures in constant time.
        guard parts.count == 3,
              let signature = Base64URL.decode(parts[2]),
              HMAC<SHA256>.isValidAuthenticationCode(
                  signature, authenticating: Data("\(parts[0]).\(parts[1])".utf8), using: key
              ),
              let expiresAt = Int64(parts[1])
        else { throw .ticketNotOurs }
        guard !Self.hasExpired(expiresAt, at: now()) else { throw .ticketExpired }
        return Ticket(nonce: String(parts[0]), expiresAt: expiresAt)
    }

    /// Marks a ticket as used. Nothing is awaited between looking and marking,
    /// so of two copies at the same moment only one gets through.
    ///
    /// The expiry is checked again because Apple's keys may have been fetched
    /// since the ticket was read, and a mark is forgotten once it runs out.
    func use(_ ticket: Ticket) throws(SignInFailure) -> Mark {
        let now = now()
        used = used.filter { !Self.hasExpired($0.value.expiresAt, at: now) }
        guard !Self.hasExpired(ticket.expiresAt, at: now) else { throw .ticketExpired }
        guard used[ticket.nonce] == nil else { throw .ticketUsed }
        marksMade += 1
        used[ticket.nonce] = (marksMade, ticket.expiresAt)
        return Mark(number: marksMade)
    }

    /// Lets a ticket be used again. Only for when its note was good and the
    /// server itself then failed.
    public func takeBack(_ mark: Mark) {
        used = used.filter { $0.value.number != mark.number }
    }

    /// How many used tickets are held. For the tests.
    var rememberedCount: Int { used.count }

    private static func hasExpired(_ expiresAt: Int64, at now: Date) -> Bool {
        now.timeIntervalSince1970 >= TimeInterval(expiresAt)
    }
}
