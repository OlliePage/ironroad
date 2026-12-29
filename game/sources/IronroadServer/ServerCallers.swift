import Foundation
import IronroadCore
import Logging

/// `IRONROAD_SIGN_IN`: whose own keys work
/// (`docs/superpowers/specs/2026-12-22-sign-in-design.md`, section 4).
public enum SignInMode: String, Sendable, CaseIterable {
    /// Nobody's. The shared keys are the only way in.
    case off
    /// Only the owner's.
    case owner
    /// Everyone's who has been let in.
    case friends
    /// Everyone's, and signing in makes the account of whoever has none (Ollie,
    /// 29 December 2026: "it creates the account, and that's it").
    case open
    /// Who may come in by signing in with Apple. Nil while nobody can.
    var door: SignInDoor? {
        switch self {
        case .off, .closed: nil
        case .owner: .ownerOnly
        case .friends: .whoeverIsLetIn
        case .open: .anybody
        }
    }

    /// Everyone's who already has one, while nobody can sign in. For a fault in
    /// the routes a stranger can reach.
    case closed
}

/// Decides who a request is from: a player by their own key, their Watch by its
/// own, or the owner by one of the shared keys while those are on.
///
/// How a key begins says which kind it is, and so the one place to look for it.
struct ServerCallers: CallerIdentifying {
    /// Nil when the shared keys are off.
    private let shared: SharedKeyCallers?
    private let signIn: SignInMode
    private let store: (any SignInStore)?
    /// Nil when Watch keys are switched off.
    private let watchKeys: (any WatchKeyStore)?
    private let limiter: PlayerRequestLimiter
    private let uses: KeyUses
    private let now: @Sendable () -> Date
    private let logger: Logger

    init(
        shared: SharedKeyCallers?, signIn: SignInMode, store: (any SignInStore)?,
        watchKeys: (any WatchKeyStore)? = nil, runner: any BackgroundRunner,
        now: @escaping @Sendable () -> Date, logger: Logger
    ) {
        self.shared = shared
        self.signIn = signIn
        self.store = store
        self.watchKeys = watchKeys
        self.now = now
        self.logger = logger
        limiter = PlayerRequestLimiter(now: now)
        uses = KeyUses(signIns: store, watchKeys: watchKeys, runner: runner, now: now, logger: logger)
    }

    func identify(
        scope: AppAuthenticator.Scope, cost: RequestCost, watch: WatchCost?, header: String?
    ) async -> CallerCheck {
        if let header, WatchKey.isOne(header) { return await self.watch(cost: watch, key: header) }
        if let header, PersonalKey.isOne(header) { return await player(scope: scope, cost: cost, key: header) }
        guard let shared else { return header == nil ? .missing : .mismatch }
        let check = await shared.identify(scope: scope, cost: cost, watch: watch, header: header)
        if case .caller(let caller) = check { await uses.sharedKey(by: caller.user) }
        return check
    }

    private func player(scope: AppAuthenticator.Scope, cost: RequestCost, key: String) async -> CallerCheck {
        guard signIn != .off, let store else { return .unavailable }
        let found: OpenSignIn?
        do {
            found = try await store.signIn(fingerprint: PersonalKey.fingerprint(of: key), scope: scope, at: now())
        } catch {
            logger.error("Could not look up a player's key", metadata: ["error": .string(String(describing: error))])
            return .unavailable
        }
        guard let found else { return .mismatch }
        // The key is good, so 401 would sign the player out for nothing.
        guard signIn != .owner || found.user == .owner else { return .unavailable }
        guard await limiter.allows(cost, for: found.user) else { return .tooMany }
        await uses.key(of: found)
        return .caller(Caller(user: found.user, signInID: found.id))
    }

    /// The route's scope is not asked about here. A Watch's key has none, so it
    /// opens a route that says what it costs a Watch, and no other.
    private func watch(cost: WatchCost?, key: String) async -> CallerCheck {
        guard let watchKeys else { return .unavailable }
        let found: OpenWatchKey?
        do {
            found = try await watchKeys.watchKey(fingerprint: WatchKey.fingerprint(of: key), at: now())
        } catch {
            logger.error("Could not look up a Watch's key", metadata: ["error": .string(String(describing: error))])
            return .unavailable
        }
        guard let found else { return .mismatch }
        if found.signInID == nil {
            // Good only while the shared key that made it is still the one in use.
            guard let inUse = shared?.appWriteFingerprint, found.madeBy == inUse else { return .mismatch }
        } else {
            // With sign-in off a player's own key is told to try later. This one
            // is told that it is no good, because then the iPhone, which has gone
            // back to a setup code, is asked for one that goes with that.
            guard signIn != .off else { return .mismatch }
            guard signIn != .owner || found.user == .owner else { return .unavailable }
        }
        guard let cost else { return .notAllowed }
        guard await limiter.allowsWatch(cost, for: found.user) else { return .tooMany }
        await uses.watchKey(found)
        return .caller(Caller(user: found.user, signInID: found.signInID, isWatch: true))
    }
}

/// Has the store note that a key was used, about once a day.
///
/// The request is answered without waiting for that, and whether or not it
/// works. A write can have to wait behind someone's replay, or fail because
/// another program holds the database.
private actor KeyUses {
    private enum Key: Hashable {
        case shared
        case signIn(String)
        case watch(UserID)
    }

    private static let day: TimeInterval = 24 * 60 * 60
    /// How long one attempt keeps the next away. Without it, while writing
    /// fails, every request would try again and log another line.
    private static let rest: TimeInterval = 60 * 60

    private let signIns: (any SignInStore)?
    private let watchKeys: (any WatchKeyStore)?
    private let runner: any BackgroundRunner
    private let now: @Sendable () -> Date
    private let logger: Logger
    private var tried: [Key: Date] = [:]

    init(
        signIns: (any SignInStore)?, watchKeys: (any WatchKeyStore)?, runner: any BackgroundRunner,
        now: @escaping @Sendable () -> Date, logger: Logger
    ) {
        self.signIns = signIns
        self.watchKeys = watchKeys
        self.runner = runner
        self.now = now
        self.logger = logger
    }

    func key(of signIn: OpenSignIn) async {
        guard let signIns, isDayOld(signIn.lastUsedAt) else { return }
        await note(.signIn(signIn.id)) { now in try await signIns.noteUse(of: signIn, at: now) }
    }

    func watchKey(_ key: OpenWatchKey) async {
        guard let watchKeys, key.lastUsedAt.map(isDayOld) ?? true else { return }
        await note(.watch(key.user)) { now in try await watchKeys.noteWatchKeyUse(for: key.user, at: now) }
    }

    func sharedKey(by user: UserID) async {
        guard let signIns else { return }
        await note(.shared) { now in try await signIns.noteSharedKeyUse(for: user, at: now) }
    }

    /// One from a clock that was fast is put right, not left to look recent.
    private func isDayOld(_ lastUse: Date) -> Bool { !(0...Self.day).contains(now().timeIntervalSince(lastUse)) }

    private func note(_ key: Key, _ write: @escaping @Sendable (Date) async throws -> Void) async {
        let now = now()
        if let last = tried[key], (0..<Self.rest).contains(now.timeIntervalSince(last)) { return }
        tried[key] = now
        await runner.run { [logger] in
            do {
                try await write(now)
            } catch {
                logger.error("Could not note that a key was used", metadata: ["error": .string(String(describing: error))])
            }
        }
    }
}
