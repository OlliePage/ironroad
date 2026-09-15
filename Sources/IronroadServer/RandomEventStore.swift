import Foundation
import IronroadCore

public enum RandomEventStoreError: Error, Sendable, Equatable {
    case unavailable
    case notFound
    case invalidEvidence
    case conflict
}

public protocol RandomEventStore: Sendable {
    func events(at date: Date, for user: UserID) async throws -> RandomEventsPayload
    func setCapability(_ request: RandomEventCapabilityRequest, at date: Date, for user: UserID) async throws
    func complete(eventID: Int64, request: RandomEventCompletionRequest, at date: Date,
                  for user: UserID) async throws -> RandomEventCompletionReceipt
}
