import Foundation
import IronroadCore

public enum BodyMassRecordResult: Sendable, Equatable {
    case recorded(BodyMassReceiptPayload)
    case duplicate(BodyMassReceiptPayload)
    case conflict
}

/// The reading, causal replay, correction and original audit ID commit as
/// one operation. Routes never insert first and replay in another transaction.
public protocol BodyMassStore: Sendable {
    func record(_ request: BodyMassReadingRequest, receivedAt: Date, for user: UserID) async throws -> BodyMassRecordResult
    func state(at date: Date, for user: UserID) async throws -> BodyMassStatePayload
}
