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
    func replyToRook(_ request: RookVisitReply, at date: Date, for user: UserID) async throws -> RandomEventPayload
    func decideSmithWager(_ request: SmithWagerDecision, at date: Date, for user: UserID) async throws -> SmithWager
    func markSmithFarewell(_ request: SmithFarewellRequest, at date: Date, for user: UserID) async throws -> SmithFarewellRequest
    func setCapability(_ request: RandomEventCapabilityRequest, at date: Date, for user: UserID) async throws
    func complete(eventID: Int64, request: RandomEventCompletionRequest, at date: Date,
                  for user: UserID) async throws -> RandomEventCompletionReceipt
    /// Remembers that a visit's reward, or its farewell, has been shown on one of the player's devices.
    func markSeen(eventID: Int64, rewarded: Bool, at date: Date, for user: UserID) async throws -> RandomEventSeenReceipt
}
