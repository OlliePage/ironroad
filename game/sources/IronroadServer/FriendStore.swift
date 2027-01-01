import Foundation
import IronroadCore

/// The player list with names, levels and equipped kit. Rivals have a separate, per-player route.
public protocol FriendStore: Sendable {
    /// The only read on the server that crosses from one account to another.
    func friends(at date: Date, for user: UserID) async throws -> FriendsPayload
    /// What everybody else sees this player as, from now on.
    func setName(_ name: String, at date: Date, for user: UserID) async throws
}
