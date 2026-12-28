import Foundation
import IronroadCore

/// What became of an invitation. Sent again as it was, it is `made` again.
public enum FriendInviting: Sendable, Equatable { case made, nameChanged, tooMany }

/// What became of a code. `unknown` is every code that cannot be used, whatever
/// the reason, so that nobody can learn whose it was or whether it ever was one.
public enum FriendAccepting: Sendable, Equatable { case friends, ownCode, unknown }

/// Whose levels a player may see. A friendship goes both ways or not at all.
public protocol FriendStore: Sendable {
    /// The only read on the server that crosses from one account to another.
    func friends(at date: Date, for user: UserID) async throws -> FriendsPayload
    /// `name` is what this player will call whoever uses the code.
    func invite(requestID: String, name: String, at date: Date, for user: UserID) async throws -> FriendInviting
    /// Nothing happens if there is no such invitation.
    func cancelInvitation(requestID: String, at date: Date, for user: UserID) async throws
    func accept(_ code: FriendCode, name: String, at date: Date, for user: UserID) async throws -> FriendAccepting
    /// False if the player has no such friend.
    func rename(linkID: String, to name: String, at date: Date, for user: UserID) async throws -> Bool
    /// Ends it for both, and tells nobody. Nothing happens if there is no such friend.
    func remove(linkID: String, at date: Date, for user: UserID) async throws
}
