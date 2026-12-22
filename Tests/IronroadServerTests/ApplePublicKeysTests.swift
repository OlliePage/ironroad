import CryptoExtras
import Foundation
import Testing

@testable import IronroadServer

@Suite("Apple's public keys")
struct ApplePublicKeysTests {
    private let clock = SignInClock()
    private let log = SignInLog()
    private let apple = AppleWire(keys: [StandInApple.shared.entry])
    private let keys: ApplePublicKeys

    private static let known = StandInApple.shared.keyID
    /// The next key Apple might bring in, before this server has seen it.
    private static let new = StandInApple(keyID: "TESTKEY002")
    private static let day: TimeInterval = 24 * 60 * 60

    init() {
        keys = ApplePublicKeys(
            transport: { [apple] in try await apple.perform($0) },
            realClock: { [clock] in clock.now },
            sleep: { [clock] in try await clock.sleep(for: $0) },
            logger: log.logger
        )
    }

    private var fetches: Int { get async { await apple.requests.count } }

    @Test("It asks Apple's one address, with every limit in the request")
    func request() async throws {
        #expect(await keys.isReady())
        #expect(await apple.requests == [.init(
            url: try #require(URL(string: "https://appleid.apple.com/auth/keys")),
            followsRedirects: false, timeLimit: .seconds(5), maximumBodyBytes: 65_536
        )])
        let key = try await keys.key(for: Self.known)
        #expect(key.derRepresentation == StandInApple.shared.privateKey.publicKey.derRepresentation)
    }

    // MARK: - What counts as a key set

    /// Each is Apple's own entry with one thing wrong.
    private static let unusable: [(String, JSONFields)] = {
        func changed(_ name: String, _ value: String?) -> JSONFields {
            var entry = StandInApple.shared.entry
            entry[name] = value
            return entry
        }
        return [
            ("under 2,048 bits", StandInApple(keyID: known, bits: 2040).entry),
            ("an elliptic curve key", [
                "kty": #""EC""#, "kid": "\"\(known)\"", "use": #""sig""#, "crv": #""P-256""#,
                "x": #""MKBCTNIcKUSDii11ySs3526iDZ8AiTo7Tu6KPAqv7D4""#,
                "y": #""4Etl6SRW2YiLUrN5vfvVHuhp7x8PxltmWWlbbM4IFyM""#
            ]),
            ("another kind, in RSA's shape", changed("kty", #""EC""#)),
            ("for encryption", changed("use", #""enc""#)),
            ("no use", changed("use", nil)),
            ("no name", changed("kid", nil)),
            ("a number for a name", changed("kid", "1")),
            ("no modulus", changed("n", nil)),
            ("a padded exponent", changed("e", #""AQAB==""#)),
            ("an exponent of 1", changed("e", #""AQ""#)),
            ("nothing in it", [:])
        ]
    }()

    @Test("A key it must not use is not used, alone or beside a good one", arguments: unusable)
    func unusableKeys(what: String, entry: JSONFields) async throws {
        await apple.answer(keys: [entry])
        #expect(await keys.isReady() == false)

        // The good one after it is still kept, and only that one.
        clock.advance(by: 30)
        await apple.answer(keys: [entry, Self.new.entry])
        _ = try await keys.key(for: Self.new.keyID)
        await #expect(throws: SignInFailure.key) { try await keys.key(for: Self.known) }
    }

    @Test("Two entries under one name do no harm")
    func repeatedName() async throws {
        await apple.answer(keys: [StandInApple.shared.entry, StandInApple.impostor.entry])
        let key = try await keys.key(for: Self.known)
        #expect(key.derRepresentation == StandInApple.shared.privateKey.publicKey.derRepresentation)
    }

    private static let good = StandInApple.list([StandInApple.shared.entry])

    @Test("An empty or unreadable answer counts as Apple being unreachable", arguments: [
        (#"{"keys":[]}"#, 200), (#"{"keys":{}}"#, 200), ("{}", 200), ("", 200), ("<html></html>", 200),
        (good, 500), (good, 302), (good, 204), (good + String(repeating: " ", count: 65_536), 200)
    ])
    func unreadable(body: String, status: Int) async {
        await apple.answer(body, status: status)
        #expect(await keys.isReady() == false)
        await #expect(throws: SignInFailure.appleUnreachable) { try await keys.key(for: Self.known) }
    }

    @Test("A set is not replaced by one with nothing usable in it")
    func keepsTheGoodSet() async throws {
        _ = try await keys.key(for: Self.known)
        clock.advance(by: Self.day)
        await apple.answer(#"{"keys":[]}"#)
        _ = try await keys.key(for: Self.known)
        #expect(await fetches == 2)
    }

    @Test("A new set replaces the old one whole")
    func replaces() async throws {
        _ = try await keys.key(for: Self.known)
        clock.advance(by: Self.day)
        await apple.answer(keys: [Self.new.entry])
        _ = try await keys.key(for: Self.new.keyID)
        await #expect(throws: SignInFailure.self) { try await keys.key(for: Self.known) }
    }

    // MARK: - When it asks

    @Test("It asks again after a day, not before")
    func daily() async {
        #expect(await keys.isReady())
        clock.advance(by: Self.day - 1)
        #expect(await keys.isReady())
        #expect(await fetches == 1)
        clock.advance(by: 1)
        #expect(await keys.isReady())
        #expect(await fetches == 2)
    }

    @Test("Many callers at once cost one fetch, and all get its answer")
    func oneFetchAtATime() async throws {
        await apple.hold()
        let first = Task { await keys.isReady() }
        #expect(await soon { await fetches == 1 })
        let others = (0..<20).map { _ in Task { try await keys.key(for: Self.known) } }
        // Time for any of them that would start a fetch of its own to do so.
        for _ in 0..<2_000 { await Task.yield() }

        // The caller who set it off gives up. That must not end it for the rest.
        first.cancel()
        await apple.release()
        for caller in others { _ = try await caller.value }
        #expect(await fetches == 1)
    }

    @Test("After a failure it rests for 30 seconds")
    func rest() async {
        await apple.goDown()
        #expect(await keys.isReady() == false)
        await apple.answer(Self.good)
        clock.advance(by: 29)
        #expect(await keys.isReady() == false)
        #expect(await fetches == 1)
        clock.advance(by: 1)
        #expect(await keys.isReady())
        #expect(await fetches == 2)
    }

    // MARK: - Apple down

    @Test("With Apple down, a set from today is used without asking")
    func downWithAFreshSet() async throws {
        _ = try await keys.key(for: Self.known)
        await apple.goDown()
        clock.advance(by: Self.day - 1)
        _ = try await keys.key(for: Self.known)
        #expect(await fetches == 1)
    }

    @Test("With Apple down, an old set is used for seven days and then not at all")
    func downWithAnOldSet() async throws {
        _ = try await keys.key(for: Self.known)
        await apple.goDown()
        clock.advance(by: 7 * Self.day - 1)
        _ = try await keys.key(for: Self.known)
        #expect(await keys.isReady())
        clock.advance(by: 1)
        #expect(await keys.isReady() == false)
        await #expect(throws: SignInFailure.appleUnreachable) { try await keys.key(for: Self.known) }

        // It comes back by itself once Apple does.
        clock.advance(by: 30)
        await apple.answer(Self.good)
        _ = try await keys.key(for: Self.known)
    }

    @Test("With Apple down and no set, the answer is to try later")
    func downWithNoSet() async {
        await apple.goDown()
        await #expect(throws: SignInFailure.appleUnreachable) { try await keys.key(for: Self.known) }
    }

    // MARK: - Apple slow

    /// The answer counts as here only when all of it is. How far it had got by
    /// the limit makes no difference.
    @Test("Apple taking longer than five seconds is a failure, and a key already held is given then", arguments: [true, false])
    func tooSlow(stopsWhenTold: Bool) async throws {
        let keys = ApplePublicKeys(
            transport: { [apple] request in
                if stopsWhenTold { return try await apple.perform(request) }
                // A task of its own is not cancelled with the one that waits for it.
                return try await Task { try await apple.perform(request) }.value
            },
            realClock: { [clock] in clock.now },
            sleep: { [clock] in try await clock.sleep(for: $0) },
            logger: log.logger
        )
        _ = try await keys.key(for: Self.known)
        clock.advance(by: Self.day)
        await apple.hold()
        let caller = Task { try await keys.key(for: Self.known) }
        #expect(await soon { clock.sleeps == [.seconds(5), .seconds(5)] })
        clock.advance(by: 5)
        _ = try await caller.value
        // The call is told to stop. One that takes no notice is not waited for.
        if stopsWhenTold {
            #expect(await soon { await apple.underWay == 0 })
        } else {
            #expect(await apple.underWay == 1)
        }
        #expect(log.lines.count == 1)
        #expect(log.lines.last?.contains("too slow") == true)

        // It rests as after any failure, and then asks again, even with the old
        // call still going.
        clock.advance(by: 29)
        #expect(await keys.isReady())
        #expect(await fetches == 2)
        clock.advance(by: 1)
        let next = Task { try await keys.key(for: Self.new.keyID) }
        #expect(await soon { await fetches == 3 })
        await apple.answer(keys: [Self.new.entry])
        await apple.release()
        _ = try await next.value
    }

    @Test("Once Apple has answered, nothing goes on counting the five seconds")
    func limitIsPutAway() async {
        #expect(await keys.isReady())
        #expect(await soon { clock.sleeps.count == 1 && clock.sleeping == 0 })
        #expect(log.lines.isEmpty)
    }

    /// A server that starts with its clock far ahead, then has it put right.
    @Test("A clock put back does not hold a set or a rest in place")
    func clockPutBack() async {
        #expect(await keys.isReady())
        clock.advance(by: -Self.day * 365)
        await apple.goDown()
        #expect(await keys.isReady() == false)
        #expect(await fetches == 2)
        clock.advance(by: -60)
        await apple.answer(Self.good)
        #expect(await keys.isReady())
    }

    // MARK: - A name it has not seen

    @Test("A key Apple has just brought in is fetched and used")
    func newKey() async throws {
        #expect(await keys.isReady())
        await apple.answer(keys: [StandInApple.shared.entry, Self.new.entry])
        _ = try await keys.key(for: Self.new.keyID)
        #expect(await fetches == 2)
    }

    @Test("An unknown name is asked about once in five minutes, and until then the answer is to try later")
    func unknownName() async throws {
        #expect(await keys.isReady())
        // Apple is asked, and does not have it: refused.
        await #expect(throws: SignInFailure.key) { try await keys.key(for: "TESTKEY999") }
        #expect(await fetches == 2)

        // Not allowed to ask again yet, so it cannot say no.
        clock.advance(by: 299)
        await #expect(throws: SignInFailure.appleUnreachable) { try await keys.key(for: "TESTKEY998") }
        // A key it does hold is not held up by that.
        _ = try await keys.key(for: Self.known)
        #expect(await fetches == 2)

        clock.advance(by: 1)
        await #expect(throws: SignInFailure.key) { try await keys.key(for: "TESTKEY998") }
        #expect(await fetches == 3)
    }

    @Test("An unknown name while Apple is down is not refused, and spends the five minutes")
    func unknownNameWithAppleDown() async throws {
        #expect(await keys.isReady())
        await apple.goDown()
        await #expect(throws: SignInFailure.appleUnreachable) { try await keys.key(for: Self.new.keyID) }
        await apple.answer(keys: [StandInApple.shared.entry, Self.new.entry])
        clock.advance(by: 299)
        await #expect(throws: SignInFailure.appleUnreachable) { try await keys.key(for: Self.new.keyID) }
        #expect(await fetches == 2)
        clock.advance(by: 1)
        _ = try await keys.key(for: Self.new.keyID)
    }

    @Test("Unknown names that arrive together share one question, and a known one does not wait")
    func sharedQuestion() async throws {
        #expect(await keys.isReady())
        await apple.hold()
        let first = Task { try await keys.key(for: "TESTKEY998") }
        #expect(await soon { await fetches == 2 })

        let before = clock.timesRead
        let second = Task { try await keys.key(for: "TESTKEY999") }
        #expect(await soon { clock.timesRead > before })
        _ = try await keys.key(for: Self.known)

        await apple.release()
        for caller in [first, second] { await #expect(throws: SignInFailure.key) { try await caller.value } }
        #expect(await fetches == 2)
    }

    /// Resting after a failure, the question is never put to Apple, so it must
    /// not count as the one allowed in five minutes.
    @Test("A rest does not spend the five minutes")
    func restDoesNotSpendTheQuestion() async throws {
        #expect(await keys.isReady())
        await apple.goDown()
        clock.advance(by: Self.day)
        // The day's refresh fails, so the question about this name has to wait.
        await #expect(throws: SignInFailure.appleUnreachable) { try await keys.key(for: Self.new.keyID) }
        #expect(await fetches == 2)

        // Apple comes back, at first without the new key and then with it.
        clock.advance(by: 30)
        await apple.answer(Self.good)
        #expect(await keys.isReady())
        await apple.answer(keys: [StandInApple.shared.entry, Self.new.entry])
        _ = try await keys.key(for: Self.new.keyID)
        #expect(await fetches == 4)
    }

    @Test("A set fetched for the same question settles it, without asking twice")
    func firstFetchSettlesIt() async {
        await #expect(throws: SignInFailure.key) { try await keys.key(for: "TESTKEY999") }
        #expect(await fetches == 1)
    }
}
