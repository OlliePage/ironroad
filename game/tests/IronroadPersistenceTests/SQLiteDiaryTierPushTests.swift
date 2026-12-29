import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing
@testable import IronroadPersistence

/// `nt-diary-notices`: the lock-screen push for a completed diary tier or
/// whole diary. Every test below builds its own tiny catalogue — "notify" —
/// with one task per tier (two in Easy, so a single ticked task can be
/// observed *not* to push) rather than reusing `SQLiteDiaryStoreTests`'s
/// "test"/"claim" catalogue, which has no Hard or Elite tier and would make
/// "whole diary completes" untestable.
@Suite("Diary tier push")
struct SQLiteDiaryTierPushTests {

    @Test("A tier completing enqueues exactly one push with the exact payload contract")
    func tierCompletionEnqueuesOnePush() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedLibrary(database)
        try await registerDevice(database)
        let store = makeStore(database)
        let date = Date(timeIntervalSince1970: 1_788_267_600)

        // Easy has two tasks: one ticked task must push nothing.
        try await seedWorkout(database, id: "w1", endedAt: date, exercises: [("press", [(60, 5)])])
        _ = try await store.diaries(at: date, for: .owner)
        #expect(try await diaryTierNoticeCount(database) == 0)
        #expect(try await pushDeliveryCount(database) == 0)

        // Completing the second easy task completes the tier.
        try await seedWorkout(database, id: "w2", endedAt: date, exercises: [("row", [(40, 5)])])
        let payload = try await store.diaries(at: date, for: .owner)
        #expect(task(payload, "notify.easy.press")?.isComplete == true)
        #expect(task(payload, "notify.easy.row")?.isComplete == true)

        let notices = try await diaryTierNotices(database)
        #expect(notices.count == 1)
        let notice = try #require(notices.first)
        #expect(notice.diaryID == "notify")
        #expect(notice.tier == "easy")
        #expect(notice.diaryComplete == false)

        // The real production outbox (`SQLiteProgressionNotificationOutbox`,
        // what the delivery worker actually polls) first, so claiming it
        // here does not steal the row from the dedicated-kind assertion
        // below — a delivery is claimed (leased) exactly once.
        let progressionClaims = try await SQLiteProgressionNotificationOutbox(database: database)
            .claimDue(at: date, limit: 50, leaseTTL: 60)
        let claim = try #require(progressionClaims.first { $0.diaryTierNotification?.tier == "easy" })
        #expect(claim.presentation.category == .diaryTier)
        #expect(claim.presentation.categoryIdentifier == .diaryTier)
        #expect(claim.presentation.actionIdentifier == .viewDiary)
        #expect(claim.presentation.route == .diaryTier)
        #expect(claim.presentation.title == "Notify Diary: Easy complete")
        #expect(claim.presentation.body ==
            "Congratulations! You have completed all of the easy tasks in the Notify Diary. Your Lesser Lamp is ready to claim.")
        let diaryTier = try #require(claim.diaryTierNotification)
        #expect(diaryTier.kind == "diaryTier")
        #expect(diaryTier.diary == "notify")
        #expect(diaryTier.tier == "easy")
        #expect(diaryTier.diaryComplete == false)

        // Completing it through the progression outbox releases the lease,
        // so the dedicated-kind outbox (`SQLiteNotificationOutbox`, what
        // `SQLiteDiaryStore.materialise` itself dedupes against) finds
        // nothing left to claim — exactly one delivery was ever queued.
        #expect(try await SQLiteProgressionNotificationOutbox(database: database)
            .complete(claim, result: .accepted, at: date, retryAt: nil) == .applied)
        let remaining = try await SQLiteNotificationOutbox(database: database, leaseIDGenerator: UUID.init, kind: .diaryTier)
            .claimDue(at: date, limit: 10, leaseTTL: 60)
        #expect(remaining.isEmpty)
    }

    @Test("Adding a task to a claimed tier cannot reannounce or repay it when completed again")
    func expandedClaimedTierDoesNotPushTwice() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedLibrary(database)
        try await registerDevice(database)
        let source = makeSource()
        let store = SQLiteDiaryStore(database: database, bodyMass: SQLiteBodyMassProvider(database: database),
            source: source, enabled: true, pushEnabled: true, deliveryCreationEnabled: true)
        let date = Date(timeIntervalSince1970: 1_788_267_600)
        _ = try await store.diaries(at: date, for: .owner)
        try await seedWorkout(database, id: "old-completion", endedAt: date,
            exercises: [("press", [(0, 5)]), ("row", [(40, 5)])])
        _ = try await store.diaries(at: date.addingTimeInterval(1), for: .owner)
        let original = try await store.claimReward(diary: "notify", tier: .easy,
            at: date.addingTimeInterval(2), for: .owner)
        #expect(try await diaryTierNoticeCount(database) == 1)
        #expect(try await pushDeliveryCount(database) == 1)
        var expanded = source.current.catalogue.document
        expanded.tasks.append(DiaryTaskRow(id: "notify.easy.added", diaryID: "notify", tier: "easy", position: 3,
            text: "Press ten times in one set.", checkKind: "reps_in_one_set", movement: "press", repetitions: 10))
        source.replace(with: .init(version: 2, catalogue: try DiaryCatalogue(document: expanded)))
        let incomplete = try await store.diaries(at: date.addingTimeInterval(3), for: .owner)
        #expect(task(incomplete, "notify.easy.added")?.isComplete == false)
        try await seedWorkout(database, id: "new-completion", endedAt: date.addingTimeInterval(4),
            exercises: [("press", [(0, 10)])])
        let complete = try await store.diaries(at: date.addingTimeInterval(5), for: .owner)
        #expect(task(complete, "notify.easy.added")?.isComplete == true)
        _ = try await store.diaries(at: date.addingTimeInterval(6), for: .owner)
        let duplicate = try await store.claimReward(diary: "notify", tier: .easy,
            at: date.addingTimeInterval(7), for: .owner)
        #expect(duplicate.duplicate && duplicate.items == original.items && duplicate.claimedAt == original.claimedAt)
        #expect(try await diaryTierNoticeCount(database) == 1)
        #expect(try await pushDeliveryCount(database) == 1)
    }

    @Test("Completing the whole diary in one pass sends one diary push, not one per tier")
    func wholeDiarySendsOnePush() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedLibrary(database)
        try await registerDevice(database)
        let store = makeStore(database)
        let date = Date(timeIntervalSince1970: 1_788_267_600)

        // Baseline this user first, with nothing complete, so the
        // simultaneous four-tier completion below is a genuinely new event
        // and not silently absorbed by the one-time backfill
        // (`baselineDiaryTierPushIfNeeded`, re-review PR #240).
        _ = try await store.diaries(at: date, for: .owner)
        #expect(try await baselineRowExists(database))

        try await seedWorkout(database, id: "w1", endedAt: date, exercises: [
            ("press", [(60, 5)]), ("row", [(40, 5)]), ("squat", [(80, 5)]), ("deadlift", [(100, 5)])
        ])
        _ = try await store.recordOutings(
            .init(outings: [outing(id: "11111111-1111-4111-8111-111111111111", metres: 1_500, endedAt: date)]),
            at: date, for: .owner
        )

        let notices = try await diaryTierNotices(database)
        #expect(notices.count == 4)
        let diaryPushes = notices.filter(\.diaryComplete)
        #expect(diaryPushes.count == 1)
        #expect(diaryPushes.first?.tier == "elite")

        let claims = try await SQLiteNotificationOutbox(database: database, leaseIDGenerator: UUID.init, kind: .diaryTier)
            .claimDue(at: date, limit: 10, leaseTTL: 60)
        #expect(claims.count == 1)
        let claim = try #require(claims.first)
        #expect(claim.diaryTierNotification?.diaryComplete == true)
        #expect(claim.presentation.title == "Notify Diary complete")
        #expect(claim.presentation.body == "You have completed every task in the Notify Diary. Your rewards are ready to claim.")
    }

    @Test("Several diaries finishing a tier in one pass are announced in the order the book has them")
    func severalDiariesKeepTheBooksOrder() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedLibrary(database)
        try await registerDevice(database)
        let book = ["legs", "arms", "core", "back", "grip"]
        let store = SQLiteDiaryStore(
            database: database, bodyMass: SQLiteBodyMassProvider(database: database),
            source: DiaryCatalogueSource(version: 1, catalogue: try DiaryCatalogue(document: ContentDocument(
                diaries: book.enumerated().map { place, id in
                    DiaryRow(id: id, position: place + 1, name: id.capitalized, motto: "Keep moving forward.", icon: "barbell")
                },
                movements: [MovementRow(id: "press", types: "weight_reps", allOf: "press")],
                tasks: book.map { id in
                    DiaryTaskRow(id: id + ".easy.press", diaryID: id, tier: "easy", position: 1,
                                 text: "Log a working set of the press.", checkKind: "log_lift", movement: "press")
                },
                rewards: book.map { DiaryRewardRow(diaryID: $0, tier: "easy", itemID: "lamp_lesser") }))),
            enabled: true, pushEnabled: true, deliveryCreationEnabled: true)
        let date = Date(timeIntervalSince1970: 1_788_267_600)
        _ = try await store.diaries(at: date, for: .owner)
        try await seedWorkout(database, id: "w1", endedAt: date, exercises: [("press", [(60, 5)])])
        _ = try await store.diaries(at: date, for: .owner)
        let claims = try await SQLiteNotificationOutbox(database: database, leaseIDGenerator: UUID.init, kind: .diaryTier)
            .claimDue(at: date, limit: 10, leaseTTL: 60)
        #expect(claims.map { $0.diaryTierNotification?.diary } == book)
    }

    @Test("Three tiers finishing together send one push, for the highest, and leave three rewards to claim")
    func severalTiersSendOnePush() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedLibrary(database)
        try await registerDevice(database)
        let date = Date(timeIntervalSince1970: 1_788_267_600)
        try await seedWorkout(database, id: "w1", endedAt: date, exercises: [
            ("press", [(60, 5)]), ("row", [(40, 5)]), ("squat", [(80, 5)]), ("deadlift", [(100, 5)])
        ])

        // How it happens for real: the player is baselined on one list, then
        // a new list adds diaries their history has already part finished.
        let older = ContentDocument(
            diaries: [DiaryRow(id: "older", position: 1, name: "Older", motto: "Keep moving forward.", icon: "barbell")],
            movements: [MovementRow(id: "press", types: "weight_reps", allOf: "press")],
            tasks: [DiaryTaskRow(id: "older.easy.press", diaryID: "older", tier: "easy", position: 1,
                                 text: "Press ten times in one set.", checkKind: "reps_in_one_set",
                                 movement: "press", repetitions: 10)],
            rewards: [DiaryRewardRow(diaryID: "older", tier: "easy", itemID: "lamp_lesser")])
        var newer = try notifyCatalogue().document
        newer.diaries.append(DiaryRow(id: "second", position: 2, name: "Second", motto: "Keep moving forward.",
                                      icon: "barbell"))
        newer.tasks.append(DiaryTaskRow(id: "second.easy.press", diaryID: "second", tier: "easy", position: 1,
                                        text: "Log a working set of the press.", checkKind: "log_lift", movement: "press"))
        newer.rewards.append(DiaryRewardRow(diaryID: "second", tier: "easy", itemID: "lamp_lesser"))
        let source = DiaryCatalogueSource(version: 1, catalogue: try DiaryCatalogue(document: older))
        let store = SQLiteDiaryStore(database: database, bodyMass: SQLiteBodyMassProvider(database: database),
            source: source, enabled: true, pushEnabled: true, deliveryCreationEnabled: true)
        _ = try await store.diaries(at: date, for: .owner)
        #expect(try await baselineRowExists(database))
        source.replace(with: .init(version: 2, catalogue: try DiaryCatalogue(document: newer)))
        _ = try await store.diaries(at: date.addingTimeInterval(10), for: .owner)

        let notices = try await diaryTierNotices(database)
        #expect(Set(notices.filter { $0.diaryID == "notify" }.map(\.tier)) == ["easy", "medium", "hard"])
        #expect(notices.count == 4)
        #expect(notices.filter(\.diaryComplete).isEmpty)
        let claims = try await SQLiteNotificationOutbox(database: database, leaseIDGenerator: UUID.init, kind: .diaryTier)
            .claimDue(at: date.addingTimeInterval(10), limit: 10, leaseTTL: 60)
        #expect(Set(claims.map(\.presentation.title)) == ["Notify Diary: Hard complete", "Second Diary: Easy complete"])
        #expect(claims.count == 2)

        // Nothing left to say on the next read, and every tier still pays.
        _ = try await store.diaries(at: date.addingTimeInterval(20), for: .owner)
        #expect(try await pushDeliveryCount(database) == 2)
        for (tier, lamp) in [(DiaryTier.easy, "lamp_lesser"), (.medium, "lamp_standard"), (.hard, "lamp_greater")] {
            let receipt = try await store.claimReward(diary: "notify", tier: tier, at: date.addingTimeInterval(30), for: .owner)
            #expect(receipt.duplicate == false)
            #expect(receipt.items.map(\.itemID) == [lamp])
        }
    }

    @Test("Each renamed Elite reward has its new name on the diary's page, in the notice, on the claim and in the item log",
          arguments: [
            ("knurled_tabard", "Barbell Vest"), ("twinbell_bracers", "Twin Bell Gloves"), ("chalked_cape", "Chalk Cape"),
            ("mile_eaters_leggings", "Marathon Leggings"), ("summit_hood", "Mountain Hood"),
            ("tidewater_amulet", "Sea Glass Necklace"), ("lotus_band", "Lotus Ring")
          ])
    func renamedRewards(itemID: String, name: String) async throws {
        let database = try IronroadDatabase.inMemory()
        try await registerDevice(database)
        var document = try notifyCatalogue().document
        document.rewards.removeAll { $0.itemID == "tattered_cape" }
        document.rewards.append(DiaryRewardRow(diaryID: "notify", tier: "elite", itemID: itemID))
        let store = SQLiteDiaryStore(database: database, bodyMass: SQLiteBodyMassProvider(database: database),
            source: DiaryCatalogueSource(version: 1, catalogue: try DiaryCatalogue(document: document)),
            enabled: true, pushEnabled: true, deliveryCreationEnabled: true)
        let date = Date(timeIntervalSince1970: 1_788_267_600)
        _ = try await store.diaries(at: date, for: .owner)
        _ = try await store.recordOutings(
            .init(outings: [outing(id: "11111111-1111-4111-8111-111111111111", metres: 1_500, endedAt: date)]),
            at: date, for: .owner)

        let page = try await store.diaries(at: date, for: .owner)
        let elite = try #require(page.diaries.first?.tiers.first { $0.tier == .elite })
        #expect(elite.reward.items.map(\.name) == ["Radiant Lamp", name])
        let claims = try await SQLiteNotificationOutbox(database: database, leaseIDGenerator: UUID.init, kind: .diaryTier)
            .claimDue(at: date, limit: 10, leaseTTL: 60)
        #expect(claims.map(\.presentation.body) == [
            "Congratulations! You have completed all of the elite tasks in the Notify Diary. "
                + "Your Radiant Lamp and \(name) are ready to claim."
        ])
        let receipt = try await store.claimReward(diary: "notify", tier: .elite, at: date, for: .owner)
        #expect(receipt.items.map(\.name) == ["Radiant Lamp", name])
        let log = try await SQLiteItemLogStore(database: database).itemLog(for: .owner)
        let entry = try #require(log.groups.flatMap(\.entries).first { $0.id == itemID })
        #expect(entry.name == name && entry.obtained)
    }

    @Test("A tier completed out of order still gets its own push when it is the one that finishes the diary")
    func outOfOrderCompletionStillFindsTheRightCarrier() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedLibrary(database)
        try await registerDevice(database)
        let store = makeStore(database)
        let date = Date(timeIntervalSince1970: 1_788_267_600)

        // Baseline this user first, with nothing complete (re-review PR
        // #240): otherwise elite's completion just below would be this
        // user's very first materialise ever, and the one-time backfill
        // would absorb it with no delivery instead of pushing it.
        _ = try await store.diaries(at: date, for: .owner)

        // Elite completes first (and is announced on its own, tier push).
        _ = try await store.recordOutings(
            .init(outings: [outing(id: "11111111-1111-4111-8111-111111111111", metres: 1_500, endedAt: date)]),
            at: date, for: .owner
        )
        #expect(try await diaryTierNotices(database).count == 1)
        #expect(try await diaryTierNotices(database).first?.diaryComplete == false)

        // Now finish the rest; Hard is the last one to complete this pass.
        try await seedWorkout(database, id: "w1", endedAt: date, exercises: [
            ("press", [(60, 5)]), ("row", [(40, 5)]), ("squat", [(80, 5)]), ("deadlift", [(100, 5)])
        ])
        _ = try await store.diaries(at: date, for: .owner)

        let notices = try await diaryTierNotices(database)
        #expect(notices.count == 4)
        let diaryPushes = notices.filter(\.diaryComplete)
        #expect(diaryPushes.count == 1)
        // Never re-attributed to elite's already-announced row.
        #expect(diaryPushes.first?.tier != "elite")

        let claims = try await SQLiteNotificationOutbox(database: database, leaseIDGenerator: UUID.init, kind: .diaryTier)
            .claimDue(at: date, limit: 10, leaseTTL: 60)
        // One earlier alert (elite tier) plus one now (the diary).
        #expect(claims.count == 2)
        #expect(claims.filter { $0.diaryTierNotification?.diaryComplete == true }.count == 1)
    }

    @Test("Replay, restart, re-judge and an untick-then-retick never announce a tier twice")
    func dedupeAcrossReplaysAndUnticks() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedLibrary(database)
        try await registerDevice(database)
        let store = makeStore(database)
        let date = Date(timeIntervalSince1970: 1_788_267_600)

        // Baseline this user first, with nothing complete (re-review PR
        // #240), so the completion below is genuinely new rather than
        // absorbed as this user's one-time backfill.
        _ = try await store.diaries(at: date, for: .owner)

        try await seedWorkout(database, id: "w1", endedAt: date, exercises: [("press", [(60, 5)]), ("row", [(40, 5)])])
        _ = try await store.diaries(at: date, for: .owner)
        #expect(try await diaryTierNotices(database).count == 1)

        // Replay / restart / re-judge: calling materialise again changes nothing.
        _ = try await store.diaries(at: date, for: .owner)
        _ = try await store.diaries(at: date.addingTimeInterval(10), for: .owner)
        #expect(try await diaryTierNotices(database).count == 1)

        // A fresh store instance (a "restart") reads the same durable state.
        let restarted = makeStore(database)
        _ = try await restarted.diaries(at: date.addingTimeInterval(20), for: .owner)
        #expect(try await diaryTierNotices(database).count == 1)

        // Untick (strike) then re-tick (restore): still no second push.
        _ = try await store.strike(taskID: "notify.easy.press", at: date.addingTimeInterval(30), for: .owner)
        _ = try await store.restore(taskID: "notify.easy.press", at: date.addingTimeInterval(40), for: .owner)
        #expect(try await diaryTierNotices(database).count == 1)

        let claims = try await SQLiteNotificationOutbox(database: database, leaseIDGenerator: UUID.init, kind: .diaryTier)
            .claimDue(at: date.addingTimeInterval(100), limit: 10, leaseTTL: 60)
        #expect(claims.count == 1)
    }

    @Test("Deploying with DIARY_PUSH_ENABLED on from the very first boot baselines silently, never floods history")
    func pushEnabledFromTheStartBaselinesSilently() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedLibrary(database)
        try await registerDevice(database)
        let date = Date(timeIntervalSince1970: 1_788_267_600)

        // Easy and Medium both complete before the diary store is ever read
        // for this user — as if this were a real account's history at the
        // moment `DIARY_PUSH_ENABLED=true` first ships.
        try await seedWorkout(database, id: "w1", endedAt: date, exercises: [
            ("press", [(60, 5)]), ("row", [(40, 5)]), ("squat", [(80, 5)])
        ])

        let store = makeStore(database) // pushEnabled true from construction, never off first.
        let payload = try await store.diaries(at: date, for: .owner)
        #expect(task(payload, "notify.easy.press")?.isComplete == true)

        #expect(try await diaryTierNoticeCount(database) == 2)
        #expect(try await pushDeliveryCount(database) == 0)
        #expect(try await baselineRowExists(database))
    }

    @Test("A user with nothing complete is baselined on first read, and their first real tier still pushes exactly once")
    func freshAccountBaselinedThenFirstTierStillPushes() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedLibrary(database)
        try await registerDevice(database)
        let store = makeStore(database)
        let date = Date(timeIntervalSince1970: 1_788_267_600)

        // Nothing complete yet: the baseline row must still be written, or
        // this account's very first real tier would be silently swallowed
        // by whatever else keyed "needs backfill" off "no rows yet".
        _ = try await store.diaries(at: date, for: .owner)
        #expect(try await baselineRowExists(database))
        #expect(try await diaryTierNoticeCount(database) == 0)
        #expect(try await pushDeliveryCount(database) == 0)

        try await seedWorkout(database, id: "w1", endedAt: date, exercises: [("press", [(60, 5)]), ("row", [(40, 5)])])
        _ = try await store.diaries(at: date.addingTimeInterval(10), for: .owner)

        #expect(try await diaryTierNoticeCount(database) == 1)
        let claims = try await SQLiteNotificationOutbox(database: database, leaseIDGenerator: UUID.init, kind: .diaryTier)
            .claimDue(at: date.addingTimeInterval(10), limit: 10, leaseTTL: 60)
        #expect(claims.count == 1)
        #expect(claims.first?.diaryTierNotification?.tier == "easy")
    }

    @Test("A single task never pushes")
    func singleTaskNeverPushes() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedLibrary(database)
        try await registerDevice(database)
        let store = makeStore(database)
        let date = Date(timeIntervalSince1970: 1_788_267_600)

        try await seedWorkout(database, id: "w1", endedAt: date, exercises: [("press", [(60, 5)])])
        _ = try await store.diaries(at: date, for: .owner)
        #expect(try await diaryTierNoticeCount(database) == 0)
    }

    @Test("Quiet hours hold the alert exactly as any other push, and release it at 06:00")
    func quietHoursDeferTheAlert() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedLibrary(database)
        try await registerDevice(database, timeZoneIdentifier: "Europe/London")
        let store = makeStore(database)
        // 2026-06-02 00:50 BST — inside the 22:00-06:00 hold.
        let heldInstant = Date(timeIntervalSince1970: 1_780_357_800)
        // Baseline this user first, with nothing complete (re-review PR
        // #240), so the tier finished below is genuinely new rather than
        // absorbed as this user's one-time backfill.
        _ = try await store.diaries(at: heldInstant, for: .owner)
        try await seedWorkout(database, id: "w1", endedAt: heldInstant, exercises: [("press", [(60, 5)]), ("row", [(40, 5)])])
        _ = try await store.diaries(at: heldInstant, for: .owner)
        #expect(try await diaryTierNoticeCount(database) == 1)

        let outbox = SQLiteNotificationOutbox(database: database, leaseIDGenerator: UUID.init, kind: .diaryTier)
        // Held overnight: the visible alert waits, but (Ollie, 25 Sep) its
        // one immediate, invisible wake-up fires straight away — the same
        // silent-background treatment every other push kind gets.
        let firstPoll = try await outbox.claimDue(at: heldInstant, limit: 10, leaseTTL: 60)
        #expect(firstPoll.count == 1)
        #expect(firstPoll.first?.intent == .silentBackground)
        // The wake-up is idempotent: a second poll still inside quiet hours
        // sends nothing further.
        let secondPoll = try await outbox.claimDue(at: heldInstant.addingTimeInterval(60), limit: 10, leaseTTL: 60)
        #expect(secondPoll.isEmpty)

        let released = try await outbox.claimDue(at: heldInstant.addingTimeInterval(8 * 3_600), limit: 10, leaseTTL: 60)
        #expect(released.count == 1)
        #expect(released.first?.intent == .alert)
        #expect(released.first?.diaryTierNotification?.tier == "easy")
    }

    @Test("DIARY_PUSH_ENABLED off still records the announced-at row, but sends nothing")
    func flagOffRecordsButSendsNothing() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedLibrary(database)
        try await registerDevice(database)
        let store = SQLiteDiaryStore(database: database, bodyMass: SQLiteBodyMassProvider(database: database),
            source: makeSource(), enabled: true, pushEnabled: false, deliveryCreationEnabled: true)
        let date = Date(timeIntervalSince1970: 1_788_267_600)

        // Prime the one-time baseline with nothing complete (final review,
        // PR #240): without this, this test's own first-ever call would be
        // the completion below, and the baseline alone — never the
        // "record even with push off" logic this test exists to prove —
        // would explain the zero deliveries, so the test would keep
        // passing even if that logic were deleted.
        _ = try await store.diaries(at: date, for: .owner)

        try await seedWorkout(database, id: "w1", endedAt: date, exercises: [("press", [(60, 5)]), ("row", [(40, 5)])])
        let payload = try await store.diaries(at: date, for: .owner)
        #expect(task(payload, "notify.easy.press")?.isComplete == true)
        // Recorded even with push off (review, PR #240, blocker): dedupe
        // must be durable regardless of the flag, or switching the flag on
        // later would find this tier looking "newly complete" and announce
        // it, even though it finished while push was off.
        #expect(try await diaryTierNoticeCount(database) == 1)
        #expect(try await pushDeliveryCount(database) == 0)
    }

    @Test("Switching DIARY_PUSH_ENABLED on never announces a tier that finished while it was off")
    func flippingThePushFlagOnDoesNotAnnounceThePast() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedLibrary(database)
        try await registerDevice(database)
        let date = Date(timeIntervalSince1970: 1_788_267_600)

        // Easy (2 tasks) and Medium (1 task) both finish while push is off.
        let pushOff = SQLiteDiaryStore(database: database, bodyMass: SQLiteBodyMassProvider(database: database),
            source: makeSource(), enabled: true, pushEnabled: false, deliveryCreationEnabled: true)
        // Prime the one-time baseline with nothing complete (final review,
        // PR #240): without this, the completion just below would be this
        // test's first-ever call, and the baseline alone — never the
        // "record even with push off" logic — would explain the zero
        // deliveries, masking a deleted fix.
        _ = try await pushOff.diaries(at: date, for: .owner)
        try await seedWorkout(database, id: "w1", endedAt: date, exercises: [
            ("press", [(60, 5)]), ("row", [(40, 5)]), ("squat", [(80, 5)])
        ])
        _ = try await pushOff.diaries(at: date, for: .owner)
        #expect(try await diaryTierNoticeCount(database) == 2)
        #expect(try await pushDeliveryCount(database) == 0)

        // The flag flips on (a fresh store instance, as a restart would build).
        let pushOn = makeStore(database)

        // A further GET sends nothing for the tiers already finished.
        _ = try await pushOn.diaries(at: date.addingTimeInterval(10), for: .owner)
        #expect(try await diaryTierNoticeCount(database) == 2)
        #expect(try await pushDeliveryCount(database) == 0)

        // A tier completed after the flip sends exactly one push.
        try await seedWorkout(database, id: "w2", endedAt: date, exercises: [("deadlift", [(100, 5)])])
        _ = try await pushOn.diaries(at: date.addingTimeInterval(20), for: .owner)
        #expect(try await diaryTierNoticeCount(database) == 3)
        #expect(try await pushDeliveryCount(database) == 1)
        let claims = try await SQLiteNotificationOutbox(database: database, leaseIDGenerator: UUID.init, kind: .diaryTier)
            .claimDue(at: date.addingTimeInterval(20), limit: 10, leaseTTL: 60)
        #expect(claims.count == 1)
        #expect(claims.first?.diaryTierNotification?.tier == "hard")
    }

    @Test("A player with level-ups off gets no diary push, but the tier is still recorded")
    func levelUpsPreferenceOffSuppressesTheDelivery() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedLibrary(database)
        try await registerDevice(database)
        try await database.writer.write { db in
            try db.execute(sql: "UPDATE notification_preference SET level_ups = 0 WHERE user_id = 'owner'")
        }
        let store = makeStore(database)
        let date = Date(timeIntervalSince1970: 1_788_267_600)

        // Prime the one-time baseline with nothing complete (final review,
        // PR #240): without this, the completion just below would be this
        // test's first-ever call, and the baseline alone — never the
        // level-ups preference check — would explain the zero deliveries,
        // masking a deleted fix.
        _ = try await store.diaries(at: date, for: .owner)

        try await seedWorkout(database, id: "w1", endedAt: date, exercises: [("press", [(60, 5)]), ("row", [(40, 5)])])
        _ = try await store.diaries(at: date, for: .owner)

        #expect(try await diaryTierNoticeCount(database) == 1)
        #expect(try await pushDeliveryCount(database) == 0)

        let claims = try await SQLiteNotificationOutbox(database: database, leaseIDGenerator: UUID.init, kind: .diaryTier)
            .claimDue(at: date, limit: 10, leaseTTL: 60)
        #expect(claims.isEmpty)
    }

    @Test("Health outing completion pushes")
    func healthOutingCompletionPushes() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedLibrary(database)
        try await registerDevice(database)
        let store = makeStore(database)
        let date = Date(timeIntervalSince1970: 1_788_267_600)

        // Baseline this user first, with nothing complete (re-review PR
        // #240), so the outing below is genuinely new rather than absorbed
        // as this user's one-time backfill.
        _ = try await store.diaries(at: date, for: .owner)

        // Elite is the diary's only outing-based tier, so recording enough
        // distance ticks it directly through `POST /diaries/outings`.
        let receipt = try await store.recordOutings(
            .init(outings: [outing(id: "22222222-2222-4222-8222-222222222222", metres: 1_500, endedAt: date)]),
            at: date, for: .owner
        )
        #expect(receipt.recorded == 1)

        let notices = try await diaryTierNotices(database)
        #expect(notices.count == 1)
        #expect(notices.first?.tier == "elite")

        let claims = try await SQLiteNotificationOutbox(database: database, leaseIDGenerator: UUID.init, kind: .diaryTier)
            .claimDue(at: date, limit: 10, leaseTTL: 60)
        #expect(claims.count == 1)
        #expect(claims.first?.diaryTierNotification?.tier == "elite")
    }

    @Test("v63-diary-tier-push migrates a database that already holds rows in earlier push tables, byte-for-byte")
    func migratesADatabaseThatAlreadyHoldsRows() throws {
        let queue = try DatabaseQueue()
        try IronroadDatabase.migrator.migrate(queue, upTo: "v62-diaries")

        // A representative row in an existing, unrelated push table (the
        // equipment-discovery notice/delivery pair) and a diary claim row —
        // both from tables that predate v63 — so the migration's own
        // `CREATE TABLE`s are proven additive: touching either would show up
        // as a row that fails to survive, or as `IronroadDatabase.inMemory()`
        // itself (used everywhere else in this file) throwing before any
        // test body runs.
        try queue.write { db in
            try db.execute(sql: "INSERT INTO xp_award (workout_id, kind, occurred_at, user_id) VALUES ('w1', 'earned', 100, 'owner')")
            try db.execute(sql: "INSERT INTO workout_log (workout_id, title, started_at, ended_at, user_id) VALUES ('w1', 'Workout', 0, 100, 'owner')")
            try db.execute(sql: """
                INSERT INTO equipment_discovery (id, user_id, workout_id, item_id, item_json, rarity, acquired_at, finalized_at)
                VALUES ('evt_00000000000000000000000000000001', 'owner', 'w1', 'lamp_lesser', '{}', 'common', 100, 100)
                """)
            try db.execute(sql: """
                INSERT INTO equipment_discovery_notice (user_id, event_id, finalized_at, presentation_json)
                VALUES ('owner', 'evt_00000000000000000000000000000001', 100, '{}')
                """)
            try db.execute(sql: """
                INSERT INTO diary_reward_claim (user_id, diary_id, tier, claimed_at, items_json)
                VALUES ('owner', 'notify', 'easy', 100, '[]')
                """)
        }
        let noticeBefore = try queue.read { try Row.fetchAll($0, sql: "SELECT rowid, * FROM equipment_discovery_notice ORDER BY rowid") }
        let claimBefore = try queue.read { try Row.fetchAll($0, sql: "SELECT rowid, * FROM diary_reward_claim ORDER BY rowid") }

        try IronroadDatabase.migrator.migrate(queue)

        let noticeAfter = try queue.read { try Row.fetchAll($0, sql: "SELECT rowid, * FROM equipment_discovery_notice ORDER BY rowid") }
        let claimAfter = try queue.read { try Row.fetchAll($0, sql: "SELECT rowid, * FROM diary_reward_claim ORDER BY rowid") }
        #expect(noticeAfter == noticeBefore)
        #expect(claimAfter == claimBefore)

        // The new tables exist and accept a well-formed row.
        try queue.write { db in
            try db.execute(sql: """
                INSERT INTO diary_tier_notice (user_id, event_id, diary_id, tier, diary_complete, finalized_at, presentation_json)
                VALUES ('owner', 'evt_00000000000000000000000000000002', 'notify', 'easy', 0, 100, '{}')
                """)
            // Re-review (PR #240): the per-user baseline marker, added to
            // v63 itself since it had never applied in production.
            try db.execute(sql: "INSERT INTO diary_tier_push_baseline (user_id, baselined_at) VALUES ('owner', 100)")
        }
        let newTableRowCount = try queue.read { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM diary_tier_notice") }
        #expect(newTableRowCount == 1)
        let baselineRowCount = try queue.read { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM diary_tier_push_baseline") }
        #expect(baselineRowCount == 1)

        let health = try queue.read { db in
            (try String.fetchOne(db, sql: "PRAGMA integrity_check"),
             try Row.fetchAll(db, sql: "PRAGMA foreign_key_check").count)
        }
        #expect(health.0 == "ok")
        #expect(health.1 == 0)
    }
}

// MARK: - Helpers

private func makeSource() -> DiaryCatalogueSource {
    DiaryCatalogueSource(version: 1, catalogue: try! notifyCatalogue())
}

private func makeStore(_ database: IronroadDatabase) -> SQLiteDiaryStore {
    SQLiteDiaryStore(database: database, bodyMass: SQLiteBodyMassProvider(database: database),
        source: makeSource(), enabled: true, pushEnabled: true, deliveryCreationEnabled: true)
}

private func notifyCatalogue() throws -> DiaryCatalogue {
    let document = ContentDocument(
        diaries: [DiaryRow(id: "notify", position: 1, name: "Notify", motto: "Push the moment it happens.", icon: "barbell")],
        movements: [
            MovementRow(id: "press", types: "weight_reps", allOf: "press"),
            MovementRow(id: "row", types: "weight_reps", allOf: "row"),
            MovementRow(id: "squat", types: "weight_reps", allOf: "squat"),
            MovementRow(id: "deadlift", types: "weight_reps", allOf: "deadlift")
        ],
        tasks: [
            DiaryTaskRow(id: "notify.easy.press", diaryID: "notify", tier: "easy", position: 1,
                        text: "Log a working set of the press.", checkKind: "log_lift", movement: "press"),
            DiaryTaskRow(id: "notify.easy.row", diaryID: "notify", tier: "easy", position: 2,
                        text: "Log a working set of the row.", checkKind: "log_lift", movement: "row"),
            DiaryTaskRow(id: "notify.medium.squat", diaryID: "notify", tier: "medium", position: 1,
                        text: "Log a working set of the squat.", checkKind: "log_lift", movement: "squat"),
            DiaryTaskRow(id: "notify.hard.deadlift", diaryID: "notify", tier: "hard", position: 1,
                        text: "Log a working set of the deadlift.", checkKind: "log_lift", movement: "deadlift"),
            DiaryTaskRow(id: "notify.elite.run", diaryID: "notify", tier: "elite", position: 1,
                        text: "Cover 1 km in one run.", checkKind: "activity_distance", activities: "running", metres: 1_000)
        ],
        rewards: [
            DiaryRewardRow(diaryID: "notify", tier: "easy", itemID: "lamp_lesser"),
            DiaryRewardRow(diaryID: "notify", tier: "medium", itemID: "lamp_standard"),
            DiaryRewardRow(diaryID: "notify", tier: "hard", itemID: "lamp_greater"),
            DiaryRewardRow(diaryID: "notify", tier: "elite", itemID: "lamp_radiant"),
            DiaryRewardRow(diaryID: "notify", tier: "elite", itemID: "tattered_cape")
        ])
    return try DiaryCatalogue(document: document)
}

private func seedLibrary(_ database: IronroadDatabase) async throws {
    let templates: [(id: String, title: String)] = [
        ("press", "Press"), ("row", "Row"), ("squat", "Squat"), ("deadlift", "Deadlift")
    ]
    try await database.writer.write { db in
        for template in templates {
            try db.execute(sql: """
                INSERT INTO exercise_template (id, title, type, primary_muscle_group, secondary_muscle_groups, is_custom, fetched_at)
                VALUES (?, ?, 'weight_reps', 'chest', '[]', 0, 0)
                """, arguments: [template.id, template.title])
        }
    }
}

private func seedWorkout(
    _ database: IronroadDatabase, id: String, endedAt: Date,
    exercises: [(templateID: String, sets: [(weight: Double, repetitions: Double)])], user: UserID = .owner
) async throws {
    try await database.writer.write { db in
        try db.execute(sql: "INSERT INTO xp_award (workout_id, kind, occurred_at, user_id) VALUES (?, 'earned', ?, ?)",
            arguments: [id, endedAt.timeIntervalSince1970, user.rawValue])
        try db.execute(sql: """
            INSERT INTO workout_log (workout_id, kind, title, started_at, ended_at, user_id)
            VALUES (?, 'earned', 'Workout', ?, ?, ?)
            """, arguments: [id, endedAt.timeIntervalSince1970 - 3_600, endedAt.timeIntervalSince1970, user.rawValue])
        for (exerciseIndex, exercise) in exercises.enumerated() {
            try db.execute(sql: """
                INSERT INTO workout_exercise (workout_id, exercise_index, title, template_id, user_id)
                VALUES (?, ?, ?, ?, ?)
                """, arguments: [id, exerciseIndex, exercise.templateID, exercise.templateID, user.rawValue])
            for (setIndex, set) in exercise.sets.enumerated() {
                try db.execute(sql: """
                    INSERT INTO workout_set (workout_id, exercise_index, set_index, set_type, weight_kg, repetitions, is_scored, user_id)
                    VALUES (?, ?, ?, 'normal', ?, ?, 1, ?)
                    """, arguments: [id, exerciseIndex, setIndex, set.weight, set.repetitions, user.rawValue])
            }
        }
    }
}

private func registerDevice(_ database: IronroadDatabase, timeZoneIdentifier: String = "Europe/London") async throws {
    let registrationStore = SQLiteDevicePushRegistrationStore(database: database)
    _ = try await registrationStore.register(
        installationID: "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa", platform: .ios, environment: .sandbox,
        token: try PushToken(hexadecimal: "01020304"), expectedRevision: nil, appVersion: "0.1.0 (1)",
        at: Date(timeIntervalSince1970: 0), for: .owner)
    _ = try await registrationStore.updateTimeZone(
        installationID: "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa", platform: .ios,
        timeZoneIdentifier: timeZoneIdentifier, at: Date(timeIntervalSince1970: 0), for: .owner)
}

private func outing(id: String, metres: Double, endedAt: Date, durationSeconds: Double = 1_800) -> DiaryOutingPayload {
    DiaryOutingPayload(id: id, kind: .running, startedAt: endedAt.addingTimeInterval(-durationSeconds), endedAt: endedAt,
                       durationSeconds: durationSeconds, distanceMetres: metres, ascentMetres: nil)
}

private func task(_ payload: DiariesPayload, _ id: String) -> DiaryTaskPayload? {
    payload.diaries.lazy.flatMap(\.tiers).flatMap(\.tasks).first { $0.id == id }
}

private struct StoredNotice {
    let diaryID: String
    let tier: String
    let diaryComplete: Bool
}

private func diaryTierNotices(_ database: IronroadDatabase, for user: UserID = .owner) async throws -> [StoredNotice] {
    try await database.writer.read { db in
        try Row.fetchAll(db, sql: "SELECT diary_id, tier, diary_complete FROM diary_tier_notice WHERE user_id = ?",
            arguments: [user.rawValue]).map {
            StoredNotice(diaryID: $0["diary_id"], tier: $0["tier"], diaryComplete: $0["diary_complete"])
        }
    }
}

private func diaryTierNoticeCount(_ database: IronroadDatabase, for user: UserID = .owner) async throws -> Int {
    try await database.writer.read { db in
        try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM diary_tier_notice WHERE user_id = ?", arguments: [user.rawValue]) ?? 0
    }
}

private func pushDeliveryCount(_ database: IronroadDatabase, for user: UserID = .owner) async throws -> Int {
    try await database.writer.read { db in
        try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM diary_tier_push_delivery WHERE user_id = ?", arguments: [user.rawValue]) ?? 0
    }
}

private func baselineRowExists(_ database: IronroadDatabase, for user: UserID = .owner) async throws -> Bool {
    try await database.writer.read { db in
        try Bool.fetchOne(db, sql: "SELECT 1 FROM diary_tier_push_baseline WHERE user_id = ?", arguments: [user.rawValue]) ?? false
    }
}
