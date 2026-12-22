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
    /// Everyone's who already has one, while nobody can sign in. For a fault in
    /// the routes a stranger can reach.
    case closed
}

/// Decides who a request is from: a player by their own key, or the owner by
/// one of the shared keys while those are on.
struct ServerCallers: CallerIdentifying {
    /// Nil when the shared keys are off.
    private let shared: SharedKeyCallers?
    private let signIn: SignInMode
    private let store: (any SignInStore)?
    private let limiter: PlayerRequestLimiter
    private let uses: KeyUses?
    private let now: @Sendable () -> Date
    private let logger: Logger

    init(
        shared: SharedKeyCallers?, signIn: SignInMode, store: (any SignInStore)?, runner: any BackgroundRunner,
        now: @escaping @Sendable () -> Date, logger: Logger
    ) {
        self.shared = shared
        self.signIn = signIn
        self.store = store
        self.now = now
        self.logger = logger
        limiter = PlayerRequestLimiter(now: now)
        uses = store.map { KeyUses(store: $0, runner: runner, now: now, logger: logger) }
    }

    func identify(scope: AppAuthenticator.Scope, cost: RequestCost, header: String?) async -> CallerCheck {
        if let header, PersonalKey.isOne(header) { return await player(scope: scope, cost: cost, key: header) }
        guard let shared else { return header == nil ? .missing : .mismatch }
        let check = await shared.identify(scope: scope, cost: cost, header: header)
        if case .caller(let caller) = check { await uses?.sharedKey(by: caller.user) }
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
        await uses?.key(of: found)
        return .caller(Caller(user: found.user, signInID: found.id))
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
    }

    private static let day: TimeInterval = 24 * 60 * 60
    /// How long one attempt keeps the next away. Without it, while writing
    /// fails, every request would try again and log another line.
    private static let rest: TimeInterval = 60 * 60

    private let store: any SignInStore
    private let runner: any BackgroundRunner
    private let now: @Sendable () -> Date
    private let logger: Logger
    private var tried: [Key: Date] = [:]

    init(store: any SignInStore, runner: any BackgroundRunner, now: @escaping @Sendable () -> Date, logger: Logger) {
        self.store = store
        self.runner = runner
        self.now = now
        self.logger = logger
    }

    func key(of signIn: OpenSignIn) async {
        // One from a clock that was fast is put right, not left to look recent.
        guard !(0...Self.day).contains(now().timeIntervalSince(signIn.lastUsedAt)) else { return }
        await note(.signIn(signIn.id)) { store, now in try await store.noteUse(of: signIn, at: now) }
    }

    func sharedKey(by user: UserID) async {
        await note(.shared) { store, now in try await store.noteSharedKeyUse(for: user, at: now) }
    }

    private func note(_ key: Key, _ write: @escaping @Sendable (any SignInStore, Date) async throws -> Void) async {
        let now = now()
        if let last = tried[key], (0..<Self.rest).contains(now.timeIntervalSince(last)) { return }
        tried[key] = now
        await runner.run { [store, logger] in
            do {
                try await write(store, now)
            } catch {
                logger.error("Could not note that a key was used", metadata: ["error": .string(String(describing: error))])
            }
        }
    }
}
