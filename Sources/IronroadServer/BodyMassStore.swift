import Foundation
import IronroadCore

public enum BodyMassRecordResult: Sendable, Equatable {
    case recorded(BodyMassReceiptPayload)
    case duplicate(BodyMassReceiptPayload)
    case conflict
}

/// The player has recorded no weight, and none is configured for them.
public struct BodyMassNeverGiven: Error {
    public init() {}
}

/// The reading, causal replay, correction and original audit ID commit as
/// one operation. Routes never insert first and replay in another transaction.
public protocol BodyMassStore: Sendable {
    func record(_ request: BodyMassReadingRequest, receivedAt: Date, for user: UserID) async throws -> BodyMassRecordResult
    /// Throws `BodyMassNeverGiven` for a player without a weight.
    func state(at date: Date, for user: UserID) async throws -> BodyMassStatePayload
}
