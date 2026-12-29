import CryptoExtras
import Foundation
import IronroadCore
import Logging

/// The check a sign-in failed. The name goes in the log and gives nothing away
/// about the note, the ticket or the person.
public enum SignInFailure: String, Error, Sendable {
    case tooLarge
    case malformed
    case ticketNotOurs
    case ticketExpired
    case algorithm
    /// Apple has no key of the name the note gives.
    case key
    /// There are no keys to check with, or the ones held may be out of date.
    case appleUnreachable
    case signature
    /// Apple's signature holds, but what it signed is not strict JSON.
    case claims
    case issuer
    case audience
    case expired
    case nonce
    case person
    case ticketUsed

    /// All the phone is ever told.
    public enum Answer: String, Sendable {
        /// 401 `sign_in_refused`.
        case refused
        /// 409 `ticket_expired`: ask for a new ticket and start again.
        case ticketExpired
        /// 503 `apple_unreachable`: try later.
        case appleUnreachable
    }

    public var answer: Answer {
        switch self {
        case .ticketNotOurs, .ticketExpired, .ticketUsed:
            .ticketExpired
        case .appleUnreachable:
            .appleUnreachable
        case .tooLarge, .malformed, .algorithm, .key, .signature, .claims,
             .issuer, .audience, .expired, .nonce, .person:
            .refused
        }
    }
}

/// Apple's name for one person, the same at every sign-in. It is stored,
/// because it is how a player is recognised, but never logged, so it does not
/// print itself.
public struct AppleSubject: Hashable, Sendable, CustomStringConvertible, CustomDebugStringConvertible,
    CustomReflectable {
    public let value: String

    /// Nil unless `value` is 1 to 255 printable ASCII characters.
    init?(_ value: String?) {
        guard let value, (1...255).contains(value.utf8.count),
              value.utf8.allSatisfy({ (0x20...0x7E).contains($0) }) else { return nil }
        self.value = value
    }

    public var description: String { "<redacted Apple subject>" }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: [:]) }
}

/// A note that passed every check. Its ticket is now used up.
public struct AcceptedAppleNote: Sendable {
    public let subject: AppleSubject
    /// For `SignInTickets.takeBack`, if the server itself then fails and the
    /// phone should be able to send the same note again.
    public let mark: SignInTickets.Mark
}

/// Checks the signed note Apple gives a phone, against the table in section 1
/// of `docs/superpowers/specs/2026-12-22-sign-in-design.md`.
///
/// `SignInRoutes` checks the request body; this starts from the note inside it.
///
/// A refusal is logged here. A good note is not: its one line needs the account
/// it belongs to, which only the route knows.
public struct AppleNoteCheck: Sendable {
    private static let maximumNoteBytes = 16 * 1024
    private static let algorithm = "RS256"
    private static let issuer = "https://appleid.apple.com"
    /// The bundle id of the app that asked Apple. The iPad's is the iPhone's.
    static func audience(of device: SignInDevice) -> String {
        device == .watch ? "uk.co.ollie.ironroad.watch" : "uk.co.ollie.ironroad"
    }
    /// The end of the year 9999. An `exp` past this is a mistake, such as
    /// milliseconds, and not a time.
    private static let latestExpiry: Int64 = 253_402_300_799

    private let serverAddress: String
    private let tickets: SignInTickets
    private let keys: ApplePublicKeys
    private let realClock: @Sendable () -> Date
    private let refusals: SignInRefusalLog

    /// - Parameters:
    ///   - serverAddress: This server's own address, exactly as the app has it
    ///     in `app/sources/Shared/ServerWorld.swift`.
    ///   - realClock: The real time, for the note's own expiry. The test server
    ///     moves its clock ahead on purpose, and only `tickets` may follow it.
    ///   - sleep: Waits for the end of a minute that had more refusals than the
    ///     log lists.
    public init(
        serverAddress: String,
        tickets: SignInTickets,
        keys: ApplePublicKeys,
        realClock: @escaping @Sendable () -> Date = Date.init,
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
        logger: Logger = Logger(label: "ironroad.sign-in")
    ) {
        self.serverAddress = serverAddress
        self.tickets = tickets
        self.keys = keys
        self.realClock = realClock
        refusals = SignInRefusalLog(logger: logger, now: realClock, sleep: sleep)
    }

    /// - Parameters:
    ///   - note: The note exactly as the phone sent it.
    ///   - ticket: The ticket that came with it.
    ///   - device: What the app says it runs on. The note has to agree.
    public func check(note: String, ticket: String, from device: SignInDevice = .iPhone) async throws(SignInFailure) -> AcceptedAppleNote {
        do {
            return try await accept(note: note, ticket: ticket, from: device)
        } catch {
            await refusals.record(error)
            throw error
        }
    }

    /// The table, in its order. The first row that fails is the one thrown.
    private func accept(
        note: String, ticket ticketText: String, from device: SignInDevice
    ) async throws(SignInFailure) -> AcceptedAppleNote {
        guard note.utf8.count <= Self.maximumNoteBytes else { throw .tooLarge }
        let parts = note.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3,
              let header = Base64URL.decode(parts[0]).flatMap({ Self.read(Header.self, from: $0) }),
              let payload = Base64URL.decode(parts[1]),
              let signature = Base64URL.decode(parts[2])
        else { throw .malformed }

        let ticket = try tickets.read(ticketText)

        guard header.algorithm == Self.algorithm else { throw .algorithm }

        guard let keyID = header.keyID else { throw .key }
        let key = try await keys.key(for: keyID)

        // RS256 is this padding with SHA-256, which the library uses for plain
        // data. It says "insecure" to steer new designs elsewhere; Apple gives
        // no choice.
        guard key.isValidSignature(
            .init(rawRepresentation: signature),
            for: Data("\(parts[0]).\(parts[1])".utf8),
            padding: .insecurePKCS1v1_5
        ) else { throw .signature }

        // Not read until now, when it is known to be Apple's.
        guard let claims = Self.read(Claims.self, from: payload) else { throw .claims }

        guard claims.issuer == Self.issuer else { throw .issuer }

        guard claims.audience == Self.audience(of: device) else { throw .audience }

        guard let expiry = claims.expiry, expiry <= Self.latestExpiry,
              Date(timeIntervalSince1970: TimeInterval(expiry)) > realClock()
        else { throw .expired }

        // `WebhookAuthenticator` is the server's constant-time comparison.
        let expected = Self.expectedNonce(address: serverAddress, nonce: ticket.nonce)
        guard WebhookAuthenticator(expectedHeader: expected).verify(header: claims.nonce) == .authenticated
        else { throw .nonce }

        guard let subject = AppleSubject(claims.subject) else { throw .person }

        return AcceptedAppleNote(subject: subject, mark: try await tickets.use(ticket))
    }

    /// The nonce the phone gives Apple. With the address in it, a note made for
    /// any other server is useless here.
    static func expectedNonce(address: String, nonce: String) -> String {
        IronroadCore.SHA256.hexDigest(Array("\(address)\n\(nonce)".utf8))
    }

    // MARK: - Reading the note

    /// The two fields that choose a key. A key or a link to one in the header is
    /// never looked at.
    private struct Header: Decodable {
        let algorithm: String?
        let keyID: String?

        private enum CodingKeys: String, CodingKey { case alg, kid }

        init(from decoder: any Decoder) throws {
            let fields = try decoder.container(keyedBy: CodingKeys.self)
            algorithm = try? fields.decode(String.self, forKey: .alg)
            keyID = try? fields.decode(String.self, forKey: .kid)
        }
    }

    /// Each field is read by itself, so a number where text belongs fails that
    /// field's own row of the table.
    private struct Claims: Decodable {
        let issuer: String?
        let audience: String?
        let expiry: Int64?
        let nonce: String?
        let subject: String?

        private enum CodingKeys: String, CodingKey { case iss, aud, exp, nonce, sub }

        init(from decoder: any Decoder) throws {
            let fields = try decoder.container(keyedBy: CodingKeys.self)
            issuer = try? fields.decode(String.self, forKey: .iss)
            audience = try? fields.decode(String.self, forKey: .aud)
            nonce = try? fields.decode(String.self, forKey: .nonce)
            subject = try? fields.decode(String.self, forKey: .sub)
            // Asked for an `Int64`, the decoder rounds a very small fraction
            // away. A `Decimal` keeps it.
            let whole = try? fields.decode(Int64.self, forKey: .exp)
            let exact = try? fields.decode(Decimal.self, forKey: .exp)
            expiry = whole.flatMap { Decimal($0) == exact ? $0 : nil }
        }
    }

    /// One JSON object with no name said twice, or nil. A name inside an object
    /// of its own counts too; nothing Apple puts in a note is nested.
    private static func read<Value: Decodable>(_ type: Value.Type, from data: Data) -> Value? {
        // `JSONDecoder` also reads UTF-16 and UTF-32, in which the scan would
        // see no names at all. Both always hold a zero byte, and JSON in UTF-8
        // never does.
        guard !data.contains(0) else { return nil }
        do {
            try validateJSONShape(data)
            return try JSONDecoder().decode(type, from: data)
        } catch {
            return nil
        }
    }
}

/// Writes one line for each sign-in that does not pass, up to 30 in a minute.
/// Anyone can send bad ones without end, so past that they are only counted.
/// When the minute is over, one line gives the count and says when the minute
/// began.
///
/// A sleep waits for that moment only when there is something to count. Nothing
/// waits for the sleep, so it cannot hold up a server that is stopping, which
/// then loses the count.
actor SignInRefusalLog {
    private static let linesPerMinute = 30
    private static let minute: TimeInterval = 60

    private let logger: Logger
    private let now: @Sendable () -> Date
    private let sleep: @Sendable (Duration) async throws -> Void
    private var minuteStartedAt: Date?
    private var refusalsThisMinute = 0
    private var minuteEnd: Task<Void, Never>?

    init(
        logger: Logger, now: @escaping @Sendable () -> Date,
        sleep: @escaping @Sendable (Duration) async throws -> Void
    ) {
        self.logger = logger
        self.now = now
        self.sleep = sleep
    }

    func record(_ failure: SignInFailure) {
        let now = now()
        // A clock that is put back ends the minute too.
        if let minuteStartedAt, !(0..<Self.minute).contains(now.timeIntervalSince(minuteStartedAt)) { endMinute() }
        let start = minuteStartedAt ?? now
        minuteStartedAt = start
        refusalsThisMinute += 1
        if refusalsThisMinute <= Self.linesPerMinute {
            logger.info("A sign-in did not pass", metadata: [
                "answer": .string(failure.answer.rawValue), "check": .string(failure.rawValue)
            ])
        } else if minuteEnd == nil {
            let rest = Self.minute - now.timeIntervalSince(start)
            minuteEnd = Task {
                try? await sleep(.seconds(rest))
                // Cancelled if a refusal from after the minute got here first.
                if !Task.isCancelled { endMinute() }
            }
        }
    }

    private func endMinute() {
        if let minuteStartedAt, refusalsThisMinute > Self.linesPerMinute {
            logger.info("More sign-ins did not pass than the log lists", metadata: [
                "leftOut": "\(refusalsThisMinute - Self.linesPerMinute)",
                "minuteFrom": .string(minuteStartedAt.ISO8601Format())
            ])
        }
        minuteEnd?.cancel()
        minuteEnd = nil
        minuteStartedAt = nil
        refusalsThisMinute = 0
    }
}
