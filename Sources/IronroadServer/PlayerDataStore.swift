import Foundation
import IronroadCore

/// `pl-data-deletion`: one kind of a player's information at a time. The whole
/// record is `account-erase`, which the operator runs.
public protocol PlayerDataStore: Sendable {
    func weighIns(for user: UserID) async throws -> WeighInsPayload
    /// Exactly what `delete` would take. Changes nothing.
    func preview(_ target: PlayerDataTarget, at date: Date, for user: UserID) async throws -> PlayerDataDeletionPayload
    /// `stamp` is the preview's, so nobody deletes what they were not shown.
    func delete(_ target: PlayerDataTarget, stamp: String, at date: Date, for user: UserID) async throws -> PlayerDataDeletionPayload
}
