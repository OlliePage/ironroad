import Foundation
import IronroadCore

/// One player's own connection to Hevy, as it is kept. The owner has none: their
/// key is a setting of the server's.
public struct HevyConnection: Sendable, Equatable {
    public enum State: String, Sendable {
        case connected
        /// Hevy turned the key away. It is tried again once a day.
        case refused
    }

    public let user: UserID
    public let sealedKey: Data
    public let fingerprint: String
    public let state: State
    public let connectedAt: Date
    /// When Hevy last said whether it takes the key.
    public let checkedAt: Date

    public init(user: UserID, sealedKey: Data, fingerprint: String, state: State, connectedAt: Date, checkedAt: Date) {
        (self.user, self.sealedKey, self.fingerprint, self.state, self.connectedAt, self.checkedAt)
            = (user, sealedKey, fingerprint, state, connectedAt, checkedAt)
    }
}

/// The key, or the Hevy account it opens, is another player's. It does not say
/// whose, and neither may anything made from it.
public struct HevyConnectionInUse: Error, Equatable {
    public init() {}
}

/// Every method is one player's, except `connections()`, which is for the
/// service that reads each of them.
public protocol HevyConnectionStore: Sendable {
    func connection(for user: UserID) async throws -> HevyConnection?

    /// Those of every open account, the owner's left out.
    func connections() async throws -> [HevyConnection]

    /// In place of any earlier key. The same key again changes nothing, unless
    /// it had been refused.
    ///
    /// - Parameter newestWorkoutIDs: The last workouts of the account the key
    ///   opens. One that is already another player's means that the account is.
    /// - Throws: `HevyConnectionInUse`, and then nothing was changed.
    func save(sealedKey: Data, fingerprint: String, newestWorkoutIDs: [String], at date: Date, for user: UserID) async throws
        -> HevyConnection

    /// The key is gone at once. What was already read from Hevy stays.
    func delete(for user: UserID) async throws

    /// Changes nothing if the player has given another key since.
    func note(_ state: HevyConnection.State, fingerprint: String, at date: Date, for user: UserID) async throws
}
