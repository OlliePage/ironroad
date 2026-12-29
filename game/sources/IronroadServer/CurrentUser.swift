import Foundation
import IronroadCore

/// Who an API request is from, once its key has been checked.
public struct Caller: Sendable, Equatable {
    public let user: UserID
    /// The sign-in the key belongs to. Nil for a shared key, which has none, and
    /// for a Watch key that a shared one made. So nil alone never means the owner.
    public let signInID: String?
    /// Whether it was a Watch's own key, which is held to more (`WatchBounds`).
    public let isWatch: Bool

    public init(user: UserID, signInID: String?, isWatch: Bool = false) {
        self.user = user
        self.signInID = signInID
        self.isWatch = isWatch
    }
}

/// What the server makes of the key on a request.
///
/// Phones will read 401 as "signed out" and 503 as "try later", so `missing`
/// and `mismatch` are only for a key the server is sure is no good.
public enum CallerCheck: Sendable, Equatable {
    case caller(Caller)
    case missing
    case mismatch
    /// The key is good, and does not open this route. Only for a Watch's own: a
    /// Watch told 401 would ask for a new key, which would open no more. The
    /// other kinds get `mismatch`, as installed apps expect.
    case notAllowed
    /// The server cannot tell, and that is not the caller's fault.
    case unavailable
    /// The caller is known, and has asked too often.
    case tooMany
}

/// Decides who an API request is from. `PlayerRoutes` asks it once for every
/// player route, and a route's store is given the answer rather than working
/// one out.
public protocol CallerIdentifying: Sendable {
    /// - Parameters:
    ///   - scope: The one kind of key that opens the route, besides a Watch's.
    ///   - cost: What a request with that key counts as.
    ///   - watch: What a request with a Watch's own key counts as. Nil if the
    ///     route is shut to one.
    func identify(scope: AppAuthenticator.Scope, cost: RequestCost, watch: WatchCost?, header: String?) async -> CallerCheck
}

/// The shared keys every request carries today.
///
/// A shared key authenticates the deployment rather than a person, so it is
/// always the same player's, and nothing else a client sends may influence
/// which rows it reads.
public struct SharedKeyCallers: CallerIdentifying {
    private let authenticator: AppAuthenticator
    private let user: UserID

    /// What a Watch key made with the shared app-write key says it was made by.
    var appWriteFingerprint: Data? { authenticator.appWriteFingerprint }

    public init(authenticator: AppAuthenticator, user: UserID = .owner) {
        self.authenticator = authenticator
        self.user = user
    }

    /// A Watch's own key is never one of these (`ServerConfiguration`), so what
    /// the route says of one does not matter here.
    public func identify(
        scope: AppAuthenticator.Scope, cost: RequestCost, watch: WatchCost?, header: String?
    ) async -> CallerCheck {
        switch authenticator.verify(scope: scope, header: header) {
        case .authenticated: .caller(Caller(user: user, signInID: nil))
        case .missing: .missing
        case .mismatch: .mismatch
        // An operator who forgot to set a key must see 503, never a caller's
        // credential reported as wrong.
        case .unavailable: .unavailable
        }
    }
}

/// Decides which account work belongs to when no player's key says so: a
/// Hevy delivery, or something the server does by itself.
///
/// This and `CallerIdentifying` are not the only places that assume one
/// player. Section 6 of `docs/superpowers/specs/2026-12-22-sign-in-design.md`
/// lists the rest, and what each needs before there can be a second.
public protocol CurrentUserResolving: Sendable {
    /// The account the work belongs to. The single-owner resolver ignores
    /// `origin` entirely.
    func user(origin: CurrentUserOrigin) throws -> UserID
}

/// What a resolver is allowed to look at.
///
/// Deliberately small. A richer origin is a change to make when there is
/// something real to inspect; inventing fields now would be speculative.
public enum CurrentUserOrigin: Sendable, Equatable {
    /// A Hevy webhook delivery. One webhook secret means one account today.
    case webhookDelivery
    /// Server-initiated work with no request behind it, such as the
    /// neutral-deadline finaliser or failed-ingest retry.
    case backgroundService
}

/// The resolver for the current single-account deployment: one Hevy account,
/// and one player to do background work for.
public struct SingleOwnerUserResolver: CurrentUserResolving {
    public init() {}

    public func user(origin: CurrentUserOrigin) throws -> UserID {
        .owner
    }
}
