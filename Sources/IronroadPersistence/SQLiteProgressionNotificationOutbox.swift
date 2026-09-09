import Foundation
import IronroadServer

/// Reuses the exact lease/retry/expiry implementation with a correction FK.
public struct SQLiteCorrectionNotificationOutbox: NotificationOutbox {
    private let storage: SQLiteNotificationOutbox

    public init(database: IronroadDatabase) {
        storage = SQLiteNotificationOutbox(database: database, leaseIDGenerator: UUID.init, kind: .correction)
    }

    public func claimDue(at: Date, limit: Int, leaseTTL: TimeInterval) async throws -> [ClaimedPushDelivery] {
        try await storage.claimDue(at: at, limit: limit, leaseTTL: leaseTTL)
    }

    public func complete(_ claim: ClaimedPushDelivery, result: PushDeliveryResult, at: Date, retryAt: Date?) async throws -> PushDeliveryCompletionResult {
        try await storage.complete(claim, result: result, at: at, retryAt: retryAt)
    }
}

/// Both durable tables feed the existing worker. A lease is completed only by
/// its own table, using the same delivery ID, registration and lease guards.
public struct SQLiteProgressionNotificationOutbox: NotificationOutbox {
    private let workouts: SQLiteNotificationOutbox
    private let corrections: SQLiteCorrectionNotificationOutbox

    public init(database: IronroadDatabase) {
        workouts = SQLiteNotificationOutbox(database: database)
        corrections = SQLiteCorrectionNotificationOutbox(database: database)
    }

    public func claimDue(at: Date, limit: Int, leaseTTL: TimeInterval) async throws -> [ClaimedPushDelivery] {
        let claimed = try await workouts.claimDue(at: at, limit: limit, leaseTTL: leaseTTL)
        guard claimed.count < limit else { return claimed }
        return try await claimed + corrections.claimDue(at: at, limit: limit - claimed.count, leaseTTL: leaseTTL)
    }

    public func complete(_ claim: ClaimedPushDelivery, result: PushDeliveryResult, at: Date, retryAt: Date?) async throws -> PushDeliveryCompletionResult {
        let completed = try await workouts.complete(claim, result: result, at: at, retryAt: retryAt)
        guard completed == .staleLease else { return completed }
        return try await corrections.complete(claim, result: result, at: at, retryAt: retryAt)
    }
}
