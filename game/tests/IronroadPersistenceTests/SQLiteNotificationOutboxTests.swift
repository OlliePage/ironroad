import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing

@testable import IronroadPersistence

@Suite("SQLite legacy notification outbox")
struct SQLiteNotificationOutboxTests {
    private let installationID = "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa"
    private let terminalAt = Date(timeIntervalSince1970: 30_000)

    @Test("Claims are due-ordered, bounded, non-overlapping, and rehydrate frozen copy")
    func dueOrderingConcurrencyAndPresentationJoin() async throws {
        let database = try IronroadDatabase.inMemory()
        _ = try await register(database: database)
        let firstID = "evt_abababababababababababababababab"
        let secondID = "evt_cdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcd"
        try await seedDelivery(
            database: database,
            workoutID: "outbox-first",
            eventID: firstID,
            deliveryID: "delivery-first",
            finalizedAt: terminalAt
        )
        try await seedDelivery(
            database: database,
            workoutID: "outbox-second",
            eventID: secondID,
            deliveryID: "delivery-second",
            finalizedAt: terminalAt.addingTimeInterval(1)
        )
        let firstLease = UUID(uuidString: "11111111-1111-1111-1111-111111111111")!
        let store = SQLiteNotificationOutbox(
            database: database,
            leaseIDGenerator: { firstLease }
        )
        let firstBatch = try await store.claimDue(
            at: terminalAt.addingTimeInterval(1),
            limit: 1,
            leaseTTL: 30
        )
        let first = try #require(firstBatch.first)
        #expect(firstBatch.count == 1)
        #expect(first.eventID == firstID)
        #expect(first.presentation.title == "Level up!")
        #expect(first.presentation.body.contains("120 XP earned"))
        let expectedToken = try PushToken(hexadecimal: "01020304")
        #expect(first.token == expectedToken)
        #expect(first.environment == .sandbox)
        #expect(first.topic == PushPlatform.ios.topic)
        #expect(first.attempt == 1)

        let secondLease = UUID(uuidString: "22222222-2222-2222-2222-222222222222")!
        let other = SQLiteNotificationOutbox(
            database: database,
            leaseIDGenerator: { secondLease }
        )
        async let left = store.claimDue(
            at: terminalAt.addingTimeInterval(1),
            limit: 2,
            leaseTTL: 30
        )
        async let right = other.claimDue(
            at: terminalAt.addingTimeInterval(1),
            limit: 2,
            leaseTTL: 30
        )
        let concurrent = try await left + right
        #expect(concurrent.map(\.deliveryID) == ["delivery-second"])

        let columns: [String] = try await database.writer.read { db in
            try String.fetchAll(db, sql: "SELECT name FROM pragma_table_info('push_delivery')")
        }
        #expect(!columns.contains("title"))
        #expect(!columns.contains("body"))
        await #expect(throws: PushContractError.invalidDate) {
            try await store.claimDue(at: terminalAt, limit: 0, leaseTTL: 30)
        }
    }

    @Test("An expired lease is reclaimed after reopen and stale workers cannot complete it")
    func testStaleWorkerCannotMarkReclaimedDeliveryAccepted() async throws {
        let path = NSTemporaryDirectory() + "outbox-reclaim-\(UUID().uuidString).sqlite"
        defer { try? FileManager.default.removeItem(atPath: path) }
        let database = try IronroadDatabase(path: path)
        _ = try await register(database: database)
        try await seedDelivery(
            database: database,
            workoutID: "outbox-reclaim",
            eventID: "evt_12121212121212121212121212121212",
            deliveryID: "delivery-reclaim",
            finalizedAt: terminalAt
        )
        let oldStore = SQLiteNotificationOutbox(
            database: database,
            leaseIDGenerator: {
                UUID(uuidString: "33333333-3333-3333-3333-333333333333")!
            }
        )
        let old = try #require(try await oldStore.claimDue(
            at: terminalAt,
            limit: 20,
            leaseTTL: 30
        ).first)
        #expect(try await oldStore.claimDue(
            at: terminalAt.addingTimeInterval(29),
            limit: 20,
            leaseTTL: 30
        ).isEmpty)

        let reopenedDatabase = try IronroadDatabase(path: path)
        let reopened = SQLiteNotificationOutbox(
            database: reopenedDatabase,
            leaseIDGenerator: {
                UUID(uuidString: "44444444-4444-4444-4444-444444444444")!
            }
        )
        let reclaimed = try #require(try await reopened.claimDue(
            at: terminalAt.addingTimeInterval(30),
            limit: 20,
            leaseTTL: 30
        ).first)
        #expect(reclaimed.attempt == 2)
        #expect(reclaimed.leaseID != old.leaseID)
        #expect(try await oldStore.complete(
            old,
            result: .accepted,
            at: terminalAt.addingTimeInterval(31),
            retryAt: nil
        ) == .staleLease)
        #expect(try await reopened.complete(
            reclaimed,
            result: .accepted,
            at: terminalAt.addingTimeInterval(31),
            retryAt: nil
        ) == .applied)
        let state = try await reopenedDatabase.writer.read { db in
            try SQLiteTestRowSnapshot.fetchOne(
                db,
                sql: "SELECT state, attempts FROM push_delivery WHERE delivery_id = 'delivery-reclaim'"
            )
        }
        #expect(state?["state"] as String? == "accepted")
        #expect(state?["attempts"] as Int? == 2)
    }

    @Test("Retry, permanent failure, and expiry follow the durable state machine")
    func completionStatesAndExpiry() async throws {
        let database = try IronroadDatabase.inMemory()
        _ = try await register(database: database)
        try await seedDelivery(
            database: database,
            workoutID: "outbox-retry",
            eventID: "evt_34343434343434343434343434343434",
            deliveryID: "delivery-retry",
            finalizedAt: terminalAt
        )
        let store = SQLiteNotificationOutbox(database: database)
        let first = try #require(try await store.claimDue(
            at: terminalAt,
            limit: 20,
            leaseTTL: 30
        ).first)
        let retryAt = terminalAt.addingTimeInterval(10)
        #expect(try await store.complete(
            first,
            result: .retryable(reason: "temporary\nprovider failure", retryAfter: nil),
            at: terminalAt.addingTimeInterval(1),
            retryAt: retryAt
        ) == .applied)
        #expect(try await store.claimDue(
            at: retryAt.addingTimeInterval(-0.001),
            limit: 20,
            leaseTTL: 30
        ).isEmpty)
        let retry = try #require(try await store.claimDue(
            at: retryAt,
            limit: 20,
            leaseTTL: 30
        ).first)
        #expect(retry.attempt == 2)
        #expect(try await store.complete(
            retry,
            result: .permanentFailure(reason: "bad request"),
            at: retryAt.addingTimeInterval(1),
            retryAt: nil
        ) == .applied)
        let terminal = try await database.writer.read { db in
            try SQLiteTestRowSnapshot.fetchOne(
                db,
                sql: "SELECT state, failure_kind, failure_reason FROM push_delivery"
            )
        }
        #expect(terminal?["state"] as String? == "dead_letter")
        #expect(terminal?["failure_kind"] as String? == "permanent")
        #expect(terminal?["failure_reason"] as String? == "bad request")

        // A second event left unclaimed until its terminal-time expiry is
        // cancelled and can never be leased.
        try await seedDelivery(
            database: database,
            workoutID: "outbox-expired",
            eventID: "evt_56565656565656565656565656565656",
            deliveryID: "delivery-expired",
            finalizedAt: terminalAt.addingTimeInterval(2)
        )
        #expect(try await store.claimDue(
            at: terminalAt.addingTimeInterval(2 + 86_400),
            limit: 20,
            leaseTTL: 30
        ).isEmpty)
        let expiredState: String? = try await database.writer.read { db in
            try String.fetchOne(
                db,
                sql: "SELECT state FROM push_delivery WHERE delivery_id = 'delivery-expired'"
            )
        }
        #expect(expiredState == "cancelled")
    }

    @Test("An old invalid-token response cannot disable a rotated registration")
    func testOld410CannotDisableNewTokenRevision() async throws {
        let database = try IronroadDatabase.inMemory()
        let registrationStore = try await register(database: database)
        try await seedDelivery(
            database: database,
            workoutID: "outbox-token-race",
            eventID: "evt_78787878787878787878787878787878",
            deliveryID: "delivery-token-race",
            finalizedAt: terminalAt
        )
        let outbox = SQLiteNotificationOutbox(database: database)
        let oldClaim = try #require(try await outbox.claimDue(
            at: terminalAt,
            limit: 20,
            leaseTTL: 30
        ).first)
        let newToken = try PushToken(hexadecimal: "aabbccdd")
        guard case .updated(let rotated) = try await registrationStore.register(
            installationID: installationID,
            platform: .ios,
            environment: .sandbox,
            token: newToken,
            expectedRevision: 1,
            appVersion: "2",
            at: terminalAt.addingTimeInterval(1),
            for: .owner
        ) else {
            Issue.record("Registration did not rotate")
            return
        }
        #expect(rotated.revision == 2)
        #expect(try await outbox.complete(
            oldClaim,
            result: .invalidToken(reason: "Unregistered"),
            at: terminalAt.addingTimeInterval(2),
            retryAt: nil
        ) == .applied)
        let current: DevicePushRegistration? = try await database.writer.read { db in
            try readPushRegistration(
                installationID: installationID,
                platform: .ios,
                for: .owner,
                from: db
            )
        }
        #expect(current?.revision == 2)
        #expect(current?.token == newToken)
        #expect(current?.enabled == true)
        #expect(current?.disabledReason == nil)
    }

    @Test("An invalid-token answer switches the registration off and records why; registering again clears it")
    func invalidTokenRecordsItsReason() async throws {
        let database = try IronroadDatabase.inMemory()
        let registrations = try await register(database: database)
        try await seedDelivery(
            database: database,
            workoutID: "outbox-invalid-token",
            eventID: "evt_89898989898989898989898989898989",
            deliveryID: "delivery-invalid-token",
            finalizedAt: terminalAt
        )
        let outbox = SQLiteNotificationOutbox(database: database)
        let claim = try #require(try await outbox.claimDue(
            at: terminalAt,
            limit: 20,
            leaseTTL: 30
        ).first)
        #expect(try await outbox.complete(
            claim,
            result: .invalidToken(reason: "Unregistered"),
            at: terminalAt.addingTimeInterval(1),
            retryAt: nil
        ) == .applied)
        let stored = try await database.writer.read { db in
            try SQLiteTestRowSnapshot.fetchOne(
                db,
                sql: "SELECT enabled, revision, disabled_reason FROM device_push_registration"
            )
        }
        #expect(stored?["enabled"] as Int? == 0)
        #expect(stored?["revision"] as Int? == 2)
        #expect(stored?.optional("disabled_reason") as String? == "apns_invalid_token")
        #expect(try await registrations.status(installationID: installationID, platform: .ios, for: .owner)
            == DevicePushStatusPayload(
                enabled: false, revision: 2, environment: .sandbox, disabledReason: .apnsInvalidToken))

        guard case .updated(let revived) = try await registrations.register(
            installationID: installationID,
            platform: .ios,
            environment: .sandbox,
            token: claim.token,
            expectedRevision: 2,
            appVersion: "1",
            at: terminalAt.addingTimeInterval(2),
            for: .owner
        ) else {
            Issue.record("Registration was not revived")
            return
        }
        #expect(revived.enabled && revived.disabledReason == nil)
        #expect(try await registrations.status(installationID: installationID, platform: .ios, for: .owner)
            == DevicePushStatusPayload(
                enabled: true, revision: 3, environment: .sandbox, disabledReason: nil))
    }

    @Test("A pending delivery reopens with its exact frozen presentation")
    func testPendingDeliverySurvivesDatabaseReopenWithFrozenPresentation() async throws {
        let path = NSTemporaryDirectory()
            + "outbox-pending-reopen-\(UUID().uuidString).sqlite"
        defer { try? FileManager.default.removeItem(atPath: path) }
        let database = try IronroadDatabase(path: path)
        _ = try await register(database: database)
        let eventID = "evt_90909090909090909090909090909090"
        try await seedDelivery(
            database: database,
            workoutID: "outbox-pending-reopen",
            eventID: eventID,
            deliveryID: "delivery-pending-reopen",
            finalizedAt: terminalAt
        )

        let reopened = try IronroadDatabase(path: path)
        let claim = try #require(try await SQLiteNotificationOutbox(
            database: reopened
        ).claimDue(at: terminalAt, limit: 20, leaseTTL: 30).first)
        #expect(claim.eventID == eventID)
        #expect(claim.presentation.title == "Level up!")
        #expect(claim.presentation.body.contains("120 XP earned"))
        #expect(claim.presentation.categoryIdentifier == .levelUp)
    }

    @Test("Transient backoff due time and frozen copy survive database reopen")
    func testTransientFailureUsesPinnedBackoffAndSurvivesRestart() async throws {
        let path = NSTemporaryDirectory()
            + "outbox-retry-reopen-\(UUID().uuidString).sqlite"
        defer { try? FileManager.default.removeItem(atPath: path) }
        let database = try IronroadDatabase(path: path)
        _ = try await register(database: database)
        try await seedDelivery(
            database: database,
            workoutID: "outbox-retry-reopen",
            eventID: "evt_91919191919191919191919191919191",
            deliveryID: "delivery-retry-reopen",
            finalizedAt: terminalAt
        )
        let original = SQLiteNotificationOutbox(database: database)
        let claim = try #require(try await original.claimDue(
            at: terminalAt,
            limit: 20,
            leaseTTL: 30
        ).first)
        let completedAt = terminalAt.addingTimeInterval(1)
        let retryAt = PushRetryPolicy(jitter: { 0 }).retryDate(
            after: completedAt,
            attempt: claim.attempt
        )
        #expect(retryAt == completedAt.addingTimeInterval(2.5))
        #expect(try await original.complete(
            claim,
            result: .retryable(reason: "apns_transient", retryAfter: nil),
            at: completedAt,
            retryAt: retryAt
        ) == .applied)

        let reopened = SQLiteNotificationOutbox(
            database: try IronroadDatabase(path: path)
        )
        #expect(try await reopened.claimDue(
            at: retryAt.addingTimeInterval(-0.001),
            limit: 20,
            leaseTTL: 30
        ).isEmpty)
        let retried = try #require(try await reopened.claimDue(
            at: retryAt,
            limit: 20,
            leaseTTL: 30
        ).first)
        #expect(retried.attempt == 2)
        #expect(retried.presentation == claim.presentation)
        #expect(retried.apnsID == claim.apnsID)
        #expect(retried.collapseID == claim.collapseID)
    }

    // MARK: - D4, quiet hours

    /// Builds the `Date` for a wall-clock instant in `timeZoneIdentifier`,
    /// so a fixture is stated the way Ollie's rule is stated ("22:30
    /// local"), with Foundation's real tz database — the same one
    /// `QuietHours.isHeld` reads — doing the local/UTC conversion, DST
    /// included.
    private static func localDate(
        year: Int, month: Int, day: Int, hour: Int, minute: Int = 0,
        timeZoneIdentifier: String
    ) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: timeZoneIdentifier)!
        return calendar.date(from: DateComponents(
            year: year, month: month, day: day, hour: hour, minute: minute
        ))!
    }

    @Test("Quiet hours hold a push from 22:00 to 06:00 local, then release it at 06:00")
    func quietHoursHoldsAndReleasesAtSixLocal() async throws {
        let database = try IronroadDatabase.inMemory()
        _ = try await register(database: database)
        // January: Europe/London is on GMT, so this fixture is not
        // incidentally exercising DST — that is covered separately below.
        let dueAt = Self.localDate(
            year: 2026, month: 1, day: 15, hour: 22, minute: 30,
            timeZoneIdentifier: "Europe/London"
        )
        try await seedDelivery(
            database: database,
            workoutID: "outbox-quiet-hours",
            eventID: "evt_11111111111111111111111111111111",
            deliveryID: "delivery-quiet-hours",
            finalizedAt: dueAt
        )
        let store = SQLiteNotificationOutbox(database: database)

        // Due, but 22:30 local: the visible alert is held — but (Ollie, 25
        // Sep, "things inside the app ignore quiet hours") one immediate
        // silent wake-up fires right away, so an open or backgrounded app
        // can already fetch and react.
        let silentBatch = try await store.claimDue(at: dueAt, limit: 20, leaseTTL: 30)
        let silent = try #require(silentBatch.first)
        #expect(silentBatch.count == 1)
        #expect(silent.deliveryID == "delivery-quiet-hours")
        #expect(silent.intent == .silentBackground)
        // Still held one minute before 06:00, and the silent wake-up already
        // fired once (idempotent): nothing further until the alert itself.
        #expect(try await store.claimDue(
            at: Self.localDate(
                year: 2026, month: 1, day: 16, hour: 5, minute: 59,
                timeZoneIdentifier: "Europe/London"
            ),
            limit: 20, leaseTTL: 30
        ).isEmpty)

        let released = try #require(try await store.claimDue(
            at: Self.localDate(
                year: 2026, month: 1, day: 16, hour: 6, minute: 0,
                timeZoneIdentifier: "Europe/London"
            ),
            limit: 20, leaseTTL: 30
        ).first)
        #expect(released.deliveryID == "delivery-quiet-hours")
        #expect(released.intent == .alert)
        // Held, not retried: this is the delivery's first attempt at the
        // visible alert (the silent wake-up above never leases the row).
        #expect(released.attempt == 1)
    }

    @Test("Several notifications held overnight are delivered as separate pushes at 06:00, due-ordered, never merged")
    func heldOvernightItemsAreDeliveredSeparatelyAndInOrder() async throws {
        let database = try IronroadDatabase.inMemory()
        _ = try await register(database: database)
        let firstDueAt = Self.localDate(
            year: 2026, month: 1, day: 15, hour: 23, minute: 0,
            timeZoneIdentifier: "Europe/London"
        )
        let secondDueAt = Self.localDate(
            year: 2026, month: 1, day: 16, hour: 2, minute: 0,
            timeZoneIdentifier: "Europe/London"
        )
        try await seedDelivery(
            database: database,
            workoutID: "outbox-overnight-1",
            eventID: "evt_22222222222222222222222222222222",
            deliveryID: "delivery-overnight-1",
            finalizedAt: firstDueAt
        )
        try await seedDelivery(
            database: database,
            workoutID: "outbox-overnight-2",
            eventID: "evt_33333333333333333333333333333333",
            deliveryID: "delivery-overnight-2",
            finalizedAt: secondDueAt
        )
        let store = SQLiteNotificationOutbox(database: database)
        // Both are due and both are held: 02:30 local must not release
        // either visible alert. Without the quiet-hours filter this claims
        // them, so this pins that the hold is what is producing the result
        // below, not something else (e.g. `due_at` not yet reached). Each
        // does send its own immediate silent wake-up, due-ordered, exactly
        // once.
        let twoThirty = Self.localDate(
            year: 2026, month: 1, day: 16, hour: 2, minute: 30,
            timeZoneIdentifier: "Europe/London"
        )
        let silentBatch = try await store.claimDue(at: twoThirty, limit: 20, leaseTTL: 30)
        #expect(silentBatch.map(\.deliveryID) == ["delivery-overnight-1", "delivery-overnight-2"])
        #expect(silentBatch.allSatisfy { $0.intent == .silentBackground })
        // Both silent wake-ups already fired; nothing further before 06:00.
        #expect(try await store.claimDue(at: twoThirty.addingTimeInterval(60), limit: 20, leaseTTL: 30).isEmpty)

        let sixAM = Self.localDate(
            year: 2026, month: 1, day: 16, hour: 6, minute: 0,
            timeZoneIdentifier: "Europe/London"
        )
        let released = try await store.claimDue(at: sixAM, limit: 20, leaseTTL: 30)
        // Two ClaimedPushDelivery values, i.e. two visible-alert pushes: D4
        // holds each notification, it does not fold an overnight's worth
        // into one.
        #expect(released.map(\.deliveryID) == ["delivery-overnight-1", "delivery-overnight-2"])
        #expect(released.allSatisfy { $0.intent == .alert })
    }

    @Test("A held device's backlog cannot use up the batch and starve a due, non-held device sorted after it")
    func heldDeviceBacklogDoesNotStarveADueNonHeldDevice() async throws {
        let database = try IronroadDatabase.inMemory()
        _ = try await register(database: database)
        let dayInstallationID = "bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb"
        let dayStore = SQLiteDevicePushRegistrationStore(database: database)
        guard case .updated = try await dayStore.register(
            installationID: dayInstallationID,
            platform: .ios,
            environment: .sandbox,
            token: try PushToken(hexadecimal: "05060708"),
            expectedRevision: nil,
            appVersion: "1",
            at: Date(timeIntervalSince1970: 100),
            for: .owner
        ) else { throw PushContractError.unavailable }
        // At the instant used below (23:00 in Europe/London, January), Tokyo
        // reads 08:00 the next day: outside quiet hours.
        #expect(try await dayStore.updateTimeZone(
            installationID: dayInstallationID,
            platform: .ios,
            timeZoneIdentifier: "Asia/Tokyo",
            at: Date(timeIntervalSince1970: 100),
            for: .owner
        ) == .updated)

        let instant = Self.localDate(
            year: 2026, month: 1, day: 15, hour: 23, minute: 0,
            timeZoneIdentifier: "Europe/London"
        )
        // Three held (London) deliveries, all due strictly before the one
        // day-device delivery, so a `LIMIT 3` query sorted by due date picks
        // only these three.
        for index in 0..<3 {
            try await seedDelivery(
                database: database,
                workoutID: "outbox-held-\(index)",
                eventID: "evt_5555555555555555555555555555555\(index)",
                deliveryID: "delivery-held-\(index)",
                installationID: installationID,
                finalizedAt: instant.addingTimeInterval(TimeInterval(-600 + index * 60))
            )
        }
        try await seedDelivery(
            database: database,
            workoutID: "outbox-day-device",
            eventID: "evt_66666666666666666666666666666666",
            deliveryID: "delivery-day-device",
            installationID: dayInstallationID,
            finalizedAt: instant.addingTimeInterval(-60)
        )

        let store = SQLiteNotificationOutbox(database: database)
        // Limit smaller than the held backlog: the old, single-query
        // implementation would fill this batch entirely with the three held
        // rows (they are due earliest) and filter every one of them out,
        // returning nothing — even though the day-device row is due right
        // now and not held. Paging past the held rows must still find it.
        // Each held row also contributes its own immediate silent wake-up
        // (uncounted against `limit`, exactly so it cannot starve the
        // non-held device's visible alert the way the old bug did).
        let released = try await store.claimDue(at: instant, limit: 3, leaseTTL: 30)
        let dayClaim = try #require(released.first { $0.deliveryID == "delivery-day-device" })
        #expect(Set(released.map(\.deliveryID))
            == Set(["delivery-held-0", "delivery-held-1", "delivery-held-2", "delivery-day-device"]))
        #expect(dayClaim.intent == .alert)
        #expect(released.filter { $0.deliveryID != "delivery-day-device" }
            .allSatisfy { $0.intent == .silentBackground })
        // Finish it, exactly as the real push pipeline would moments later,
        // so the assertion below is about the untouched held rows only —
        // not about this one's 30-second lease having since expired.
        #expect(try await store.complete(
            dayClaim, result: .accepted, at: instant.addingTimeInterval(1), retryAt: nil
        ) == .applied)

        // The held rows are untouched (still pending, not leased) so the
        // normal 06:00 release still picks them up, as their own visible
        // alerts this time.
        let sixAM = Self.localDate(
            year: 2026, month: 1, day: 16, hour: 6, minute: 0,
            timeZoneIdentifier: "Europe/London"
        )
        let releasedAtSix = try await store.claimDue(at: sixAM, limit: 20, leaseTTL: 30)
        #expect(Set(releasedAtSix.map(\.deliveryID)) == Set(["delivery-held-0", "delivery-held-1", "delivery-held-2"]))
        #expect(releasedAtSix.allSatisfy { $0.intent == .alert })
    }

    @Test("A device's zone reported mid-hold is read fresh, taking effect on the very next poll")
    func timeZoneChangeMidHoldTakesEffectImmediately() async throws {
        let database = try IronroadDatabase.inMemory()
        let registrationStore = try await register(database: database)
        let dueAt = Self.localDate(
            year: 2026, month: 1, day: 15, hour: 23, minute: 0,
            timeZoneIdentifier: "Europe/London"
        )
        try await seedDelivery(
            database: database,
            workoutID: "outbox-tz-change",
            eventID: "evt_44444444444444444444444444444444",
            deliveryID: "delivery-tz-change",
            finalizedAt: dueAt
        )
        let store = SQLiteNotificationOutbox(database: database)

        // 23:00 in London: the visible alert is held, but its one immediate
        // silent wake-up still fires.
        let silentBatch = try await store.claimDue(at: dueAt, limit: 20, leaseTTL: 30)
        #expect(silentBatch.map(\.deliveryID) == ["delivery-tz-change"])
        #expect(silentBatch.allSatisfy { $0.intent == .silentBackground })

        // The phone travels and reports a new zone where this exact instant
        // reads as morning. `updateTimeZone`, never `register`, so the
        // pending delivery's `registration_revision` is untouched — a
        // revision bump here would cancel it outright
        // (`registration_superseded`), which this proves does not happen.
        #expect(try await registrationStore.updateTimeZone(
            installationID: installationID,
            platform: .ios,
            timeZoneIdentifier: "Asia/Tokyo",
            at: dueAt,
            for: .owner
        ) == .updated)

        let released = try #require(try await store.claimDue(
            at: dueAt, limit: 20, leaseTTL: 30
        ).first)
        #expect(released.deliveryID == "delivery-tz-change")
        #expect(released.intent == .alert)
    }

    @Test("Quiet hours track wall-clock time across a DST change, not a fixed UTC offset")
    func dstDoesNotShiftTheWallClockWindow() throws {
        let zone = try #require(TimeZone(identifier: "Europe/London"))
        let winter = Self.localDate(
            year: 2026, month: 1, day: 15, hour: 22, minute: 30,
            timeZoneIdentifier: "Europe/London"
        )
        let summer = Self.localDate(
            year: 2026, month: 7, day: 15, hour: 22, minute: 30,
            timeZoneIdentifier: "Europe/London"
        )
        // The fixture must actually straddle a DST change, or the assertions
        // below would still pass with a fixed offset baked in by mistake.
        #expect(zone.secondsFromGMT(for: winter) != zone.secondsFromGMT(for: summer))
        #expect(QuietHours.isHeld(at: winter, timeZoneIdentifier: "Europe/London"))
        #expect(QuietHours.isHeld(at: summer, timeZoneIdentifier: "Europe/London"))
        #expect(!QuietHours.isHeld(
            at: Self.localDate(
                year: 2026, month: 7, day: 15, hour: 12, minute: 0,
                timeZoneIdentifier: "Europe/London"
            ),
            timeZoneIdentifier: "Europe/London"
        ))
    }

    /// `dstDoesNotShiftTheWallClockWindow` above only checks `QuietHours.isHeld`
    /// at the function level, in January against July — it never runs a
    /// held item's `claimDue` across an actual transition night, where the
    /// clocks change partway through the hold. UK clocks go back at 02:00
    /// BST → 01:00 GMT on 25 October 2026, so a delivery due at 22:30 the
    /// evening before is held across the transition itself, not just before
    /// or after it.
    @Test("Quiet hours hold and release correctly across an actual autumn DST transition night")
    func claimDueAcrossActualDSTTransitionNight() async throws {
        let database = try IronroadDatabase.inMemory()
        _ = try await register(database: database)
        let zone = try #require(TimeZone(identifier: "Europe/London"))
        let dueAt = Self.localDate(
            year: 2026, month: 10, day: 24, hour: 22, minute: 30,
            timeZoneIdentifier: "Europe/London"
        )
        let almostSix = Self.localDate(
            year: 2026, month: 10, day: 25, hour: 5, minute: 59,
            timeZoneIdentifier: "Europe/London"
        )
        let six = Self.localDate(
            year: 2026, month: 10, day: 25, hour: 6, minute: 0,
            timeZoneIdentifier: "Europe/London"
        )
        // The fixture must actually straddle the clocks-going-back
        // transition, or this is just `quietHoursHoldsAndReleasesAtSixLocal`
        // again with different numbers.
        #expect(zone.secondsFromGMT(for: dueAt) != zone.secondsFromGMT(for: six))

        try await seedDelivery(
            database: database,
            workoutID: "outbox-dst-transition",
            eventID: "evt_99999999999999999999999999999999",
            deliveryID: "delivery-dst-transition",
            finalizedAt: dueAt
        )
        let store = SQLiteNotificationOutbox(database: database)

        // Due, but 22:30 local the night before: the visible alert is held,
        // but its one immediate silent wake-up still fires.
        let silentBatch = try await store.claimDue(at: dueAt, limit: 20, leaseTTL: 30)
        #expect(silentBatch.map(\.deliveryID) == ["delivery-dst-transition"])
        #expect(silentBatch.allSatisfy { $0.intent == .silentBackground })
        // Still held one minute before 06:00 local, on the other side of
        // the transition from `dueAt`, and the wake-up already fired.
        #expect(try await store.claimDue(at: almostSix, limit: 20, leaseTTL: 30).isEmpty)

        let released = try #require(try await store.claimDue(
            at: six, limit: 20, leaseTTL: 30
        ).first)
        #expect(released.deliveryID == "delivery-dst-transition")
        #expect(released.intent == .alert)
        #expect(released.attempt == 1)
    }

    @Test("A held item already seen overnight still gets its 06:00 alert (Ollie, 25 Sep: only the pop-up waits)")
    func heldItemAlreadySeenOvernightStillGetsItsAlert() async throws {
        let database = try IronroadDatabase.inMemory()
        _ = try await register(database: database)
        let eventID = "evt_77777777777777777777777777777777"
        let dueAt = Self.localDate(
            year: 2026, month: 1, day: 15, hour: 23, minute: 0,
            timeZoneIdentifier: "Europe/London"
        )
        try await seedDelivery(
            database: database,
            workoutID: "outbox-seen-overnight",
            eventID: eventID,
            deliveryID: "delivery-seen-overnight",
            finalizedAt: dueAt
        )
        let store = SQLiteNotificationOutbox(database: database)

        // 23:00 local: held, but its silent wake-up fires — this is what
        // lets Ollie open the app and see the result before 06:00.
        let silentBatch = try await store.claimDue(at: dueAt, limit: 20, leaseTTL: 30)
        #expect(silentBatch.map(\.deliveryID) == ["delivery-seen-overnight"])

        // Ollie opens the app overnight and the result is marked seen. An
        // earlier revision dropped the 06:00 alert here instead of sending
        // it — an [ASSUMPTION] Ollie never confirmed, and its seen receipt
        // came from render hooks a background wake can now also trigger.
        // His actual rule is only that the *visible pop-up* waits until
        // 06:00, with no carve-out for one already opened overnight, so it
        // must still arrive.
        _ = try await SQLiteGameEventStore(database: database).markSeen(
            eventID: eventID, at: dueAt.addingTimeInterval(120), for: .owner
        )

        let sixAM = Self.localDate(
            year: 2026, month: 1, day: 16, hour: 6, minute: 0,
            timeZoneIdentifier: "Europe/London"
        )
        let released = try #require(try await store.claimDue(
            at: sixAM, limit: 20, leaseTTL: 30
        ).first)
        #expect(released.deliveryID == "delivery-seen-overnight")
        #expect(released.intent == .alert)
    }

    @Test("A same-day delivery that was never held ignores an event's seen receipt")
    func neverHeldDeliveryIgnoresSeenReceipt() async throws {
        let database = try IronroadDatabase.inMemory()
        _ = try await register(database: database)
        let eventID = "evt_88888888888888888888888888888888"
        // Daytime: never quiet-hours-held, so `silent_sent` never flips.
        let dueAt = Self.localDate(
            year: 2026, month: 1, day: 15, hour: 12, minute: 0,
            timeZoneIdentifier: "Europe/London"
        )
        try await seedDelivery(
            database: database,
            workoutID: "outbox-seen-same-day",
            eventID: eventID,
            deliveryID: "delivery-seen-same-day",
            finalizedAt: dueAt
        )
        // Seen before the outbox ever claims it at all — e.g. read from
        // another device's inbox first. Only the overnight-held backlog is
        // pruned by a seen receipt; a delivery that was never held sends its
        // alert exactly as it always has.
        _ = try await SQLiteGameEventStore(database: database).markSeen(
            eventID: eventID, at: dueAt.addingTimeInterval(60), for: .owner
        )
        let store = SQLiteNotificationOutbox(database: database)
        let released = try #require(try await store.claimDue(
            at: dueAt.addingTimeInterval(120), limit: 20, leaseTTL: 30
        ).first)
        #expect(released.deliveryID == "delivery-seen-same-day")
        #expect(released.intent == .alert)
    }

    @Test("A lease-expired alert whose held item already sent its silent wake-up reclaims normally and never blocks a due row behind it")
    func leaseExpiredAfterSilentWakeUpReclaimsWithoutStarvingOtherRows() async throws {
        // Regression for the review's should-fix #2 on the now-removed
        // seen-skip: it cancelled `pending`/`retry_wait` rows only, so a
        // `silent_sent = 1` row whose 06:00 lease then expired (crash or
        // restart before `complete`) was never terminaled or excluded and
        // was re-selected on every one of `claimDue`'s up-to-20 passes,
        // starving a due row sorted behind it. With the seen-skip gone this
        // row has no special case at all — it must simply reclaim like any
        // other expired lease, and the due row behind it must still get out
        // in the very first pass.
        let database = try IronroadDatabase.inMemory()
        _ = try await register(database: database)
        let heldEventID = "evt_00000000000000000000000000000009"
        let heldDueAt = Self.localDate(
            year: 2026, month: 1, day: 15, hour: 23, minute: 0,
            timeZoneIdentifier: "Europe/London"
        )
        try await seedDelivery(
            database: database,
            workoutID: "outbox-lease-expired-held",
            eventID: heldEventID,
            deliveryID: "delivery-lease-expired-held",
            finalizedAt: heldDueAt
        )
        let store = SQLiteNotificationOutbox(database: database)

        // 23:00 local: the silent wake-up fires, flipping `silent_sent`.
        let silentBatch = try await store.claimDue(at: heldDueAt, limit: 20, leaseTTL: 30)
        #expect(silentBatch.map(\.deliveryID) == ["delivery-lease-expired-held"])

        // 06:00: the visible alert is leased, but the worker then crashes
        // before calling `complete` — the lease is left to expire.
        let sixAM = Self.localDate(
            year: 2026, month: 1, day: 16, hour: 6, minute: 0,
            timeZoneIdentifier: "Europe/London"
        )
        let leased = try #require(try await store.claimDue(at: sixAM, limit: 20, leaseTTL: 30).first)
        #expect(leased.deliveryID == "delivery-lease-expired-held")

        // A second, unrelated delivery becomes due after the lease expires.
        let dueLaterAt = sixAM.addingTimeInterval(31)
        try await seedDelivery(
            database: database,
            workoutID: "outbox-due-behind",
            eventID: "evt_00000000000000000000000000000010",
            deliveryID: "delivery-due-behind",
            finalizedAt: dueLaterAt
        )

        // One pass, `limit: 1`: with the old bug this could spend every one
        // of its passes re-selecting the phantom lease-expired row without
        // ever reaching `delivery-due-behind`. It must instead reclaim the
        // expired lease immediately and, being fixed at `limit: 1`, return
        // just that one row on this call — never emptily loop or throw.
        let reclaimed = try #require(try await store.claimDue(
            at: dueLaterAt.addingTimeInterval(1), limit: 1, leaseTTL: 30
        ).first)
        #expect(reclaimed.deliveryID == "delivery-lease-expired-held")
        #expect(reclaimed.attempt == 2)

        // With that row now freshly leased (not expired), the next call
        // reaches the due row behind it in its very first pass.
        let next = try #require(try await store.claimDue(
            at: dueLaterAt.addingTimeInterval(2), limit: 1, leaseTTL: 30
        ).first)
        #expect(next.deliveryID == "delivery-due-behind")
    }

    private func register(
        database: IronroadDatabase
    ) async throws -> SQLiteDevicePushRegistrationStore {
        let store = SQLiteDevicePushRegistrationStore(database: database)
        guard case .updated = try await store.register(
            installationID: installationID,
            platform: .ios,
            environment: .sandbox,
            token: try PushToken(hexadecimal: "01020304"),
            expectedRevision: nil,
            appVersion: "1",
            at: Date(timeIntervalSince1970: 100),
            for: .owner
        ) else { throw PushContractError.unavailable }
        return store
    }

    private func seedDelivery(
        database: IronroadDatabase,
        workoutID: String,
        eventID: String,
        deliveryID: String,
        installationID: String? = nil,
        finalizedAt: Date
    ) async throws {
        try await NotificationPersistenceTestSupport.score(
            database: database,
            workoutID: workoutID,
            eventID: eventID
        )
        _ = try await NotificationPersistenceTestSupport.finalize(
            database: database,
            workoutID: workoutID,
            finalizedAt: finalizedAt,
            deliveryCreationEnabled: false
        )
        let resolvedInstallationID = installationID ?? self.installationID
        // Grandfathered aggregate rows remain sendable after v36. New finals
        // use the per-skill queue; this suite deliberately exercises the old
        // table and its unchanged canonical presentation join.
        try await database.writer.write { db in
            try db.execute(sql: """
                INSERT INTO push_delivery (user_id, delivery_id, event_id, installation_id,
                    platform, registration_revision, apns_id, collapse_id, state, attempts,
                    created_at, due_at, expires_at)
                SELECT user_id, ?, ?, installation_id, platform, revision, ?, ?, 'pending', 0, ?, ?, ?
                FROM device_push_registration WHERE user_id = 'owner' AND installation_id = ? AND platform = 'ios'
                """, arguments: [deliveryID, eventID, UUID().uuidString.lowercased(), eventID,
                    finalizedAt.timeIntervalSince1970, finalizedAt.timeIntervalSince1970,
                    finalizedAt.addingTimeInterval(86_400).timeIntervalSince1970, resolvedInstallationID])
            #expect(db.changesCount == 1)
        }
    }
}
