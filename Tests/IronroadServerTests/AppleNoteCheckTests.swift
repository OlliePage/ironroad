import Crypto
import CryptoExtras
import Foundation
import Testing

@testable import IronroadServer

/// The check table in `docs/superpowers/specs/2026-12-22-sign-in-design.md`,
/// section 1.
@Suite("Apple's signed note")
struct AppleNoteCheckTests {
    private let desk = SignInDesk()

    @Test("A good note gives the person's Apple subject")
    func goodNote() async throws {
        let accepted = try await desk.check(desk.attempt())
        #expect(accepted.subject.value == SignInDesk.subject)
    }

    // MARK: - The table, row by row

    /// One thing wrong for each row, in the table's order.
    enum Fault: CaseIterable {
        case tooLarge, tooManyParts, anotherServersTicket, oldTicket, algorithm, unknownKey, wrongSigner
        case repeatedClaim, issuer, audience, expired, nonce, person, usedTicket

        var failure: SignInFailure {
            switch self {
            case .tooLarge: .tooLarge
            case .tooManyParts: .malformed
            case .anotherServersTicket: .ticketNotOurs
            case .oldTicket: .ticketExpired
            case .algorithm: .algorithm
            case .unknownKey: .key
            case .wrongSigner: .signature
            case .repeatedClaim: .claims
            case .issuer: .issuer
            case .audience: .audience
            case .expired: .expired
            case .nonce: .nonce
            case .person: .person
            case .usedTicket: .ticketUsed
            }
        }

        /// What the table says the phone is told.
        var answer: SignInFailure.Answer {
            switch self {
            case .anotherServersTicket, .oldTicket, .usedTicket: .ticketExpired
            default: .refused
            }
        }

        func apply(to attempt: inout SignInAttempt, at desk: SignInDesk) async throws {
            switch self {
            case .tooLarge: attempt.claims["padding"] = "\"\(String(repeating: "x", count: 16 * 1024))\""
            case .tooManyParts: attempt.ending = ".e30"
            case .anotherServersTicket:
                attempt.ticket = SignInTickets(now: { desk.ticketClock.now }).issue().ticket
            case .oldTicket: desk.ticketClock.advance(by: 10 * 60)
            case .algorithm: attempt.header["alg"] = #""none""#
            case .unknownKey: attempt.header["kid"] = #""TESTKEY999""#
            case .wrongSigner: attempt.signer = .impostor
            case .repeatedClaim: attempt.claims.repeatName("sub", value: #""somebody.else""#)
            case .issuer: attempt.claims["iss"] = #""https://appleid.apple.com/""#
            case .audience: attempt.claims["aud"] = #""uk.co.ollie.ironroad.watchkitapp""#
            case .expired: attempt.claims["exp"] = "\(Int(desk.realClock.now.timeIntervalSince1970))"
            case .nonce: attempt.claims["nonce"] = "\"\(SignInDesk.nonce(for: desk.address, "another"))\""
            case .person: attempt.claims["sub"] = #""""#
            case .usedTicket: try await desk.check(attempt)
            }
        }
    }

    @Test("Each row fails on its own, and the same note without that fault passes", arguments: Fault.allCases)
    func eachRow(fault: Fault) async throws {
        var broken = desk.attempt()
        let good = broken
        try await fault.apply(to: &broken, at: desk)
        let failure = await #expect(throws: SignInFailure.self) { try await desk.check(broken) }
        #expect(failure == fault.failure)
        #expect(failure?.answer == fault.answer)

        // The two that spend the ticket itself need a new one.
        try await desk.check([.oldTicket, .usedTicket].contains(fault) ? desk.attempt() : good)
    }

    @Test("When several rows fail, the first in the table is the one named", arguments: Fault.allCases)
    func order(fault: Fault) async throws {
        let fromHere = Fault.allCases.drop { $0 != fault }
        var attempt = desk.attempt()
        // Last row first: a ticket has to be used before anything is broken.
        for later in fromHere.reversed() { try await later.apply(to: &attempt, at: desk) }
        await #expect(throws: fault.failure) { try await desk.check(attempt) }
    }

    @Test("With no key set to be had, the answer is that Apple is unreachable, and the ticket still works later")
    func appleUnreachable() async throws {
        await desk.apple.goDown()
        let attempt = desk.attempt()
        let failure = await #expect(throws: SignInFailure.self) { try await desk.check(attempt) }
        #expect(failure == .appleUnreachable)
        #expect(failure?.answer == .appleUnreachable)

        await desk.apple.answer(keys: [StandInApple.shared.entry])
        desk.realClock.advance(by: 30)
        try await desk.check(attempt)
    }

    // MARK: - Passed on by another server

    /// A false server asks this one for a ticket, has a player's phone sign for
    /// it, and sends the note here with this server's own ticket.
    @Test("A note made for another server's address is refused, even with this server's own ticket", arguments: [
        "https://ironroad-dev.fly.dev", "https://ironroad.example.com",
        // The address is taken exactly as written.
        "https://ironroad.fly.dev/", "https://IRONROAD.fly.dev", "http://ironroad.fly.dev", ""
    ])
    func passedOn(address: String) async throws {
        await #expect(throws: SignInFailure.nonce) { try await desk.check(desk.attempt(address: address)) }
        try await desk.check(desk.attempt(address: "https://ironroad.fly.dev"))
    }

    @Test("Another player's ticket does not fit this note")
    func swappedTicket() async {
        var attempt = desk.attempt()
        attempt.ticket = desk.tickets.issue().ticket
        await #expect(throws: SignInFailure.nonce) { try await desk.check(attempt) }
    }

    /// Worked out with Python's hashlib. The app has to make the same text, so
    /// its tests can hold it to the same example.
    @Test("The nonce Apple signs is the address, a line feed and the ticket's nonce, hashed")
    func nonceExample() {
        #expect(AppleNoteCheck.expectedNonce(
            address: "https://ironroad.example.com", nonce: "AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8"
        ) == "39bf4b7de9bbe706bd5f89f44d222dee53a70588c9379770e17e6268901ad538")
    }

    // MARK: - The header

    @Test("Only RS256 is accepted, even from Apple's own key", arguments: [
        #""none""#, #""None""#, #""""#, #""rs256""#, #""RS256 ""#, #""RS384""#, #""PS256""#, #""HS256""#,
        #""ES256""#, #""E256""#, "256", "null", #"["RS256"]"#, nil
    ])
    func otherAlgorithms(alg: String?) async {
        var attempt = desk.attempt()
        attempt.header["alg"] = alg
        await #expect(throws: SignInFailure.algorithm) { try await desk.check(attempt) }
    }

    @Test("A note that says it is unsigned is refused")
    func unsigned() async {
        var attempt = desk.attempt()
        attempt.header["alg"] = #""none""#
        await #expect(throws: SignInFailure.algorithm) {
            try await desk.check(note: attempt.signedPart + ".", ticket: attempt.ticket)
        }
    }

    /// Everyone can read Apple's public key. A checker that let the note choose
    /// HS256 would take that key's bytes for a shared secret.
    @Test("A note signed with the public key as if it were a password is refused")
    func publicKeyAsPassword() async throws {
        let key = StandInApple.shared.privateKey.publicKey
        for password in [
            key.derRepresentation, Data(key.pemRepresentation.utf8), key.pkcs1DERRepresentation,
            Data(key.pkcs1PEMRepresentation.utf8), try key.getKeyPrimitives().modulus,
            Data(StandInApple.shared.entry.text.utf8)
        ] {
            for (alg, failure) in [("HS256", SignInFailure.algorithm), ("RS256", .signature)] {
                var attempt = desk.attempt()
                attempt.header["alg"] = "\"\(alg)\""
                let mac = HMAC<SHA256>.authenticationCode(
                    for: Data(attempt.signedPart.utf8), using: SymmetricKey(data: password)
                )
                await #expect(throws: failure) {
                    try await desk.check(note: "\(attempt.signedPart).\(Base64URL.encode(mac))", ticket: attempt.ticket)
                }
            }
        }
    }

    @Test("An elliptic curve note is refused")
    func ellipticCurve() async throws {
        var attempt = desk.attempt()
        attempt.header["alg"] = #""ES256""#
        let signature = try P256.Signing.PrivateKey().signature(for: Data(attempt.signedPart.utf8))
        await #expect(throws: SignInFailure.algorithm) {
            try await desk.check(
                note: "\(attempt.signedPart).\(Base64URL.encode(signature.rawRepresentation))", ticket: attempt.ticket
            )
        }
    }

    @Test("Apple's key with the other RSA padding is refused")
    func otherPadding() async {
        let attempt = desk.attempt()
        let signature = StandInApple.shared.sign(attempt.signedPart, padding: .PSS)
        await #expect(throws: SignInFailure.signature) {
            try await desk.check(note: "\(attempt.signedPart).\(Base64URL.encode(signature))", ticket: attempt.ticket)
        }
    }

    /// The key's name and a ticket are free to anyone, so this much of a note
    /// can come from a stranger.
    @Test("A signature that is missing or the wrong length is refused", arguments: [0, 1, 255, 257, 4_096])
    func signatureLength(bytes: Int) async {
        let attempt = desk.attempt()
        var signature = StandInApple.shared.sign(attempt.signedPart).prefix(bytes)
        signature.append(Data(count: bytes - signature.count))
        await #expect(throws: SignInFailure.signature) {
            try await desk.check(note: "\(attempt.signedPart).\(Base64URL.encode(signature))", ticket: attempt.ticket)
        }
    }

    @Test("A key inside the note, or a link to one, is never followed", arguments: [
        ("jwk", StandInApple.impostor.bareKey), ("jku", #""https://keys.example.com/keys""#),
        ("x5u", #""https://keys.example.com/chain.pem""#), ("x5c", #"["TUlJQg=="]"#)
    ])
    func keyInHeader(name: String, value: String) async throws {
        var attempt = desk.attempt()
        attempt.header[name] = value
        let fromApple = attempt
        attempt.signer = .impostor
        await #expect(throws: SignInFailure.signature) { try await desk.check(attempt) }

        // It is not read at all: on Apple's own note it changes nothing.
        try await desk.check(fromApple)
        #expect(await desk.apple.requests.map(\.url.absoluteString) == ["https://appleid.apple.com/auth/keys"])
    }

    @Test("A note that names no key is refused without asking Apple", arguments: ["1", "null", #"["TESTKEY001"]"#, nil])
    func noKeyName(kid: String?) async {
        var attempt = desk.attempt()
        attempt.header["kid"] = kid
        await #expect(throws: SignInFailure.key) { try await desk.check(attempt) }
        #expect(await desk.apple.requests.isEmpty)
    }

    /// Tickets are free, but a made-up one must not reach Apple.
    @Test("Without a good ticket and the right algorithm, Apple is never asked")
    func noFetchForNothing() async {
        for fault in [Fault.anotherServersTicket, .algorithm] {
            var attempt = desk.attempt()
            try? await fault.apply(to: &attempt, at: desk)
            await #expect(throws: fault.failure) { try await desk.check(attempt) }
        }
        #expect(await desk.apple.requests.isEmpty)
    }

    // MARK: - Strictness

    @Test("Three parts, each spelt one way", arguments: 0..<3, ["=", "\n", " ", "+"])
    func spelling(part: Int, extra: String) async throws {
        let attempt = desk.attempt()
        // Signed again with the odd spelling in place, so only the spelling is wrong.
        var parts = [attempt.header, attempt.claims].map { Base64URL.encode($0.text.utf8) }
        if part < 2 { parts[part] += extra }
        parts.append(Base64URL.encode(StandInApple.shared.sign(parts.joined(separator: "."))))
        if part == 2 { parts[part] += extra }
        await #expect(throws: SignInFailure.malformed) {
            try await desk.check(note: parts.joined(separator: "."), ticket: attempt.ticket)
        }
        try await desk.check(attempt)
    }

    /// 256 bytes leave four spare bits in the last character. Most readers
    /// ignore them, so one signature could be written sixteen ways.
    @Test("Spare bits at the end of the signature are not ignored")
    func spareBits() async throws {
        let attempt = desk.attempt()
        let last = try #require(attempt.note.last)
        let next = try #require(["A": "B", "Q": "R", "g": "h", "w": "x"][last])
        await #expect(throws: SignInFailure.malformed) {
            try await desk.check(note: attempt.note.dropLast() + next, ticket: attempt.ticket)
        }
        try await desk.check(attempt)
    }

    @Test("Too few parts, too many, or nothing at all", arguments: [
        "", ".", "..", "...", "e30", "e30.e30", "e30.e30.", "e30.e30.e30.e30.e30", "é.é.é"
    ])
    func shapes(note: String) async {
        let failure = await #expect(throws: SignInFailure.self) {
            try await desk.check(note: note, ticket: desk.attempt().ticket)
        }
        // `{}` is a readable header that names no algorithm.
        #expect(failure == (note == "e30.e30." ? .algorithm : .malformed))
    }

    @Test("16 KB is read and one byte more is not")
    func size() async {
        let ticket = desk.attempt().ticket
        let limit = String(repeating: "x", count: 16 * 1024)
        await #expect(throws: SignInFailure.malformed) { try await desk.check(note: limit, ticket: ticket) }
        await #expect(throws: SignInFailure.tooLarge) { try await desk.check(note: limit + "x", ticket: ticket) }
    }

    @Test("A header that is not one plain JSON object is refused", arguments: [
        #"{"alg":"RS256","kid":"TESTKEY001","alg":"none"}"#, #"{"alg":"RS256","kid":"TESTKEY001","\u0061lg":"none"}"#,
        #"{"alg":"RS256","kid":"TESTKEY001"}{}"#, #"{"alg":"RS256","kid":"TESTKEY001""#,
        #"[{"alg":"RS256","kid":"TESTKEY001"}]"#, #""RS256""#, "null", "",
        #"{"alg":"RS256","kid":"TESTKEY001","deep":[[[[[[[[[[1]]]]]]]]]]}"#
    ])
    func headerJSON(text: String) async {
        await #expect(throws: SignInFailure.malformed) { try await desk.check(header: Data(text.utf8)) }
    }

    /// Foundation reads UTF-16 too, where a scan of bytes finds no names to
    /// compare.
    @Test("A name said twice in another text encoding is still caught", arguments: [
        String.Encoding.utf16LittleEndian, .utf16BigEndian, .utf32LittleEndian
    ])
    func otherEncodings(encoding: String.Encoding) async throws {
        let twice = #"{"alg":"RS256","kid":"TESTKEY001","alg":"none"}"#
        let bytes = try #require(twice.data(using: encoding))
        await #expect(throws: SignInFailure.malformed) { try await desk.check(header: bytes) }
    }

    @Test("Claims Apple signed but that say a name twice are refused", arguments: ["sub", "nonce", "email"])
    func repeatedClaims(name: String) async {
        var attempt = desk.attempt()
        attempt.claims.repeatName(name, value: attempt.claims[name] ?? "null")
        await #expect(throws: SignInFailure.claims) { try await desk.check(attempt) }
    }

    // MARK: - The claims

    @Test("Text must be text: a number, a list or nothing fails that row", arguments: [
        ("iss", SignInFailure.issuer), ("aud", .audience), ("nonce", .nonce), ("sub", .person)
    ])
    func wrongTypes(name: String, failure: SignInFailure) async throws {
        let good = desk.attempt()
        let right = try #require(good.claims[name])
        for value in ["1", "true", "null", "{}", "[\(right)]", nil] {
            var attempt = good
            attempt.claims[name] = value
            await #expect(throws: failure, "\(value ?? "left out")") { try await desk.check(attempt) }
        }
        try await desk.check(good)
    }

    @Test("Close is not enough", arguments: [
        ("iss", #""http://appleid.apple.com""#, SignInFailure.issuer), ("iss", #""appleid.apple.com""#, .issuer),
        ("iss", #""https://APPLEID.apple.com""#, .issuer), ("iss", #""""#, .issuer),
        ("aud", #""UK.CO.OLLIE.IRONROAD""#, .audience), ("aud", #""uk.co.ollie.ironroad ""#, .audience),
        ("aud", #""""#, .audience)
    ])
    func nearMisses(name: String, value: String, failure: SignInFailure) async {
        var attempt = desk.attempt()
        attempt.claims[name] = value
        await #expect(throws: failure) { try await desk.check(attempt) }
    }

    @Test("An expiry must be a whole number, later than now and not absurd", arguments: [
        "-1", "0", "-1797930600", "1797930600.5", "1797930600.00000001", #""1797930600""#, "true", "null",
        "[1797930600]", "9223372036854775807", "99999999999999999999", "1e400",
        // A thousand times too big: milliseconds.
        "1797930600000", "253402300800", nil
    ])
    func expiry(exp: String?) async {
        var attempt = desk.attempt()
        attempt.claims["exp"] = exp
        await #expect(throws: SignInFailure.expired) { try await desk.check(attempt) }
    }

    @Test("A note is good until the second it expires")
    func expiryBoundary() async throws {
        let attempt = desk.attempt()
        desk.realClock.advance(by: 599)
        try await desk.check(attempt)

        let late = desk.attempt()
        desk.realClock.advance(by: 600)
        await #expect(throws: SignInFailure.expired) { try await desk.check(late) }
    }

    /// The test server moves its clock ahead on purpose. Apple does not.
    @Test("The note's expiry goes by the real clock and the ticket's by its own")
    func twoClocks() async throws {
        desk.ticketClock.advance(by: 400 * 24 * 60 * 60)
        try await desk.check(desk.attempt())

        let attempt = desk.attempt()
        desk.realClock.advance(by: 3_600)
        await #expect(throws: SignInFailure.expired) { try await desk.check(attempt) }
    }

    @Test("The nonce must be the hash, in lower-case hex, whatever the note says about supporting one")
    func nonces() async throws {
        let issued = desk.tickets.issue()
        let hash = SignInDesk.nonce(for: desk.address, issued.nonce)
        var attempt = desk.attempt()
        attempt.ticket = issued.ticket
        for wrong in [issued.nonce, hash.uppercased(), String(hash.dropLast()), hash + "0", ""] {
            attempt.claims["nonce"] = "\"\(wrong)\""
            await #expect(throws: SignInFailure.nonce, "\(wrong)") { try await desk.check(attempt) }
        }
        attempt.claims["nonce"] = nil
        for supported in ["true", "false", nil] {
            attempt.claims["nonce_supported"] = supported
            await #expect(throws: SignInFailure.nonce) { try await desk.check(attempt) }
        }
        attempt.claims["nonce"] = "\"\(hash)\""
        try await desk.check(attempt)
    }

    @Test("A subject is 1 to 255 printable ASCII characters")
    func subjects() async throws {
        for wrong in ["", String(repeating: "a", count: 256), "a\\n", "a\\u0000", "a\\u007f", "é", "a\u{200B}"] {
            var attempt = desk.attempt()
            attempt.claims["sub"] = "\"\(wrong)\""
            await #expect(throws: SignInFailure.person, "\(wrong)") { try await desk.check(attempt) }
        }
        for right in ["a", String(repeating: "~", count: 255), "a b"] {
            var attempt = desk.attempt()
            attempt.claims["sub"] = "\"\(right)\""
            #expect(try await desk.check(attempt).subject.value == right)
        }
    }

    @Test("What Apple says about the email address, the phone and the time of issue is not read", arguments: [
        "email", "email_verified", "is_private_email", "real_user_status", "iat"
    ])
    func unreadClaims(name: String) async throws {
        for value in ["{}", "-1", #""x""#, nil] {
            var attempt = desk.attempt()
            attempt.claims[name] = value
            try await desk.check(attempt)
        }
    }

    // MARK: - Once only

    @Test("Of several copies sent at the same moment, one gets in")
    func race() async throws {
        for _ in 0..<10 {
            let attempt = desk.attempt()
            let note = attempt.note
            let failures = await withTaskGroup { group in
                for _ in 0..<8 {
                    group.addTask { () -> SignInFailure? in
                        do throws(SignInFailure) {
                            try await desk.check(note: note, ticket: attempt.ticket)
                            return nil
                        } catch {
                            return error
                        }
                    }
                }
                return await group.reduce(into: [SignInFailure?]()) { $0.append($1) }
            }
            #expect(failures.count { $0 == nil } == 1)
            #expect(failures.count { $0 == .ticketUsed } == 7)
        }
    }

    @Test("When the server itself then fails, the same note can be sent again")
    func takeBack() async throws {
        let attempt = desk.attempt()
        let accepted = try await desk.check(attempt)
        await desk.tickets.takeBack(accepted.mark)
        try await desk.check(attempt)
        await #expect(throws: SignInFailure.ticketUsed) { try await desk.check(attempt) }
    }

    @Test("A note that is refused does not use its ticket up")
    func refusalLeavesTheTicket() async throws {
        let good = desk.attempt()
        for fault in [Fault.algorithm, .unknownKey, .wrongSigner, .issuer, .audience, .expired, .nonce, .person] {
            var attempt = good
            try await fault.apply(to: &attempt, at: desk)
            await #expect(throws: fault.failure) { try await desk.check(attempt) }
        }
        #expect(await desk.tickets.rememberedCount == 0)
        try await desk.check(good)
    }

    // MARK: - The log

    /// Everything about one attempt that must never be written down.
    private func secrets(of attempt: SignInAttempt) throws -> [String] {
        let entry = StandInApple.shared.entry
        let claims = ["nonce", "sub", "email"].compactMap { attempt.claims[$0] }
        let key = [entry["n"], entry["kid"], attempt.header["kid"]].compactMap(\.self)
        let ticket = attempt.ticket.split(separator: ".").map(String.init)
        try #require(ticket.count == 3)
        return ([attempt.note, attempt.ticket, ticket[0], ticket[2], StandInApple.shared.privateKey.publicKey.pemRepresentation]
            + attempt.note.split(separator: ".").map(String.init) + claims + key)
            .map { $0.trimmingCharacters(in: ["\""]) }.filter { !$0.isEmpty }
    }

    @Test("A refusal is one line that names the check and gives nothing else away", arguments: Fault.allCases)
    func refusalInTheLog(fault: Fault) async throws {
        var attempt = desk.attempt()
        try await fault.apply(to: &attempt, at: desk)
        let secrets = try secrets(of: attempt)
        let before = desk.log.lines.count
        await #expect(throws: fault.failure) { try await desk.check(attempt) }

        let lines = desk.log.lines.dropFirst(before)
        #expect(lines.count == 1)
        #expect(lines.first?.contains("\"check\": \(fault.failure)") == true)
        #expect(lines.first?.contains("\"answer\": \(fault.answer)") == true)
        for secret in secrets { #expect(!desk.log.lines.joined().contains(secret), "\(secret)") }
    }

    /// The one line for a good note belongs to the route, which alone knows
    /// whose account it is. So nothing is written here, and the accepted value
    /// is safe in a log if one is ever careless with it.
    @Test("A good note writes nothing, and what comes out of it does not print the person")
    func goodNoteInTheLog() async throws {
        let attempt = desk.attempt()
        let accepted = try await desk.check(attempt)
        #expect(desk.log.lines.isEmpty)

        let texts = printings(of: accepted) + printings(of: accepted.subject)
        for text in texts { desk.log.logger.info("Signed in", metadata: ["note": .string(text)]) }
        #expect(desk.log.lines.count == texts.count)
        for secret in try secrets(of: attempt) { #expect(!desk.log.lines.joined().contains(secret), "\(secret)") }
    }

    @Test("When Apple cannot be reached the log says why, with no key in it")
    func unreachableInTheLog() async throws {
        let entry = StandInApple(keyID: "TESTKEY003", bits: 2040).entry
        for (body, reason) in [(StandInApple.list([entry]), "no usable key"), (StandInApple.list([entry]), "status 500")] {
            await desk.apple.answer(body, status: reason == "status 500" ? 500 : 200)
            await #expect(throws: SignInFailure.appleUnreachable) { try await desk.check(desk.attempt()) }
            let written = desk.log.lines.joined()
            #expect(written.contains(reason))
            #expect(!written.contains("TESTKEY003"))
            #expect(!written.contains(try #require(entry["n"]).trimmingCharacters(in: ["\""])))
            desk.realClock.advance(by: 30)
        }
    }

    private func refuse(_ times: Int) async {
        for _ in 0..<times { _ = try? await desk.check(note: "x", ticket: "x") }
    }

    @Test("Refusals stop at 30 lines a minute, and the count of the rest is written when that minute ends")
    func refusalLimit() async throws {
        await refuse(30)
        #expect(desk.log.lines.count == 30)
        desk.realClock.advance(by: 40)
        await refuse(13)
        #expect(desk.log.lines.count == 30)
        // One sleep, for what is left of the minute, and none for the first 30.
        #expect(await soon { desk.realClock.sleeps == [.seconds(20)] })

        // Nobody else has to come for the count to be written.
        desk.realClock.advance(by: 20)
        #expect(await soon { desk.log.lines.count == 31 })
        let count = try #require(desk.log.lines.last)
        #expect(count.contains("\"leftOut\": 13"))
        #expect(count.contains("\"minuteFrom\": 2026-12-22T09:00:00Z"))

        // A quiet minute has nothing to count and nothing to wait for.
        await refuse(1)
        desk.realClock.advance(by: 60)
        await refuse(1)
        #expect(desk.log.lines.count == 33)
        #expect(desk.realClock.sleeps.count == 1)
    }

    @Test("In a long flood every minute has its own count")
    func flood() async {
        for minute in 1...5 {
            await refuse(100)
            #expect(await soon { desk.realClock.sleeps.count == minute })
            desk.realClock.advance(by: 60)
        }
        #expect(await soon { desk.log.lines.count == 5 * 31 })
        let counts = desk.log.lines.filter { $0.contains("\"leftOut\": 70") }
        #expect(counts.count == 5)
        for (minute, count) in counts.enumerated() { #expect(count.contains("2026-12-22T09:0\(minute):00Z")) }
    }

    /// The minute can end while a refusal is on its way, so the two have to
    /// agree on who writes the count.
    @Test("A refusal from after the minute writes the count if it gets there first, and it is written once")
    func refusalBeforeTheSleepEnds() async {
        let clock = SignInClock(), sleepClock = SignInClock(), log = SignInLog()
        let refusals = SignInRefusalLog(
            logger: log.logger, now: { clock.now },
            // A task of its own, so this sleep runs to its end even when cancelled.
            sleep: { duration in try await Task { try await sleepClock.sleep(for: duration) }.value }
        )
        for _ in 0..<42 { await refusals.record(.malformed) }
        #expect(await soon { sleepClock.sleeps.count == 1 })
        clock.advance(by: 60)
        await refusals.record(.malformed)
        #expect(log.lines.count == 32)
        #expect(log.lines.dropFirst(30).first?.contains("\"leftOut\": 12") == true)

        // The sleep ends now. It must not count again, or cut the new minute short.
        sleepClock.advance(by: 60)
        #expect(await soon { sleepClock.sleeping == 0 })
        for _ in 0..<2_000 { await Task.yield() }
        for _ in 0..<42 { await refusals.record(.malformed) }
        #expect(log.lines.count == 61)

        // The new minute has a sleep of its own, which brings its count.
        #expect(await soon { sleepClock.sleeps.count == 2 })
        sleepClock.advance(by: 60)
        #expect(await soon { log.lines.count == 62 })
        #expect(log.lines.last?.contains("\"leftOut\": 13") == true)
    }
}

extension SignInDesk {
    /// A note Apple signed over these exact header bytes.
    fileprivate func check(header: Data) async throws(SignInFailure) {
        let attempt = attempt()
        let signedPart = "\(Base64URL.encode(header)).\(Base64URL.encode(attempt.claims.text.utf8))"
        let signature = Base64URL.encode(StandInApple.shared.sign(signedPart))
        try await check(note: "\(signedPart).\(signature)", ticket: attempt.ticket)
    }
}
