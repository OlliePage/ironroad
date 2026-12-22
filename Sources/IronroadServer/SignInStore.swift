import Foundation
import IronroadCore

/// A sign-in that has not ended or run out, found by one of its keys.
public struct OpenSignIn: Sendable, Equatable {
    public let id: String
    public let user: UserID
    /// As last written down, which is up to a day behind.
    public let lastUsedAt: Date

    public init(id: String, user: UserID, lastUsedAt: Date) {
        self.id = id
        self.user = user
        self.lastUsedAt = lastUsedAt
    }
}

/// Why a sign-in ended. These are the words the database keeps, so none may
/// ever be changed.
public enum SignInEnd: String, Sendable, CaseIterable {
    case signedOut = "signed_out"
    /// The player signed in again, on this phone or another.
    case replaced
    /// Not used for 180 days.
    case unused
    /// A year old.
    case expired
    /// The app found that the player has removed Ironroad at Apple.
    case apple
    /// By a command.
    case `operator`
    /// With the account.
    case closed
}

/// What a daily pass over accounts did.
public struct AccountUpkeep: Sendable, Equatable {
    public let signInsEnded: Int
    public let requestsForgotten: Int

    public init(signInsEnded: Int, requestsForgotten: Int) {
        self.signInsEnded = signInsEnded
        self.requestsForgotten = requestsForgotten
    }
}

/// As much of the sign-ins as answering a request needs. Beginning and ending
/// one is for the sign-in routes and the commands.
public protocol SignInStore: Sendable {
    /// The open sign-in whose key has this fingerprint and opens this scope.
    /// Nil if there is none, whatever the reason.
    func signIn(fingerprint: Data, scope: AppAuthenticator.Scope, at date: Date) async throws -> OpenSignIn?
    func noteUse(of signIn: OpenSignIn, at date: Date) async throws
    /// Notes on `user`'s account that a shared key worked, at most once a day.
    func noteSharedKeyUse(for user: UserID, at date: Date) async throws
    /// Ends every sign-in that has run out, and forgets old requests to join.
    func upkeep(at date: Date) async throws -> AccountUpkeep
}
