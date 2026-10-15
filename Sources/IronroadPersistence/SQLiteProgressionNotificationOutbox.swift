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

/// All durable tables feed the existing worker. A lease is completed only by
/// its own table, using the same delivery ID, registration and lease guards.
public struct SQLiteProgressionNotificationOutbox: NotificationOutbox {
    private let workouts: SQLiteNotificationOutbox
    private let corrections: SQLiteCorrectionNotificationOutbox
    private let levelUps: SQLiteNotificationOutbox
    private let decayDigests: SQLiteNotificationOutbox
    private let visitorArrivals: SQLiteNotificationOutbox
    private let equipmentFinds: SQLiteNotificationOutbox
    private let diaryTiers: SQLiteNotificationOutbox
    private let bonusWeekends: SQLiteNotificationOutbox
    private let planNudges: SQLiteNotificationOutbox

    public init(database: IronroadDatabase) {
        equipmentFinds = SQLiteNotificationOutbox(database: database, leaseIDGenerator: UUID.init, kind: .equipmentFound)
        decayDigests = SQLiteNotificationOutbox(database: database, leaseIDGenerator: UUID.init, kind: .decayDigest)
        visitorArrivals = SQLiteNotificationOutbox(database: database, leaseIDGenerator: UUID.init, kind: .visitorArrival)
        workouts = SQLiteNotificationOutbox(database: database)
        corrections = SQLiteCorrectionNotificationOutbox(database: database)
        levelUps = SQLiteNotificationOutbox(database: database, leaseIDGenerator: UUID.init, kind: .levelUp)
        diaryTiers = SQLiteNotificationOutbox(database: database, leaseIDGenerator: UUID.init, kind: .diaryTier)
        bonusWeekends = SQLiteNotificationOutbox(database: database, leaseIDGenerator: UUID.init, kind: .bonusWeekend)
        planNudges = SQLiteNotificationOutbox(database: database, leaseIDGenerator: UUID.init, kind: .planNudge)
    }

    public func claimDue(at: Date, limit: Int, leaseTTL: TimeInterval) async throws -> [ClaimedPushDelivery] {
        var claimed = try await workouts.claimDue(at: at, limit: limit, leaseTTL: leaseTTL)
        if claimed.count < limit {
            claimed += try await levelUps.claimDue(at: at, limit: limit - claimed.count, leaseTTL: leaseTTL)
        }
        guard claimed.count < limit else { return claimed }
        claimed += try await corrections.claimDue(at: at, limit: limit - claimed.count, leaseTTL: leaseTTL)
        guard claimed.count < limit else { return claimed }
        claimed += try await decayDigests.claimDue(at: at, limit: limit - claimed.count, leaseTTL: leaseTTL)
        guard claimed.count < limit else { return claimed }
        claimed += try await visitorArrivals.claimDue(at: at, limit: limit - claimed.count, leaseTTL: leaseTTL)
        guard claimed.count < limit else { return claimed }
        claimed += try await equipmentFinds.claimDue(at: at, limit: limit - claimed.count, leaseTTL: leaseTTL)
        guard claimed.count < limit else { return claimed }
        claimed += try await diaryTiers.claimDue(at: at, limit: limit - claimed.count, leaseTTL: leaseTTL)
        guard claimed.count < limit else { return claimed }
        claimed += try await bonusWeekends.claimDue(at: at, limit: limit - claimed.count, leaseTTL: leaseTTL)
        guard claimed.count < limit else { return claimed }
        return try await claimed + planNudges.claimDue(at: at, limit: limit - claimed.count, leaseTTL: leaseTTL)
    }

    public func complete(_ claim: ClaimedPushDelivery, result: PushDeliveryResult, at: Date, retryAt: Date?) async throws -> PushDeliveryCompletionResult {
        if claim.presentation.category == .bonusWeekend {
            return try await bonusWeekends.complete(claim, result: result, at: at, retryAt: retryAt)
        }
        if claim.levelUpNotification != nil {
            return try await levelUps.complete(claim, result: result, at: at, retryAt: retryAt)
        }
        if claim.diaryTierNotification != nil {
            return try await diaryTiers.complete(claim, result: result, at: at, retryAt: retryAt)
        }
        if claim.planNudge != nil {
            return try await planNudges.complete(claim, result: result, at: at, retryAt: retryAt)
        }
        let completed = try await workouts.complete(claim, result: result, at: at, retryAt: retryAt)
        guard completed == .staleLease else { return completed }
        let correction = try await corrections.complete(claim, result: result, at: at, retryAt: retryAt)
        guard correction == .staleLease else { return correction }
        let digest = try await decayDigests.complete(claim, result: result, at: at, retryAt: retryAt)
        guard digest == .staleLease else { return digest }
        let visitor = try await visitorArrivals.complete(claim, result: result, at: at, retryAt: retryAt)
        guard visitor == .staleLease else { return visitor }
        return try await equipmentFinds.complete(claim, result: result, at: at, retryAt: retryAt)
    }
}
