import Crypto
import CryptoExtras
import Foundation
import Logging

@testable import IronroadServer

/// Stands in for Apple: a key pair made here, its public half in the shape
/// Apple publishes, and notes signed with the private half. Nothing in these
/// tests goes near the real Apple.
struct StandInApple: Sendable {
    /// Shared, because an RSA key takes a noticeable moment to make.
    static let shared = StandInApple(keyID: "TESTKEY001")
    /// Signs under Apple's key name with a key that is not Apple's.
    static let impostor = StandInApple(keyID: "TESTKEY001")

    let keyID: String
    let privateKey: _RSA.Signing.PrivateKey

    init(keyID: String, bits: Int = 2048) {
        self.keyID = keyID
        // "Unsafe" is the library's word for anything under 2,048 bits, which
        // the tests need one of.
        privateKey = try! _RSA.Signing.PrivateKey(unsafeKeySize: .init(bitCount: bits))
    }

    /// The public half as one entry of Apple's list.
    var entry: JSONFields {
        let numbers = try! privateKey.publicKey.getKeyPrimitives()
        return [
            "kty": #""RSA""#, "kid": "\"\(keyID)\"", "use": #""sig""#, "alg": #""RS256""#,
            "n": "\"\(Base64URL.encode(numbers.modulus))\"",
            "e": "\"\(Base64URL.encode(numbers.publicExponent))\""
        ]
    }

    /// Only the numbers, as a note would carry a key of its own.
    var bareKey: String {
        var fields = entry
        for name in ["kid", "use", "alg"] { fields[name] = nil }
        return fields.text
    }

    static func list(_ entries: [JSONFields]) -> String {
        #"{"keys":[\#(entries.map(\.text).joined(separator: ","))]}"#
    }

    func sign(_ text: String, padding: _RSA.Signing.Padding = .insecurePKCS1v1_5) -> Data {
        try! privateKey.signature(for: Data(text.utf8), padding: padding).rawRepresentation
    }
}

/// A JSON object written out field by field, so a test can give a value any
/// spelling, leave one out, or say a name twice.
struct JSONFields: Sendable, ExpressibleByDictionaryLiteral {
    private var fields: [(name: String, value: String)]

    init(dictionaryLiteral elements: (String, String)...) {
        fields = elements.map { (name: $0.0, value: $0.1) }
    }

    /// The value as JSON. Setting nil takes the field out.
    subscript(name: String) -> String? {
        get { fields.first { $0.name == name }?.value }
        set {
            let index = fields.firstIndex { $0.name == name }
            switch (index, newValue) {
            case (let index?, let value?): fields[index].value = value
            case (let index?, nil): fields.remove(at: index)
            case (nil, let value?): fields.append((name, value))
            case (nil, nil): break
            }
        }
    }

    mutating func repeatName(_ name: String, value: String) { fields.append((name, value)) }

    var text: String { "{" + fields.map { "\"\($0.name)\":\($0.value)" }.joined(separator: ",") + "}" }
}

/// One attempt to sign in, good until a test changes something in it.
struct SignInAttempt: Sendable {
    var ticket: String
    var header: JSONFields
    var claims: JSONFields
    var signer = StandInApple.shared
    /// Added after the signature, for a note with too many parts.
    var ending = ""

    var signedPart: String { "\(Base64URL.encode(header.text.utf8)).\(Base64URL.encode(claims.text.utf8))" }
    var note: String { "\(signedPart).\(Base64URL.encode(signer.sign(signedPart)))\(ending)" }
}

/// Apple's end of the one call the server makes: what it answers, and what it
/// was asked.
actor AppleWire {
    struct Unreachable: Error {}

    private(set) var requests: [ApplePublicKeys.Request] = []
    /// Calls that have not ended.
    private(set) var underWay = 0
    private var answer: Result<ApplePublicKeys.Response, any Error>
    private var isHeld = false

    init(keys: [JSONFields]) {
        answer = .success(.init(status: 200, body: Data(StandInApple.list(keys).utf8)))
    }

    func answer(_ body: String, status: Int = 200) {
        answer = .success(.init(status: status, body: Data(body.utf8)))
    }

    func answer(keys: [JSONFields]) { answer(StandInApple.list(keys)) }

    func goDown() { answer = .failure(Unreachable()) }

    /// Leaves every request unanswered until `release`.
    func hold() { isHeld = true }
    func release() { isHeld = false }

    /// A held request gives up by itself in the end, so that a mistake fails a
    /// test and does not leave it waiting for good.
    func perform(_ request: ApplePublicKeys.Request) async throws -> ApplePublicKeys.Response {
        requests.append(request)
        underWay += 1
        defer { underWay -= 1 }
        var goes = 0
        while isHeld {
            // About twenty seconds, and more on a busy machine: see `soon`.
            guard goes < 20_000 else { throw Unreachable() }
            goes += 1
            try await Task.sleep(for: .milliseconds(1))
        }
        try Task.checkCancellation()
        return try answer.get()
    }
}

/// A clock that moves only when a test moves it.
final class SignInClock: @unchecked Sendable {
    private let lock = NSLock()
    /// 9:00 on 22 December 2026, in UTC.
    private var date = Date(timeIntervalSince1970: 1_797_930_000)
    private var reads = 0
    private var asked: [Duration] = []
    private var unfinished = 0

    var now: Date { lock.withLock { reads += 1; return date } }
    /// Goes up when something looks at the clock, which is how a test can tell
    /// that a caller has arrived.
    var timesRead: Int { lock.withLock { reads } }
    func advance(by seconds: TimeInterval) { lock.withLock { date += seconds } }

    /// Every sleep anything has asked for, and how many have yet to end.
    var sleeps: [Duration] { lock.withLock { asked } }
    var sleeping: Int { lock.withLock { unfinished } }

    /// Ends when a test has moved the clock on far enough, or when cancelled. One
    /// that no test ends gives up by itself, as a held request does.
    func sleep(for duration: Duration) async throws {
        let end = lock.withLock { () -> Date in
            asked.append(duration)
            unfinished += 1
            return date + duration / .seconds(1)
        }
        defer { lock.withLock { unfinished -= 1 } }
        for _ in 0..<20_000 {
            if lock.withLock({ date >= end }) { return }
            try await Task.sleep(for: .milliseconds(1))
        }
    }
}

/// Waits for something another task is about to do. It gives up in the end, so
/// that a mistake fails a test and does not leave it waiting.
///
/// Ten seconds are not enough for that by themselves. With the whole suite
/// running, one `yield` can take longer. But every other task gets a turn in it,
/// so after 10,000 of them whatever was going to happen has happened.
func soon(_ condition: () async -> Bool) async -> Bool {
    let deadline = ContinuousClock.now + .seconds(10)
    var goes = 0
    while goes < 10_000 || ContinuousClock.now < deadline {
        if await condition() { return true }
        goes += 1
        await Task.yield()
    }
    return false
}

/// Every way a careless line might print a value.
func printings(of value: some Any) -> [String] {
    var dumped = ""
    dump(value, to: &dumped)
    return ["\(value)", String(describing: value), String(reflecting: value), dumped]
}

/// Keeps every line written to its logger, whatever the level.
final class SignInLog: @unchecked Sendable {
    private let lock = NSLock()
    private var written: [String] = []

    var lines: [String] { lock.withLock { written } }
    var logger: Logger { Logger(label: "test.sign-in") { _ in Handler(log: self) } }

    private struct Handler: LogHandler {
        let log: SignInLog
        var metadata: Logger.Metadata = [:]
        var logLevel: Logger.Level = .trace

        subscript(metadataKey key: String) -> Logger.Metadata.Value? {
            get { metadata[key] }
            set { metadata[key] = newValue }
        }

        func log(event: LogEvent) {
            let error = event.error.map { " \($0)" } ?? ""
            let line = "\(event.level) \(event.message) \(metadata) \(event.metadata ?? [:])\(error)"
            log.lock.withLock { log.written.append(line) }
        }
    }
}

/// One server's sign-in checks, with everything outside them in reach.
struct SignInDesk: Sendable {
    let address: String
    let ticketClock = SignInClock()
    let realClock = SignInClock()
    let log = SignInLog()
    let apple = AppleWire(keys: [StandInApple.shared.entry])
    let tickets: SignInTickets
    let keys: ApplePublicKeys
    let noteCheck: AppleNoteCheck

    init(address: String = "https://ironroad.fly.dev") {
        self.address = address
        tickets = SignInTickets(now: { [ticketClock] in ticketClock.now })
        keys = ApplePublicKeys(
            transport: { [apple] in try await apple.perform($0) },
            realClock: { [realClock] in realClock.now },
            sleep: { [realClock] in try await realClock.sleep(for: $0) },
            logger: log.logger
        )
        noteCheck = AppleNoteCheck(
            serverAddress: address, tickets: tickets, keys: keys,
            realClock: { [realClock] in realClock.now },
            sleep: { [realClock] in try await realClock.sleep(for: $0) },
            logger: log.logger
        )
    }

    /// A new ticket from this server and a good note to go with it, asked for
    /// by a phone that thinks it is talking to `address`.
    func attempt(address: String? = nil, subject: String = Self.subject) -> SignInAttempt {
        let issued = tickets.issue()
        return attempt(ticket: issued.ticket, nonce: issued.nonce, address: address, subject: subject)
    }

    /// A good note to go with a ticket that has been handed out.
    func attempt(ticket: String, nonce: String, address: String? = nil, subject: String = Self.subject) -> SignInAttempt {
        let now = Int(realClock.now.timeIntervalSince1970)
        return SignInAttempt(
            ticket: ticket,
            header: ["kid": "\"\(StandInApple.shared.keyID)\"", "alg": #""RS256""#],
            claims: [
                "iss": #""https://appleid.apple.com""#,
                "aud": #""uk.co.ollie.ironroad""#,
                "exp": "\(now + 600)",
                "iat": "\(now)",
                "sub": "\"\(subject)\"",
                "nonce": "\"\(Self.nonce(for: address ?? self.address, nonce))\"",
                "nonce_supported": "true",
                "email": "\"\(Self.email)\"",
                "email_verified": "true",
                "real_user_status": "2"
            ]
        )
    }

    static let subject = "001234.9f8e7d6c5b4a39281706f5e4d3c2b1a0.0917"
    static let email = "traveller@privaterelay.appleid.com"

    /// What the phone gives Apple, worked out here with the other library so
    /// that a mistake in the server's own sum shows.
    static func nonce(for address: String, _ nonce: String) -> String {
        SHA256.hash(data: Data("\(address)\n\(nonce)".utf8))
            .map { String(format: "%02x", $0) }.joined()
    }

    @discardableResult
    func check(_ attempt: SignInAttempt) async throws(SignInFailure) -> AcceptedAppleNote {
        try await check(note: attempt.note, ticket: attempt.ticket)
    }

    @discardableResult
    func check(note: String, ticket: String) async throws(SignInFailure) -> AcceptedAppleNote {
        try await noteCheck.check(note: note, ticket: ticket)
    }
}
