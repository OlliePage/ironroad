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
    /// The player signed in again, on this device or another of its kind.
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
    /// To be friends, which nobody took up in time.
    public let invitationsForgotten: Int

    public init(signInsEnded: Int, requestsForgotten: Int, invitationsForgotten: Int = 0) {
        self.signInsEnded = signInsEnded
        self.requestsForgotten = requestsForgotten
        self.invitationsForgotten = invitationsForgotten
    }
}

/// The keys a sign-in gives its device. They can never be read again.
public enum DeviceKeys: Sendable {
    case phone(SignInKeys)
    /// A Watch makes changes with a narrow key, and never holds the full one.
    case watch(read: PersonalKey, notificationWrite: PersonalKey, changes: WatchKey)
}

/// What comes of a good note from Apple.
public enum SignInOutcome: Sendable {
    /// Any sign-in the player had open on that kind of device has ended. The tag
    /// names their files on their own devices.
    case signedIn(UserID, accountTag: String, keys: DeviceKeys)
    /// Nobody plays with this Apple Account. These words say which request is
    /// theirs, and are the same each time they ask.
    case waiting(words: [String])
    /// They have been let in, but only the owner can sign in so far.
    case notOpenYet(UserID)
    case waitingListFull
}

/// As much of the sign-ins as the server's routes need. The commands that let
/// people in are in `SQLiteAccountCommands`.
public protocol SignInStore: Sendable {
    /// The open sign-in whose key has this fingerprint and opens this scope.
    /// Nil if there is none, whatever the reason.
    func signIn(fingerprint: Data, scope: AppAuthenticator.Scope, at date: Date) async throws -> OpenSignIn?
    /// Signs in the player who has this Apple Account, or puts it on the waiting
    /// list, in one step.
    func signIn(with subject: AppleSubject, on device: SignInDevice, onlyOwner: Bool, at date: Date) async throws -> SignInOutcome
    /// Ends this open sign-in of the player's, and with it its keys, or all of
    /// them if none is named. Answers whether there was one to end.
    func end(_ signInID: String?, for user: UserID, because reason: SignInEnd, at date: Date) async throws -> Bool
    /// Ends this sign-in if it is a Watch's own. False if it is not: a Watch on
    /// its iPhone's connection must not sign the iPhone out.
    func endWatch(_ signInID: String, for user: UserID, because reason: SignInEnd, at date: Date) async throws -> Bool
    func noteUse(of signIn: OpenSignIn, at date: Date) async throws
    /// Notes on `user`'s account that a shared key worked, at most once a day.
    func noteSharedKeyUse(for user: UserID, at date: Date) async throws
    /// Everyone whose account is open, the longest here first.
    func players() async throws -> [UserID]
    /// Ends every sign-in that has run out, and forgets old requests to join and
    /// old invitations to be friends.
    func upkeep(at date: Date) async throws -> AccountUpkeep
}
