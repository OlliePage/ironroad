import Foundation
import IronroadCore

/// Everybody who plays, and what each goes by.
public protocol FriendStore: Sendable {
    /// The only read on the server that crosses from one account to another.
    func friends(at date: Date, for user: UserID) async throws -> FriendsPayload
    /// What everybody else sees this player as, from now on.
    func setName(_ name: String, at date: Date, for user: UserID) async throws
    func setOutfitSharing(_ shared: Bool, for user: UserID) async throws
}
