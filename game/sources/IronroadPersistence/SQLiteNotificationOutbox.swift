import Foundation
import GRDB
import IronroadCore
import IronroadServer

enum SQLiteNotificationEventKind: CaseIterable, Sendable {
    case workout, correction, levelUp, decayDigest, visitorArrival, equipmentFound, diaryTier, planNudge, bonusWeekend
    var deliveryTable: String {
        switch self {
        case .workout: "push_delivery"
        case .correction: "correction_push_delivery"
        case .levelUp: "level_up_push_delivery"
        case .decayDigest: "decay_digest_push_delivery"
        case .visitorArrival: "random_event_push_delivery"
        case .equipmentFound: "equipment_discovery_push_delivery"
        case .diaryTier: "diary_tier_push_delivery"
        case .planNudge: "xp_forecast_nudge_push_delivery"
        case .bonusWeekend: "bonus_weekend_push_delivery"
        }
    }
    var eventTable: String {
        switch self {
        case .correction: "correction_event"
        case .decayDigest: "decay_digest_event"
        case .visitorArrival: "random_event_arrival_notice"
        case .equipmentFound: "equipment_discovery_notice"
        case .workout, .levelUp: "game_event"
        case .diaryTier: "diary_tier_notice"
        case .planNudge: "xp_forecast_nudge"
        case .bonusWeekend: "bonus_weekend_notice"
        }
    }
    /// The switch whose opt-out cancels this kind's queued deliveries before
    /// they are sent. The other kinds check their switch only when queueing.
    var optOutPreferenceColumn: String? {
        switch self {
        case .decayDigest: "decay_warnings"
        case .visitorArrival, .bonusWeekend: "bonus_events"
        case .equipmentFound: "loot_ready"
        // `nt-diary-notices` review (PR #240): no diary-specific switch
        // exists, and the phone is being edited in parallel, so a finished
        // tier rides the existing level-ups preference — a progress
        // milestone of the same kind.
        case .diaryTier: "level_ups"
        // `pr-xp-forecast-nudges`: planner nudges ride level-ups too, for
        // the same reason (no seventh switch without breaking clients).
        case .planNudge: "level_ups"
        case .workout, .correction, .levelUp: nil
        }
    }
}

public struct SQLiteNotificationOutbox: NotificationOutbox {
    private let database: IronroadDatabase
    private let leaseIDGenerator: @Sendable () -> UUID
    private let kind: SQLiteNotificationEventKind

    public init(database: IronroadDatabase) {
        self.database = database
        self.leaseIDGenerator = UUID.init
        self.kind = .workout
    }

    init(
        database: IronroadDatabase,
        leaseIDGenerator: @escaping @Sendable () -> UUID,
        kind: SQLiteNotificationEventKind = .workout
    ) {
        self.database = database
        self.leaseIDGenerator = leaseIDGenerator
        self.kind = kind
    }

    public func claimDue(
        at: Date,
        limit: Int,
        leaseTTL: TimeInterval
    ) async throws -> [ClaimedPushDelivery] {
        guard at.timeIntervalSince1970.isFinite,
              (1...100).contains(limit),
              leaseTTL.isFinite, (5...300).contains(leaseTTL) else {
            throw PushContractError.invalidDate
        }
        let leaseExpiresAt = at.addingTimeInterval(leaseTTL)
        guard leaseExpiresAt.timeIntervalSince1970.isFinite else {
            throw PushContractError.invalidDate
        }

        return try await database.writer.write { db in
            try cancelExpiredAndStaleDeliveries(at: at, kind: kind, in: db)
            // Pushes due at one moment go in the order they were queued, which
            // `rowid` keeps. A level's go by what happened first, then as below.
            let noticeJoin = kind == .levelUp ? """
                JOIN game_event event ON event.event_id = delivery.event_id AND event.user_id = delivery.user_id
                JOIN workout_level_up_notice notice ON notice.notification_id = delivery.notification_id
                    AND notice.event_id = delivery.event_id AND notice.user_id = delivery.user_id
                """ : ""
            // Stats order for the skills, then the Fitness headline last.
            let skillCases = LevelUpSubject.allCases.enumerated().map { "WHEN '\($0.element.rawValue)' THEN \($0.offset)" }.joined(separator: " ")
            let noticeOrder = kind == .levelUp ? """
                event.occurred_at ASC, delivery.event_id ASC, CASE notice.skill \(skillCases) END ASC,
                delivery.installation_id ASC, delivery.platform ASC,
                """ : ""
            var claims: [ClaimedPushDelivery] = []
            // A held device's rows must never use up the batch: quiet hours
            // is applied in Swift (SQLite has no IANA time-zone database to
            // filter on), so a single query with `LIMIT ?` would let one
            // zone's held backlog crowd out another zone's due, claimable
            // rows sorted after it — up to a full quiet-hours window late.
            // Instead, page past held candidates, excluding delivery ids
            // already seen as held, until `limit` claims are made or the
            // candidates run out. `maxPasses` only bounds a pathological
            // backlog; each pass makes strictly more progress (either a
            // claim or a newly-excluded held id), so it is never the normal
            // exit.
            let maxPasses = 20
            var heldDeliveryIDs: [String] = []
            // Counts only leased (alert) claims toward `limit`/`remaining`:
            // a silent quiet-hours wake-up (see below) is free, uncounted
            // extra work, exactly so a held device's backlog still cannot
            // starve a due, non-held device's *alert* out of this batch —
            // the same guarantee `heldDeviceBacklogDoesNotStarveADueNonHeldDevice`
            // pins, now alongside the wake-ups.
            var releasedCount = 0
            for _ in 0..<maxPasses where releasedCount < limit {
                let remaining = limit - releasedCount
                let exclusion = heldDeliveryIDs.isEmpty ? "" : """
                    AND delivery.delivery_id NOT IN (\(
                        heldDeliveryIDs.map { _ in "?" }.joined(separator: ", ")
                    ))
                    """
                var arguments: [(any DatabaseValueConvertible)?] = [
                    at.timeIntervalSince1970,
                    at.timeIntervalSince1970,
                    at.timeIntervalSince1970
                ]
                arguments.append(contentsOf: heldDeliveryIDs.map { $0 as (any DatabaseValueConvertible)? })
                arguments.append(remaining)
                let candidates = try Row.fetchAll(
                    db,
                    sql: """
                        SELECT delivery.delivery_id, registration.time_zone,
                               delivery.silent_sent
                        FROM \(kind.deliveryTable) delivery
                        \(noticeJoin)
                        JOIN device_push_registration registration
                          ON registration.installation_id = delivery.installation_id
                         AND registration.platform = delivery.platform
                         AND registration.revision = delivery.registration_revision
                         AND registration.user_id = delivery.user_id
                         AND registration.enabled = 1
                        WHERE delivery.expires_at > ?
                          AND (
                            (delivery.state IN ('pending', 'retry_wait')
                                AND delivery.due_at <= ?)
                            OR (delivery.state = 'leased'
                                AND delivery.lease_expires_at <= ?)
                          )
                          \(exclusion)
                        ORDER BY delivery.due_at ASC,
                                 delivery.created_at ASC,
                                 \(noticeOrder)
                                 delivery.rowid ASC
                        LIMIT ?
                        """,
                    arguments: StatementArguments(arguments)
                )
                if candidates.isEmpty { break }

                for candidate in candidates {
                    let deliveryID: String = candidate["delivery_id"]
                    let timeZoneIdentifier: String = candidate["time_zone"]
                    let silentSent: Bool = candidate["silent_sent"]
                    // D4: quiet hours. The row is left exactly as it is —
                    // still due, never leased — so it is picked up again, in
                    // the same due-order, the next time this poll runs after
                    // 06:00 local; reading the registration's current time
                    // zone on every pass (rather than one captured when the
                    // delivery was created) is what makes a time-zone change
                    // mid-hold take effect immediately instead of on the
                    // next notification.
                    guard !QuietHours.isHeld(at: at, timeZoneIdentifier: timeZoneIdentifier) else {
                        heldDeliveryIDs.append(deliveryID)
                        // D4 follow-up (Ollie, 25 Sep): "things inside the
                        // app ignore quiet hours." The visible alert stays
                        // held exactly as above, but a silent,
                        // content-available push fires immediately — once,
                        // guarded by `silent_sent` so the poll loop's
                        // 2-second cadence never resends it — so an open or
                        // backgrounded app can already fetch and react
                        // through the same path a foreground alert uses
                        // today. This never leases or otherwise touches the
                        // held row's own `state`/`due_at`: its visible alert
                        // still releases at 06:00 exactly as before.
                        if !silentSent, let silentClaim = try markSilentSentAndLoadClaim(
                            deliveryID: deliveryID, leaseIDGenerator: leaseIDGenerator, kind: kind, from: db
                        ) {
                            claims.append(silentClaim)
                        }
                        continue
                    }
                    // Ollie's rule (25 Sep) is only that the visible pop-up
                    // waits until 06:00 — nothing says an item he already
                    // opened overnight should then be suppressed rather than
                    // popped. An earlier revision here dropped the 06:00
                    // alert once the event had a seen receipt, but that
                    // receipt is written by ordinary render hooks
                    // (`PhoneOutcomeInbox.didRenderCanonical`,
                    // `WatchNotificationCoordinator.didRenderCanonical`) that
                    // this same change now also runs from a background wake,
                    // so a delivery could lose its alert without Ollie
                    // consciously reading anything — and a lease-expired row
                    // in that state was never terminaled or excluded, so it
                    // could re-enter every later pass of this same call
                    // (review, 25 Sep). Removed rather than patched further,
                    // pending an explicit answer to that separate, still-open
                    // question; `silentSent` stays a pure "wake-up already
                    // fired" flag and never changes whether the alert itself
                    // is sent.
                    let leaseID = leaseIDGenerator()
                    try db.execute(
                        sql: """
                            UPDATE \(kind.deliveryTable)
                            SET state = 'leased', lease_id = ?,
                                lease_expires_at = ?, attempts = attempts + 1
                            WHERE delivery_id = ? AND expires_at > ?
                              AND (
                                (state IN ('pending', 'retry_wait') AND due_at <= ?)
                                OR (state = 'leased' AND lease_expires_at <= ?)
                              )
                              AND EXISTS (
                                SELECT 1 FROM device_push_registration registration
                                WHERE registration.installation_id = \(kind.deliveryTable).installation_id
                                  AND registration.platform = \(kind.deliveryTable).platform
                                  AND registration.revision = \(kind.deliveryTable).registration_revision
                                  AND registration.user_id = \(kind.deliveryTable).user_id
                                  AND registration.enabled = 1
                              )
                            """,
                        arguments: [
                            leaseID.uuidString.lowercased(),
                            leaseExpiresAt.timeIntervalSince1970,
                            deliveryID,
                            at.timeIntervalSince1970,
                            at.timeIntervalSince1970,
                            at.timeIntervalSince1970
                        ]
                    )
                    guard db.changesCount == 1 else { continue }
                    claims.append(try loadClaim(
                        deliveryID: deliveryID,
                        leaseID: leaseID,
                        kind: kind, from: db
                    ))
                    releasedCount += 1
                }
            }
            return claims
        }
    }

    public func complete(
        _ claim: ClaimedPushDelivery,
        result: PushDeliveryResult,
        at: Date,
        retryAt: Date?
    ) async throws -> PushDeliveryCompletionResult {
        guard at.timeIntervalSince1970.isFinite,
              retryAt.map({ $0.timeIntervalSince1970.isFinite }) ?? true else {
            throw PushContractError.invalidDate
        }
        // The silent quiet-hours wake-up (see `claimDue`) already recorded
        // `silent_sent = 1` atomically at claim time and never leased the
        // row, so there is nothing left to complete here: the row is exactly
        // as it was, still pending its own visible alert. Falling through to
        // the lease-matching logic below would just find `state != 'leased'`
        // and report a stale lease for a claim that was never a lease.
        guard claim.intent != .silentBackground else { return .applied }
        return try await database.writer.write { db in
            guard let row = try Row.fetchOne(
                db,
                sql: """
                    SELECT event_id, installation_id, platform,
                           registration_revision, state, lease_id, expires_at
                    FROM \(kind.deliveryTable) WHERE delivery_id = ?
                    """,
                arguments: [claim.deliveryID]
            ) else { return .staleLease }
            let leaseID: String? = row["lease_id"]
            guard row["state"] as String == "leased",
                  leaseID == claim.leaseID.uuidString.lowercased(),
                  row["event_id"] as String == claim.eventID,
                  row["installation_id"] as String == claim.installationID,
                  row["platform"] as String == claim.platform.rawValue,
                  row["registration_revision"] as Int == claim.registrationRevision else {
                return .staleLease
            }

            let expiresAt = Date(timeIntervalSince1970: row["expires_at"] as Double)
            if at >= expiresAt {
                try transition(
                    claim: claim,
                    state: .cancelled,
                    dueAt: nil,
                    completedAt: at,
                    failureKind: "expired",
                    failureReason: "notification_expired",
                    kind: kind, in: db
                )
                return db.changesCount == 1 ? .applied : .staleLease
            }

            switch result {
            case .accepted:
                try transition(
                    claim: claim,
                    state: .accepted,
                    dueAt: nil,
                    completedAt: at,
                    failureKind: nil,
                    failureReason: nil,
                    kind: kind, in: db
                )
            case .retryable(let reason, let providerRetryAfter):
                guard let dueAt = retryAt ?? providerRetryAfter,
                      dueAt > at else {
                    throw PushContractError.invalidDate
                }
                if dueAt >= expiresAt {
                    try transition(
                        claim: claim,
                        state: .cancelled,
                        dueAt: nil,
                        completedAt: at,
                        failureKind: "expired",
                        failureReason: "notification_expired",
                        kind: kind, in: db
                    )
                } else {
                    try transition(
                        claim: claim,
                        state: .retryWait,
                        dueAt: dueAt,
                        completedAt: nil,
                        failureKind: providerRetryAfter == nil
                            ? "transient" : "rate_limited",
                        failureReason: sanitizedFailureReason(reason),
                        kind: kind, in: db
                    )
                }
            case .invalidToken(let reason):
                try transition(
                    claim: claim,
                    state: .deadLetter,
                    dueAt: nil,
                    completedAt: at,
                    failureKind: "invalid_token",
                    failureReason: sanitizedFailureReason(reason),
                    kind: kind, in: db
                )
                guard db.changesCount == 1 else { return .staleLease }
                try db.execute(
                    sql: """
                        UPDATE device_push_registration
                        SET enabled = 0, revision = revision + 1,
                            disabled_reason = ?, updated_at = ?
                        WHERE installation_id = ? AND platform = ?
                          AND revision = ? AND token = ?
                    """,
                    arguments: [
                        PushDisabledReason.apnsInvalidToken.rawValue,
                        at.timeIntervalSince1970,
                        claim.installationID,
                        claim.platform.rawValue,
                        claim.registrationRevision,
                        claim.token.bytes
                    ]
                )
                return .applied
            case .permanentFailure(let reason):
                try transition(
                    claim: claim,
                    state: .deadLetter,
                    dueAt: nil,
                    completedAt: at,
                    failureKind: "permanent",
                    failureReason: sanitizedFailureReason(reason),
                    kind: kind, in: db
                )
            }
            return db.changesCount == 1 ? .applied : .staleLease
        }
    }
}

private func cancelExpiredAndStaleDeliveries(
    at: Date,
    kind: SQLiteNotificationEventKind,
    in db: Database
) throws {
    if let preference = kind.optOutPreferenceColumn {
        // Opt-out cancels only this kind, including retry/expired leases. The
        // immutable inbox receipt and sibling notification kinds remain intact.
        try db.execute(sql: """
            UPDATE \(kind.deliveryTable)
            SET state = 'cancelled', lease_id = NULL, lease_expires_at = NULL, completed_at = ?,
                failure_kind = 'permanent', failure_reason = 'preference_disabled'
            WHERE state IN ('pending', 'retry_wait', 'leased')
              AND EXISTS (SELECT 1 FROM notification_preference preference
                  WHERE preference.user_id = \(kind.deliveryTable).user_id
                    AND preference.singleton_id = 1 AND preference.\(preference) = 0)
            """, arguments: [at.timeIntervalSince1970])
    }
    try db.execute(
        sql: """
            UPDATE \(kind.deliveryTable)
            SET state = 'cancelled', lease_id = NULL,
                lease_expires_at = NULL, completed_at = ?,
                failure_kind = 'expired', failure_reason = 'notification_expired'
            WHERE state IN ('pending', 'retry_wait', 'leased')
              AND expires_at <= ?
            """,
        arguments: [at.timeIntervalSince1970, at.timeIntervalSince1970]
    )
    try db.execute(
        sql: """
            UPDATE \(kind.deliveryTable)
            SET state = 'cancelled', lease_id = NULL,
                lease_expires_at = NULL, completed_at = ?,
                failure_kind = 'invalid_token',
                failure_reason = 'registration_superseded'
            WHERE state IN ('pending', 'retry_wait', 'leased')
              AND NOT EXISTS (
                SELECT 1 FROM device_push_registration registration
                WHERE registration.installation_id = \(kind.deliveryTable).installation_id
                  AND registration.platform = \(kind.deliveryTable).platform
                  AND registration.revision = \(kind.deliveryTable).registration_revision
                  AND registration.user_id = \(kind.deliveryTable).user_id
                  AND registration.enabled = 1
              )
            """,
        arguments: [at.timeIntervalSince1970]
    )
}

private func loadClaim(
    deliveryID: String,
    leaseID: UUID,
    kind: SQLiteNotificationEventKind,
    from db: Database,
    requireLeased: Bool = true,
    apnsIDOverride: UUID? = nil,
    intent: PushDeliveryIntent = .alert
) throws -> ClaimedPushDelivery {
    // This lookup runs inside `claimDue`'s cross-user sweep, so it has no
    // caller-asserted identity to check a predicate against. It reads the
    // claim's own owner off the delivery row (written by
    // `SQLiteWorkoutOutcomeFinalizer` at the same time as the row itself) and
    // uses that to fetch the matching outcome, rather than trusting the bare
    // `event_id` join to land on the right account by construction alone.
    //
    // `requireLeased: false` (the silent quiet-hours wake-up, see
    // `markSilentSentAndLoadClaim`) reads the same row without the
    // lease/state predicate: that claim never leases the row at all — its
    // "sent" bookkeeping is the `silent_sent` flag, set atomically in the
    // same write transaction — so requiring `state = 'leased'` here would
    // just never match.
    guard let row = try Row.fetchOne(
        db,
        sql: """
            SELECT delivery.event_id, delivery.installation_id,
                   delivery.platform, delivery.registration_revision,
                   delivery.apns_id, delivery.collapse_id,
                   delivery.attempts, delivery.expires_at, delivery.user_id,
                   \(kind == .levelUp ? "delivery.notification_id" : "NULL") AS notification_id,
                   event.finalized_at, registration.environment,
                   registration.topic, registration.token
            FROM \(kind.deliveryTable) delivery
            JOIN \(kind.eventTable) event
              ON event.event_id = delivery.event_id
             AND event.user_id = delivery.user_id
            JOIN device_push_registration registration
              ON registration.installation_id = delivery.installation_id
             AND registration.platform = delivery.platform
             AND registration.revision = delivery.registration_revision
             AND registration.user_id = delivery.user_id
             AND registration.enabled = 1
            WHERE delivery.delivery_id = ?
              \(requireLeased ? "AND delivery.state = 'leased' AND delivery.lease_id = ?" : "")
            """,
        arguments: requireLeased
            ? [deliveryID, leaseID.uuidString.lowercased()]
            : [deliveryID]
    ) else { throw PushContractError.unavailable }
    guard let platform = PushPlatform(rawValue: row["platform"] as String),
          let environment = PushEnvironment(rawValue: row["environment"] as String),
          row["topic"] as String == platform.topic,
          let token = try? PushToken(bytes: row["token"] as Data),
          let storedApnsID = UUID(uuidString: row["apns_id"] as String),
          let owner = try? UserID(row["user_id"] as String) else { throw PushContractError.unavailable }
    let presentation: WorkoutOutcomePresentationPayload
    let levelUpNotification: LevelUpNotificationPreview?
    var levelUpNotices: [LevelUpNotificationPreview] = []
    let diaryTierNotification: DiaryTierPushPayload?
    var planNudge: XPForecastNudgePushPayload?
    if kind == .levelUp {
        guard let notificationID: String = row["notification_id"],
              let stored = try readStoredWorkoutLevelUpNotice(eventID: row["event_id"],
                  notificationID: notificationID, for: owner, from: db) else { throw PushContractError.unavailable }
        (levelUpNotification, presentation) = stored
        levelUpNotices = try readStoredWorkoutLevelUpNotices(eventID: row["event_id"], for: owner, from: db)
        diaryTierNotification = nil
    } else if kind == .diaryTier {
        guard let stored = try readStoredDiaryTierNotice(eventID: row["event_id"], for: owner, from: db)
        else { throw PushContractError.unavailable }
        presentation = stored.presentation
        diaryTierNotification = stored.payload
        levelUpNotification = nil
    } else if kind == .planNudge {
        guard let stored = try readStoredXPForecastNudge(eventID: row["event_id"], for: owner, from: db)
        else { throw PushContractError.unavailable }
        presentation = stored.presentation
        planNudge = stored.payload
        levelUpNotification = nil
        diaryTierNotification = nil
    } else {
        guard let stored = try readNotificationPresentation(kind: kind, eventID: row["event_id"],
            for: owner, from: db) else { throw PushContractError.unavailable }
        presentation = stored
        levelUpNotification = nil
        diaryTierNotification = nil
    }

    return ClaimedPushDelivery(
        deliveryID: deliveryID,
        eventID: row["event_id"],
        installationID: row["installation_id"],
        platform: platform,
        environment: environment,
        topic: row["topic"],
        token: token,
        registrationRevision: row["registration_revision"],
        // The silent wake-up never touches the row's own immutable
        // `apns_id` (reserved for the eventual visible alert); it is given a
        // fresh identity instead, generated by the same lease-ID generator.
        apnsID: apnsIDOverride ?? storedApnsID,
        collapseID: row["collapse_id"],
        presentation: presentation,
        terminalAt: Date(timeIntervalSince1970: row["finalized_at"]),
        expiresAt: Date(timeIntervalSince1970: row["expires_at"]),
        leaseID: leaseID,
        attempt: row["attempts"],
        levelUpNotification: levelUpNotification,
        levelUpNotices: levelUpNotices,
        diaryTierNotification: diaryTierNotification,
        planNudge: planNudge,
        intent: intent,
        owner: owner
    )
}

/// D4 follow-up (Ollie, 25 Sep): the silent quiet-hours wake-up. Flips
/// `silent_sent` from 0 to 1 for this row — idempotent across the poll
/// loop's repeated passes over the same held delivery — and, only on that
/// first flip, loads a claim for it tagged `.silentBackground`. Returns nil
/// once already sent, so `claimDue` adds nothing further for this row until
/// it is released at 06:00.
private func markSilentSentAndLoadClaim(
    deliveryID: String,
    leaseIDGenerator: @Sendable () -> UUID,
    kind: SQLiteNotificationEventKind,
    from db: Database
) throws -> ClaimedPushDelivery? {
    try db.execute(sql: """
        UPDATE \(kind.deliveryTable) SET silent_sent = 1
        WHERE delivery_id = ? AND silent_sent = 0
        """, arguments: [deliveryID])
    guard db.changesCount == 1 else { return nil }
    return try loadClaim(
        deliveryID: deliveryID,
        leaseID: leaseIDGenerator(),
        kind: kind,
        from: db,
        requireLeased: false,
        apnsIDOverride: leaseIDGenerator(),
        intent: .silentBackground
    )
}

private func transition(
    claim: ClaimedPushDelivery,
    state: PushDeliveryState,
    dueAt: Date?,
    completedAt: Date?,
    failureKind: String?,
    failureReason: String?,
    kind: SQLiteNotificationEventKind,
    in db: Database
) throws {
    try db.execute(
        sql: """
            UPDATE \(kind.deliveryTable)
            SET state = ?, due_at = COALESCE(?, due_at),
                lease_id = NULL, lease_expires_at = NULL,
                completed_at = ?, provider_status = NULL,
                failure_kind = ?, failure_reason = ?
            WHERE delivery_id = ? AND state = 'leased' AND lease_id = ?
              AND registration_revision = ?
            """,
        arguments: [
            state.rawValue,
            dueAt?.timeIntervalSince1970,
            completedAt?.timeIntervalSince1970,
            failureKind,
            failureReason,
            claim.deliveryID,
            claim.leaseID.uuidString.lowercased(),
            claim.registrationRevision
        ]
    )
}

private func sanitizedFailureReason(_ value: String) -> String {
    let replaced = String(value.unicodeScalars.map { scalar in
        scalar.value < 0x20 || scalar.value == 0x7F ? " " : Character(String(scalar))
    })
    let collapsed = replaced.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    let source = collapsed.isEmpty ? "provider_failure" : collapsed
    var result = ""
    for character in source {
        let candidate = result + String(character)
        guard candidate.utf8.count <= 256 else { break }
        result = candidate
    }
    return result.isEmpty ? "provider_failure" : result
}

private func readNotificationPresentation(kind: SQLiteNotificationEventKind, eventID: String,
                                           for user: UserID, from db: Database) throws -> WorkoutOutcomePresentationPayload? {
    switch kind {
    case .workout: return try readStoredWorkoutOutcome(eventID: eventID, for: user, from: db)?.presentation
    case .correction: return try readStoredCorrection(eventID: eventID, for: user, from: db)?.presentation
    case .levelUp: throw PushContractError.unavailable
    case .decayDigest: return try readStoredDecayDigest(eventID: eventID, for: user, from: db)?.presentation
    case .bonusWeekend: return try readStoredBonusWeekendNotice(eventID: eventID, for: user, from: db)
    case .visitorArrival: return try readStoredVisitorArrival(eventID: eventID, for: user, from: db)
    case .equipmentFound: return try readStoredEquipmentDiscoveryPresentation(eventID: eventID, for: user, from: db)
    // Handled specially in `loadClaim`, which also needs the `"ironroad"`
    // custom payload `readStoredDiaryTierNotice` returns alongside the
    // presentation; never reached in practice.
    case .diaryTier, .planNudge: throw PushContractError.unavailable
    }
}
