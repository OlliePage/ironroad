import Foundation
import GRDB
import IronroadCore
import IronroadServer

enum SQLiteNotificationEventKind: Sendable {
    case workout, correction, levelUp, decayDigest, visitorArrival, equipmentFound
    var deliveryTable: String {
        switch self {
        case .workout: "push_delivery"
        case .correction: "correction_push_delivery"
        case .levelUp: "level_up_push_delivery"
        case .decayDigest: "decay_digest_push_delivery"
        case .visitorArrival: "random_event_push_delivery"
        case .equipmentFound: "equipment_discovery_push_delivery"
        }
    }
    var eventTable: String {
        switch self {
        case .correction: "correction_event"
        case .decayDigest: "decay_digest_event"
        case .visitorArrival: "random_event_arrival_notice"
        case .equipmentFound: "equipment_discovery_notice"
        case .workout, .levelUp: "game_event"
        }
    }
    /// The switch whose opt-out cancels this kind's queued deliveries before
    /// they are sent. The other kinds check their switch only when queueing.
    var optOutPreferenceColumn: String? {
        switch self {
        case .decayDigest: "decay_warnings"
        case .visitorArrival: "bonus_events"
        case .equipmentFound: "loot_ready"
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
            let noticeJoin = kind == .levelUp ? """
                JOIN workout_level_up_notice notice ON notice.notification_id = delivery.notification_id
                    AND notice.event_id = delivery.event_id AND notice.user_id = delivery.user_id
                """ : ""
            // Stats order for the skills, then the Fitness headline last.
            let skillCases = LevelUpSubject.allCases.enumerated().map { "WHEN '\($0.element.rawValue)' THEN \($0.offset)" }.joined(separator: " ")
            let noticeOrder = kind == .levelUp ? """
                delivery.event_id ASC, CASE notice.skill \(skillCases) END ASC,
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
            for _ in 0..<maxPasses where claims.count < limit {
                let remaining = limit - claims.count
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
                        SELECT delivery.delivery_id, registration.time_zone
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
                                 delivery.delivery_id ASC
                        LIMIT ?
                        """,
                    arguments: StatementArguments(arguments)
                )
                if candidates.isEmpty { break }

                for candidate in candidates {
                    let deliveryID: String = candidate["delivery_id"]
                    let timeZoneIdentifier: String = candidate["time_zone"]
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
                        continue
                    }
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
                            updated_at = ?
                        WHERE installation_id = ? AND platform = ?
                          AND revision = ? AND token = ?
                    """,
                    arguments: [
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
    from db: Database
) throws -> ClaimedPushDelivery {
    // This lookup runs inside `claimDue`'s cross-user sweep, so it has no
    // caller-asserted identity to check a predicate against. It reads the
    // claim's own owner off the delivery row (written by
    // `SQLiteWorkoutOutcomeFinalizer` at the same time as the row itself) and
    // uses that to fetch the matching outcome, rather than trusting the bare
    // `event_id` join to land on the right account by construction alone.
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
            WHERE delivery.delivery_id = ? AND delivery.state = 'leased'
              AND delivery.lease_id = ?
            """,
        arguments: [deliveryID, leaseID.uuidString.lowercased()]
    ) else { throw PushContractError.unavailable }
    guard let platform = PushPlatform(rawValue: row["platform"] as String),
          let environment = PushEnvironment(rawValue: row["environment"] as String),
          row["topic"] as String == platform.topic,
          let token = try? PushToken(bytes: row["token"] as Data),
          let apnsID = UUID(uuidString: row["apns_id"] as String),
          let owner = try? UserID(row["user_id"] as String) else { throw PushContractError.unavailable }
    let presentation: WorkoutOutcomePresentationPayload
    let levelUpNotification: LevelUpNotificationPreview?
    if kind == .levelUp {
        guard let notificationID: String = row["notification_id"],
              let stored = try readStoredWorkoutLevelUpNotice(eventID: row["event_id"],
                  notificationID: notificationID, for: owner, from: db) else { throw PushContractError.unavailable }
        (levelUpNotification, presentation) = stored
    } else {
        guard let stored = try readNotificationPresentation(kind: kind, eventID: row["event_id"],
            for: owner, from: db) else { throw PushContractError.unavailable }
        presentation = stored
        levelUpNotification = nil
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
        apnsID: apnsID,
        collapseID: row["collapse_id"],
        presentation: presentation,
        terminalAt: Date(timeIntervalSince1970: row["finalized_at"]),
        expiresAt: Date(timeIntervalSince1970: row["expires_at"]),
        leaseID: leaseID,
        attempt: row["attempts"],
        levelUpNotification: levelUpNotification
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
    case .visitorArrival: return try readStoredVisitorArrival(eventID: eventID, for: user, from: db)
    case .equipmentFound: return try readStoredEquipmentDiscoveryPresentation(eventID: eventID, for: user, from: db)
    }
}
