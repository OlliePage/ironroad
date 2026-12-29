import Foundation
import IronroadCore
import Logging
import Testing

@testable import IronroadServer

/// A phone reads 401 as "signed out" and 503 as "try later", so a wrong answer
/// here signs a player out.
@Suite("Whose key it is")
struct ServerCallersTests {
    private static let friend = try! UserID("friend")
    private static let sharedKeys: [(scope: AppAuthenticator.Scope, key: String)] = [
        (.read, "read-key-8f2b41c07e9d4a6583ba1e7c9d05f3a2"),
        (.appWrite, "write-key-4f9c61a3e28d47b6a05e2c7d91f84b30"),
        (.notificationWrite, "notify-key-5a7d82c4f19e46b308d7c2a91e64f8b3")
    ]
    private static let day: TimeInterval = 24 * 60 * 60

    private let clock = SignInClock()
    private let log = SignInLog()
    private let shelf = KeyShelf()
    private let watches = WatchShelf()

    private func callers(
        _ mode: SignInMode, sharedKeys: Bool = true, appWriteKey: String? = sharedKeys[1].key,
        runner: any BackgroundRunner = ImmediateBackgroundRunner()
    ) -> ServerCallers {
        let authenticator = AppAuthenticator(readAPIKey: Self.sharedKeys[0].key, appWriteAPIKey: appWriteKey,
            notificationWriteAPIKey: Self.sharedKeys[2].key)
        return ServerCallers(shared: sharedKeys ? SharedKeyCallers(authenticator: authenticator) : nil, signIn: mode,
            store: shelf, watchKeys: watches, runner: runner, now: { [clock] in clock.now }, logger: log.logger)
    }

    /// Asks with a player's own key, which cannot print itself if a test fails.
    private func ask(
        _ callers: ServerCallers, _ key: PersonalKey, _ scope: AppAuthenticator.Scope = .read, _ cost: RequestCost = .ordinary
    ) async -> CallerCheck {
        await callers.identify(scope: scope, cost: cost, header: key.text)
    }

    /// Asks with a Watch's own key, on a route that is open to it unless `cost`
    /// is nil.
    private func ask(
        _ callers: ServerCallers, _ key: WatchKey, _ scope: AppAuthenticator.Scope = .appWrite, _ cost: WatchCost? = .ordinary
    ) async -> CallerCheck {
        await callers.identify(scope: scope, cost: .ordinary, watch: cost, header: key.text)
    }

    private func isInTheLog(_ key: PersonalKey) -> Bool { isInTheLog(key.text) }
    private func isInTheLog(_ key: String) -> Bool {
        let fingerprint = PersonalKey.fingerprint(of: key)
        let hidden = [String(key.dropFirst(5)), fingerprint.map { String(format: "%02x", $0) }.joined(),
                      fingerprint.base64EncodedString(), Base64URL.encode(fingerprint)]
        return log.lines.contains { line in hidden.contains(where: line.contains) }
    }

    // MARK: A player's own key

    @Test("Each of a player's keys opens its own scope and no other, and names the player and the sign-in")
    func ownScopeOnly() async {
        let keys = shelf.signIn("first", for: Self.friend, at: clock.now)
        let callers = callers(.friends)
        for (scope, key) in keys.byScope {
            for asked in [AppAuthenticator.Scope.read, .appWrite, .notificationWrite, .contentPublish, .operator] {
                let check = await ask(callers, key, asked)
                #expect(check == (asked == scope ? .caller(Caller(user: Self.friend, signInID: "first")) : .mismatch))
            }
        }
    }

    @Test("Who a key works for depends on how sign-in is set, and a key the server knows is never called wrong", arguments: [
        (SignInMode.off, CallerCheck.unavailable, CallerCheck.unavailable, CallerCheck.unavailable),
        (.owner, .caller(Caller(user: .owner, signInID: "ollie")), .unavailable, .mismatch),
        (.friends, .caller(Caller(user: .owner, signInID: "ollie")), .caller(Caller(user: friend, signInID: "sam")), .mismatch),
        (.closed, .caller(Caller(user: .owner, signInID: "ollie")), .caller(Caller(user: friend, signInID: "sam")), .mismatch)
    ])
    func modes(mode: SignInMode, owner: CallerCheck, friend: CallerCheck, unknown: CallerCheck) async {
        let owners = shelf.signIn("ollie", for: .owner, at: clock.now)
        let friends = shelf.signIn("sam", for: Self.friend, at: clock.now)
        let callers = callers(mode)
        #expect(await ask(callers, owners.read) == owner)
        #expect(await ask(callers, friends.read) == friend)
        #expect(await ask(callers, PersonalKey()) == unknown)
        // Switched off, sign-in must not depend on the database at all.
        #expect(shelf.lookups == (mode == .off ? 0 : 3))
    }

    @Test("When keys cannot be looked up a player is told to try later, and the log says why without the key")
    func databaseFault() async {
        let keys = shelf.signIn("first", for: .owner, at: clock.now)
        shelf.fails = true
        let check = await ask(callers(.owner), keys.read)
        #expect(check == .unavailable)
        #expect(log.lines.count == 1)
        #expect(log.lines.first?.contains("disk I/O error") == true)
        #expect(!isInTheLog(keys.read))
    }

    @Test("A server with nowhere to keep keys says try later")
    func noStore() async {
        let callers = ServerCallers(shared: nil, signIn: .friends, store: nil, runner: ImmediateBackgroundRunner(),
            now: { [clock] in clock.now }, logger: log.logger)
        #expect(await ask(callers, PersonalKey()) == .unavailable)
    }

    // MARK: The shared keys

    @Test("The shared keys open the owner's record however sign-in is set", arguments: SignInMode.allCases)
    func sharedKeys(mode: SignInMode) async {
        let callers = callers(mode)
        for (scope, key) in Self.sharedKeys {
            for (_, asked) in Self.sharedKeys {
                let check = await callers.identify(scope: scope, cost: .ordinary, header: asked)
                #expect(check == (asked == key ? .caller(Caller(user: .owner, signInID: nil)) : .mismatch))
            }
            #expect(await callers.identify(scope: scope, cost: .ordinary, header: nil) == .missing)
        }
        #expect(shelf.lookups == 0)
    }

    @Test("With the shared keys off, only a player's own key opens anything")
    func sharedKeysOff() async {
        let keys = shelf.signIn("first", for: .owner, at: clock.now)
        let callers = callers(.owner, sharedKeys: false)
        for (scope, key) in Self.sharedKeys {
            #expect(await callers.identify(scope: scope, cost: .ordinary, header: key) == .mismatch)
            #expect(await callers.identify(scope: scope, cost: .ordinary, header: nil) == .missing)
        }
        #expect(await ask(callers, keys.appWrite, .appWrite) == .caller(Caller(user: .owner, signInID: "first")))
        #expect(shelf.sharedKeyUses.isEmpty)
    }

    // MARK: How often

    @Test("A player's phone and Watch share one limit, and nobody else's requests count towards it")
    func limit() async {
        let keys = shelf.signIn("first", for: Self.friend, at: clock.now)
        let owners = shelf.signIn("ollie", for: .owner, at: clock.now)
        let callers = callers(.friends)
        // The Watch holds the read key, and the notification key it is sent.
        for _ in 0..<150 {
            _ = await ask(callers, keys.appWrite, .appWrite)
            _ = await ask(callers, keys.read)
            // Not this player's, or not anyone's.
            _ = await ask(callers, owners.read)
            _ = await ask(callers, keys.read, .appWrite)
            _ = await callers.identify(scope: .read, cost: .ordinary, header: Self.sharedKeys[0].key)
        }
        #expect(await ask(callers, keys.notificationWrite, .notificationWrite) == .tooMany)
        #expect(await ask(callers, owners.read) == .caller(Caller(user: .owner, signInID: "ollie")))
        clock.advance(by: 60)
        #expect(await ask(callers, keys.read) == .caller(Caller(user: Self.friend, signInID: "first")))
    }

    @Test("Replays have a lower limit, and the shared keys have none")
    func replayLimit() async {
        let keys = shelf.signIn("first", for: .owner, at: clock.now)
        let callers = callers(.owner)
        for _ in 0..<30 { _ = await ask(callers, keys.appWrite, .appWrite, .replay) }
        #expect(await ask(callers, keys.appWrite, .appWrite, .replay) == .tooMany)
        #expect(await ask(callers, keys.appWrite, .appWrite) == .caller(Caller(user: .owner, signInID: "first")))
        var letIn = 0
        for _ in 0..<400 {
            if case .caller = await callers.identify(scope: .appWrite, cost: .replay, header: Self.sharedKeys[1].key) { letIn += 1 }
        }
        #expect(letIn == 400)
    }

    // MARK: When a key was last used

    @Test("A use is written down once the last one written is more than a day old")
    func lastUse() async {
        let keys = shelf.signIn("first", for: .owner, at: clock.now)
        let callers = callers(.owner)
        _ = await ask(callers, keys.read)
        clock.advance(by: Self.day)
        _ = await ask(callers, keys.read)
        #expect(shelf.uses.isEmpty)
        clock.advance(by: 1)
        for _ in 0..<20 { _ = await ask(callers, keys.read) }
        #expect(shelf.uses == [Use(signIn: "first", at: clock.now)])
        clock.advance(by: Self.day + 1)
        _ = await ask(callers, keys.read)
        #expect(shelf.uses.count == 2)
    }

    /// Otherwise a phone nobody opens would seem to have been used until the
    /// real date caught up.
    @Test("A last use from a clock that was fast is put right at the next request")
    func lastUseInTheFuture() async {
        let keys = shelf.signIn("first", for: .owner, at: clock.now.addingTimeInterval(90 * Self.day))
        _ = await ask(callers(.owner), keys.read)
        #expect(shelf.uses == [Use(signIn: "first", at: clock.now)])
    }

    /// The store knows when it last wrote one down, and leaves the rest.
    @Test("The store is told that a shared key worked, whichever it was, once an hour at most")
    func sharedKeyUse() async {
        let callers = callers(.off)
        for (scope, key) in Self.sharedKeys + Self.sharedKeys { _ = await callers.identify(scope: scope, cost: .ordinary, header: key) }
        #expect(shelf.sharedKeyUses == [clock.now])
        clock.advance(by: 60 * 60)
        _ = await callers.identify(scope: .appWrite, cost: .ordinary, header: Self.sharedKeys[1].key)
        #expect(shelf.sharedKeyUses.count == 2)
        // A key that opened nothing did not work.
        clock.advance(by: 60 * 60)
        _ = await callers.identify(scope: .appWrite, cost: .ordinary, header: Self.sharedKeys[0].key)
        #expect(shelf.sharedKeyUses.count == 2)
    }

    @Test("A use that cannot be written down stops nobody, and is tried again after an hour, not at every request",
          arguments: [true, false])
    func useNotWritten(isShared: Bool) async {
        let keys = shelf.signIn("first", for: .owner, at: clock.now)
        let callers = callers(.owner)
        clock.advance(by: 2 * Self.day)
        shelf.forgetsUses = true
        func use() async -> Bool {
            if isShared { return await callers.identify(scope: .read, cost: .ordinary, header: Self.sharedKeys[0].key)
                == .caller(Caller(user: .owner, signInID: nil)) }
            return await ask(callers, keys.read) == .caller(Caller(user: .owner, signInID: "first"))
        }
        for _ in 0..<20 { #expect(await use()) }
        #expect(log.lines.count == 1)
        clock.advance(by: 60 * 60)
        for _ in 0..<20 { #expect(await use()) }
        #expect(log.lines.count == 2)
        #expect(log.lines.allSatisfy { $0.contains("disk I/O error") })
        #expect(!isInTheLog(keys.read))

        shelf.forgetsUses = false
        clock.advance(by: 60 * 60)
        #expect(await use())
        #expect((isShared ? shelf.sharedKeyUses : shelf.uses.map(\.at)) == [clock.now])
        #expect(log.lines.count == 2)
    }

    /// The daily pass and every award hold the one write slot, and a read must
    /// not queue behind them.
    @Test("The answer does not wait for the use to be written down", arguments: [true, false])
    func answersFirst(isShared: Bool) async {
        let keys = shelf.signIn("first", for: .owner, at: clock.now)
        clock.advance(by: 2 * Self.day)
        let runner = HeldRunner()
        let callers = callers(.owner, runner: runner)
        let header = isShared ? Self.sharedKeys[0].key : keys.read.text
        let isLetIn = await callers.identify(scope: .read, cost: .ordinary, header: header) != .unavailable
        #expect(isLetIn)
        #expect(shelf.uses.isEmpty && shelf.sharedKeyUses.isEmpty)
        await runner.release()
        #expect((isShared ? shelf.sharedKeyUses : shelf.uses.map(\.at)) == [clock.now])
    }
}

/// A Watch's own key opens a short list of routes, and is never stronger than
/// the key that asked for it.
extension ServerCallersTests {
    private static let ownersWatch = CallerCheck.caller(Caller(user: .owner, signInID: nil, isWatch: true))
    private static let madeByTheSharedKey = sharedKeys[1].key

    @Test("A Watch key that a shared key made works while that is the shared key, however sign-in is set",
          arguments: SignInMode.allCases)
    func watchBySharedKey(mode: SignInMode) async {
        let key = watches.make(for: .owner, madeBy: Self.madeByTheSharedKey)
        #expect(await ask(callers(mode), key) == Self.ownersWatch)
        #expect(await ask(callers(mode, appWriteKey: "write-key-0c7f3e91b5d248a6903ec71f5ab8d264"), key) == .mismatch)
        #expect(await ask(callers(mode, appWriteKey: nil), key) == .mismatch)
        #expect(await ask(callers(mode, sharedKeys: false), key) == .mismatch)
        // Its own list opens it, and never the kind of key that made it.
        let other = watches.make(for: .owner, madeBy: Self.sharedKeys[0].key)
        #expect(await ask(callers(mode), other) == .mismatch)
    }

    /// Off is for good as far as such a key goes: the player is back on a setup
    /// code, and the iPhone has to be asked for one that goes with that.
    @Test("A Watch key that a sign-in made follows how sign-in is set, whatever becomes of the shared keys", arguments: [
        (SignInMode.off, CallerCheck.mismatch, CallerCheck.mismatch),
        (.owner, .caller(Caller(user: .owner, signInID: "ollie", isWatch: true)), .unavailable),
        (.friends, .caller(Caller(user: .owner, signInID: "ollie", isWatch: true)), .caller(Caller(user: friend, signInID: "sam", isWatch: true))),
        (.closed, .caller(Caller(user: .owner, signInID: "ollie", isWatch: true)), .caller(Caller(user: friend, signInID: "sam", isWatch: true)))
    ])
    func watchBySignIn(mode: SignInMode, owner: CallerCheck, friend: CallerCheck) async {
        let owners = watches.make(for: .owner, signIn: "ollie", madeBy: "irk1_ollie")
        let friends = watches.make(for: Self.friend, signIn: "sam", madeBy: "irk1_sam")
        for callers in [callers(mode), callers(mode, sharedKeys: false), callers(mode, appWriteKey: nil)] {
            #expect(await ask(callers, owners) == owner)
            #expect(await ask(callers, friends) == friend)
            #expect(await ask(callers, WatchKey()) == .mismatch)
        }
    }

    @Test("A good Watch key is told that a route is shut to it, and one that is no good is only told that",
          arguments: [AppAuthenticator.Scope.read, .appWrite, .notificationWrite, .contentPublish, .operator])
    func watchOnAShutRoute(scope: AppAuthenticator.Scope) async {
        let shared = watches.make(for: .owner, madeBy: Self.madeByTheSharedKey)
        let signedIn = watches.make(for: .owner, signIn: "ollie", madeBy: "irk1_ollie")
        let friends = watches.make(for: Self.friend, signIn: "sam", madeBy: "irk1_sam")
        let callers = callers(.owner)
        #expect(await ask(callers, shared, scope, nil) == .notAllowed)
        #expect(await ask(callers, signedIn, scope, nil) == .notAllowed)
        #expect(await ask(callers, friends, scope, nil) == .unavailable)
        #expect(await ask(callers, WatchKey(), scope, nil) == .mismatch)
        #expect(await ask(self.callers(.off), signedIn, scope, nil) == .mismatch)
        #expect(await ask(self.callers(.owner, sharedKeys: false), shared, scope, nil) == .mismatch)
    }

    @Test("Each kind of key is looked for in one place, and the others are the same on a route a Watch may use")
    func oneKindOneLookUp() async {
        let keys = shelf.signIn("first", for: .owner, at: clock.now)
        let watch = watches.make(for: .owner, madeBy: Self.madeByTheSharedKey)
        let callers = callers(.owner)
        _ = await ask(callers, watch)
        _ = await ask(callers, WatchKey())
        #expect(watches.lookups == 2 && shelf.lookups == 0)

        func open(_ header: String?) async -> CallerCheck {
            await callers.identify(scope: .appWrite, cost: .ordinary, watch: .ordinary, header: header)
        }
        #expect(await open(keys.appWrite.text) == .caller(Caller(user: .owner, signInID: "first")))
        #expect(await open(keys.read.text) == .mismatch)
        #expect(await open(Self.sharedKeys[1].key) == .caller(Caller(user: .owner, signInID: nil)))
        #expect(await open(Self.sharedKeys[0].key) == .mismatch)
        #expect(await open(nil) == .missing)
        #expect(watches.lookups == 2 && shelf.lookups == 2)
        // A key the server was never given is its own fault, on these routes too.
        let unset = self.callers(.owner, appWriteKey: nil)
        #expect(await unset.identify(scope: .appWrite, cost: .ordinary, watch: .ordinary, header: Self.sharedKeys[1].key) == .unavailable)
    }

    @Test("Switched off, or with nowhere to keep keys, every Watch is told to try later")
    func watchKeysOff() async {
        let callers = ServerCallers(shared: nil, signIn: .friends, store: shelf, watchKeys: nil, runner: ImmediateBackgroundRunner(),
            now: { [clock] in clock.now }, logger: log.logger)
        #expect(await ask(callers, WatchKey()) == .unavailable)
        #expect(await ask(callers, WatchKey(), .appWrite, nil) == .unavailable)
        #expect(shelf.lookups == 0)
    }

    @Test("When Watch keys cannot be looked up a Watch is told to try later, and the log says why without the key")
    func watchDatabaseFault() async {
        let key = watches.make(for: .owner, madeBy: Self.madeByTheSharedKey)
        watches.fails = true
        #expect(await ask(callers(.owner), key) == .unavailable)
        #expect(log.lines.count == 1)
        #expect(log.lines.first?.contains("disk I/O error") == true)
        #expect(!isInTheLog(key.text))
    }

    @Test("A Watch has its own limit, and at it the iPhone goes on, with a shared key or the player's own")
    func watchLimit() async {
        let keys = shelf.signIn("first", for: .owner, at: clock.now)
        let watch = watches.make(for: .owner, madeBy: Self.madeByTheSharedKey)
        let friends = watches.make(for: Self.friend, signIn: "sam", madeBy: "irk1_sam")
        let callers = callers(.friends)
        for _ in 0..<60 {
            #expect(await ask(callers, watch) == Self.ownersWatch)
            // Refused for another reason, so counted for nothing.
            _ = await ask(callers, watch, .appWrite, nil)
            _ = await ask(callers, WatchKey())
        }
        #expect(await ask(callers, watch) == .tooMany)
        for _ in 0..<100 {
            #expect(await callers.identify(scope: .appWrite, cost: .replay, header: Self.sharedKeys[1].key)
                == .caller(Caller(user: .owner, signInID: nil)))
        }
        #expect(await ask(callers, keys.appWrite, .appWrite) == .caller(Caller(user: .owner, signInID: "first")))
        #expect(await ask(callers, friends) == .caller(Caller(user: Self.friend, signInID: "sam", isWatch: true)))
        clock.advance(by: 60)
        #expect(await ask(callers, watch) == Self.ownersWatch)
    }

    @Test("What a Watch does counts towards the player's own limit")
    func watchCountsForThePlayer() async {
        let keys = shelf.signIn("first", for: .owner, at: clock.now)
        let watch = watches.make(for: .owner, signIn: "first", madeBy: "irk1_first")
        let callers = callers(.owner)
        for _ in 0..<10 { _ = await ask(callers, watch, .appWrite, .replay) }
        #expect(await ask(callers, watch, .appWrite, .replay) == .tooMany)
        for _ in 0..<20 { _ = await ask(callers, keys.appWrite, .appWrite, .replay) }
        #expect(await ask(callers, keys.appWrite, .appWrite, .replay) == .tooMany)
    }

    @Test("A Watch key's last use is written down the first time and then once a day, and only when it opened something")
    func watchLastUse() async {
        let watch = watches.make(for: .owner, madeBy: Self.madeByTheSharedKey)
        let callers = callers(.owner)
        _ = await ask(callers, watch, .appWrite, nil)
        #expect(watches.uses.isEmpty)
        let first = clock.now
        for _ in 0..<20 { _ = await ask(callers, watch) }
        #expect(watches.uses == [first])
        clock.advance(by: Self.day)
        _ = await ask(callers, watch)
        #expect(watches.uses == [first])
        clock.advance(by: 1)
        for _ in 0..<20 { _ = await ask(callers, watch) }
        #expect(watches.uses == [first, clock.now])
        // It is not the shared key that worked.
        #expect(shelf.sharedKeyUses.isEmpty && shelf.uses.isEmpty)
    }

    @Test("A Watch is answered without waiting for that, and whether or not it works")
    func watchUseNotWritten() async {
        let watch = watches.make(for: .owner, madeBy: Self.madeByTheSharedKey)
        let runner = HeldRunner()
        #expect(await ask(callers(.owner, runner: runner), watch) == Self.ownersWatch)
        #expect(watches.uses.isEmpty)
        await runner.release()
        #expect(watches.uses == [clock.now])

        clock.advance(by: 2 * Self.day)
        watches.forgetsUses = true
        let callers = callers(.owner)
        for _ in 0..<20 { #expect(await ask(callers, watch) == Self.ownersWatch) }
        #expect(log.lines.count == 1)
        #expect(log.lines.first?.contains("disk I/O error") == true)
        #expect(!isInTheLog(watch.text))
    }
}

private struct Use: Equatable {
    let signIn: String
    let at: Date
}

/// Keeps work until it is let go.
private actor HeldRunner: BackgroundRunner {
    private var held: [@Sendable () async -> Void] = []
    func run(_ operation: @escaping @Sendable () async -> Void) { held.append(operation) }
    func release() async {
        for operation in held { await operation() }
    }
}

/// As much of the database as this needs: which key opens what, and what it
/// has been asked to do.
private final class KeyShelf: SignInStore, @unchecked Sendable {
    private struct Fault: Error, CustomStringConvertible { let description = "disk I/O error" }

    private let lock = NSLock()
    private var keys: [(fingerprint: Data, scope: AppAuthenticator.Scope, signIn: String)] = []
    private var signIns: [String: OpenSignIn] = [:]
    private var state = (lookups: 0, uses: [Use](), sharedKeyUses: [Date](), fails: false, forgetsUses: false)

    var lookups: Int { lock.withLock { state.lookups } }
    var uses: [Use] { lock.withLock { state.uses } }
    var sharedKeyUses: [Date] { lock.withLock { state.sharedKeyUses } }
    var fails: Bool { get { lock.withLock { state.fails } } set { lock.withLock { state.fails = newValue } } }
    var forgetsUses: Bool { get { lock.withLock { state.forgetsUses } } set { lock.withLock { state.forgetsUses = newValue } } }

    func signIn(_ id: String, for user: UserID, at date: Date) -> SignInKeys {
        let made = SignInKeys()
        lock.withLock {
            signIns[id] = OpenSignIn(id: id, user: user, lastUsedAt: date)
            keys += made.byScope.map { (PersonalKey.fingerprint(of: $0.key.text), $0.scope, id) }
        }
        return made
    }

    func signIn(fingerprint: Data, scope: AppAuthenticator.Scope, at date: Date) async throws -> OpenSignIn? {
        try lock.withLock {
            state.lookups += 1
            if state.fails { throw Fault() }
            return keys.first { $0.fingerprint == fingerprint && $0.scope == scope }.flatMap { signIns[$0.signIn] }
        }
    }

    func signIn(with subject: AppleSubject, on device: SignInDevice, through door: SignInDoor, at date: Date) async throws -> SignInOutcome { throw Fault() }
    func endWatch(_ signInID: String, for user: UserID, because reason: SignInEnd, at date: Date) async throws -> Bool { throw Fault() }
    func players() async throws -> [UserID] { throw Fault() }
    func end(_ signInID: String?, for user: UserID, because reason: SignInEnd, at date: Date) async throws -> Bool { throw Fault() }

    func noteUse(of signIn: OpenSignIn, at date: Date) async throws {
        try lock.withLock {
            if state.forgetsUses { throw Fault() }
            state.uses.append(Use(signIn: signIn.id, at: date))
            signIns[signIn.id] = OpenSignIn(id: signIn.id, user: signIn.user, lastUsedAt: date)
        }
    }

    func noteSharedKeyUse(for user: UserID, at date: Date) async throws {
        try lock.withLock {
            if state.forgetsUses { throw Fault() }
            state.sharedKeyUses.append(date)
        }
    }

    func upkeep(at date: Date) async throws -> AccountUpkeep { AccountUpkeep(signInsEnded: 0, requestsForgotten: 0) }
}

/// The same for Watches' keys.
private final class WatchShelf: WatchKeyStore, @unchecked Sendable {
    private struct Fault: Error, CustomStringConvertible { let description = "disk I/O error" }

    private let lock = NSLock()
    private var keys: [Data: OpenWatchKey] = [:]
    private var state = (lookups: 0, uses: [Date](), fails: false, forgetsUses: false)

    var lookups: Int { lock.withLock { state.lookups } }
    var uses: [Date] { lock.withLock { state.uses } }
    var fails: Bool { get { lock.withLock { state.fails } } set { lock.withLock { state.fails = newValue } } }
    var forgetsUses: Bool { get { lock.withLock { state.forgetsUses } } set { lock.withLock { state.forgetsUses = newValue } } }

    func make(for user: UserID, signIn: String? = nil, madeBy header: String) -> WatchKey {
        let made = WatchKey()
        lock.withLock {
            keys[WatchKey.fingerprint(of: made.text)] = OpenWatchKey(
                user: user, signInID: signIn, madeBy: PersonalKey.fingerprint(of: header), lastUsedAt: nil)
        }
        return made
    }

    func watchKey(fingerprint: Data, at date: Date) async throws -> OpenWatchKey? {
        try lock.withLock {
            state.lookups += 1
            if state.fails { throw Fault() }
            return keys[fingerprint]
        }
    }

    func noteWatchKeyUse(for user: UserID, at date: Date) async throws {
        try lock.withLock {
            if state.forgetsUses { throw Fault() }
            state.uses.append(date)
            keys = keys.mapValues { key in
                key.user == user ? OpenWatchKey(user: user, signInID: key.signInID, madeBy: key.madeBy, lastUsedAt: date) : key
            }
        }
    }

    func makeWatchKey(for caller: Caller, madeBy: Data, at date: Date) async throws -> WatchKey? { throw Fault() }
    func endWatchKey(for user: UserID, at date: Date) async throws { throw Fault() }
}
