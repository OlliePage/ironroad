import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing
@testable import IronroadPersistence

/// Task 2 of the stage 5 plan: the server builds a receipt from exactly
/// what was stored. Reuses stage 4's `arrive`/`hevyRow`/`healthRow`/`t0`
/// fixtures (`ActivityIdentityTestSupport.swift`) rather than the real Hevy
/// ingest pipeline — a receipt is read from stored rows, not re-derived
/// from evidence, so seeding those rows directly is the more direct test.
@Suite("Activity receipts built from stored awards and revisions")
struct ActivityReceiptTests {

    private func receipt(_ activityID: String, _ database: IronroadDatabase) throws -> ActivityReceiptPayload? {
        try database.writer.read { db in try readActivityReceipt(activityID: activityID, in: db, for: .owner) }
    }

    /// A real `workout_log`/`xp_award` row for "w", the same seeding pattern
    /// `ActivitySettlementTests.seedPendingEnergy` uses, so
    /// `SQLiteWorkoutHistoryStore`/`SQLiteSkillLedgerStore` can find it —
    /// `arrive` alone only writes `activity`/`activity_record` rows.
    private func seedHevyWorkout(_ id: String, _ database: IronroadDatabase) throws {
        try database.writer.write { db in
            try claimAward(workoutID: id, kind: .earned, occurredAt: t0.addingTimeInterval(5400), in: db, for: .owner)
            try writeWorkoutHistory(
                WorkoutDetailPayload(id: id, title: "Full body", startedAt: t0, endedAt: t0.addingTimeInterval(5400),
                                     attributions: [], exercises: [], detailsAvailable: true, detailMessage: nil),
                scoringVersion: 6, to: db, for: .owner
            )
        }
    }

    @Test func receiptSurfacesAgree() throws {
        let database = try IronroadDatabase.inMemory()
        try arrive(hevyRow(), database)
        try arrive(healthRow(), database)
        let receipt = try #require(try receipt("activity-hevy-w-4", database))
        let xpEvents = try database.writer.read { db in
            try Row.fetchAll(db, sql: "SELECT skill, xp FROM xp_event WHERE workout_id = 'activity-hevy-w-4' AND kind = 'earned'")
                .reduce(into: [String: Double]()) { $0[$1["skill"]] = $1["xp"] }
        }
        let stored = try database.writer.read { db in
            try Row.fetchOne(db, sql: "SELECT method, explanation FROM activity WHERE activity_id = 'activity-hevy-w-4'")!
        }
        #expect(Dictionary(uniqueKeysWithValues: receipt.credited.map { ($0.skill, $0.xp) }) == xpEvents)
        #expect(receipt.method.rawValue == (stored["method"] as String))
        #expect(receipt.explanation == ActivityScoreCopy(rawValue: stored["explanation"] as String)!.message)
        #expect(receipt.sourcesLine == ActivityReceiptCopy.recordedInBoth.message)
        #expect(receipt.revisions.map(\.cause) == [.initial, .linked])
        // Review fix (finding 9, PR #228, 28 Sep 2026): the assertion above
        // compares the receipt against the same xp_event query the receipt
        // itself runs, so it can only ever fail if the receipt's own code
        // changes — it cannot catch the receipt drifting from the skill
        // ledger (finding 5's shape: a raw, unprojected xp_event read next
        // to readTotals' Energy-projected one). This activity is the only
        // thing in this fresh database, so the ledger's own total per skill
        // must equal exactly what the receipt says it credited.
        let totals = try database.writer.read { db in try readTotals(in: db, for: .owner) }
        let totalBySkill = Dictionary(uniqueKeysWithValues: totals.map { ($0.skill, $0.total) })
        for attribution in receipt.credited {
            guard let skill = Skill(rawValue: attribution.skill) else {
                Issue.record("receipt credited an unknown skill \(attribution.skill)")
                continue
            }
            #expect(
                abs((totalBySkill[skill] ?? 0) - attribution.xp) < 1e-6,
                "\(skill): the receipt says \(attribution.xp) but the skill ledger says \(totalBySkill[skill] ?? 0)"
            )
        }
    }

    @Test func pendingQuestionAppearsOnTheReceipt() throws {
        let database = try IronroadDatabase.inMemory()
        try arrive(hevyRow(), database)
        try arrive(healthRow(active: 250), database) // 17% apart: doubtful, per ActivityIdentityTests
        let receipt = try #require(try receipt("activity-hevy-w-4", database))
        #expect(receipt.question?.recordID == "health-a")
        #expect(receipt.sourcesLine == ActivityReceiptCopy.recordedInHevy.message)
    }

    @Test func aPendingIronroadRowDoesNotClaimAnAppleHealthImport() throws {
        let database = try IronroadDatabase.inMemory()
        try arrive(hevyRow(), database)
        try arrive(healthRow(active: 250), database)
        try database.writer.write { db in
            try noteRecordedHere(true, recordID: "health-a", in: db, for: .owner)
        }
        let page = try #require(try receipt("activity-hevy-w-4", database))
        #expect(page.sourcesLine == "Recorded in Hevy")
        #expect(page.question?.detail == ActivityReceiptCopy.questionDetailTwoApps.message)
    }

    @Test func aRowLoggedInIronroadNamesIronroad() throws {
        let database = try IronroadDatabase.inMemory()
        try arrive(hevyRow(workout: "ironroad-w"), database)
        #expect(try receipt("activity-hevy-ironroad-w-4", database)?.sourcesLine == "Recorded in Ironroad")
        try arrive(healthRow(active: 250), database)
        let asked = try #require(try receipt("activity-hevy-ironroad-w-4", database)?.question)
        #expect(asked.detail == "Ironroad and Apple Health both recorded something like this. It counts once until you choose.")
    }

    @Test func estimatedRowSaysSo() throws {
        let database = try IronroadDatabase.inMemory()
        try arrive(hevyRow(metres: nil), database) // duration-only: estimated
        let receipt = try #require(try receipt("activity-hevy-w-4", database))
        #expect(receipt.evidenceLabel == ActivityReceiptCopy.estimated.message)
    }

    @Test func hevyWorkoutDetailCarriesItsRowReceipts() async throws {
        let database = try IronroadDatabase.inMemory()
        try seedHevyWorkout("w", database)
        try arrive(hevyRow(), database)
        try arrive(healthRow(), database)
        let store = SQLiteWorkoutHistoryStore(database: database)
        let workoutDetail = try #require(try await store.workout(id: "w", for: .owner))
        #expect(workoutDetail.activities?.map(\.activityID) == ["activity-hevy-w-4"])
        #expect(workoutDetail.activity == nil)
        let ownDetail = try await store.workout(id: "activity-hevy-w-4", for: .owner)
        #expect(ownDetail?.activity == nil, "a Hevy-held activity's own detail carries no receipt of its own")
    }

    /// Review fix (finding 1, PR #228 re-review, 28 Sep 2026): the reverse
    /// of `hevyWorkoutDetailCarriesItsRowReceipts` above — Health founds
    /// first, so the activity's own id (`"activity-health-a"`) never has a
    /// `"activity-hevy-…"` shape, then a Hevy record links to it (a sure
    /// match). `hevyExerciseIndex` must still resolve to 4, read from the
    /// Hevy record's own `record_id`/`source_workout_id`, not from
    /// `activityID` — the id itself gives no exercise away at all.
    @Test func healthFoundedActivityLinkedByHevyCarriesItsExerciseIndex() async throws {
        let database = try IronroadDatabase.inMemory()
        try seedHevyWorkout("w", database)
        try arrive(healthRow(), database)
        try arrive(hevyRow(), database)
        let store = SQLiteWorkoutHistoryStore(database: database)
        let workoutDetail = try #require(try await store.workout(id: "w", for: .owner))
        let receipt = try #require(workoutDetail.activities?.first)
        #expect(receipt.activityID == "activity-health-a")
        #expect(receipt.hevyExerciseIndex == 4)
        #expect(receipt.question == nil)
    }

    /// Same reversed founding, but the Hevy record is a doubtful match
    /// (`.pending`, per `ActivityIdentityTests`' own 17%-apart threshold) —
    /// `hevyExerciseIndex` must resolve even before the question is
    /// answered, since that is what lets the phone/Watch place the
    /// question under the right exercise at all (finding 6, first review).
    @Test func healthFoundedActivityWithAPendingHevyRecordCarriesItsExerciseIndex() async throws {
        let database = try IronroadDatabase.inMemory()
        try seedHevyWorkout("w", database)
        try arrive(healthRow(), database)
        try arrive(hevyRow(active: 250), database) // 17% apart: doubtful
        let store = SQLiteWorkoutHistoryStore(database: database)
        let workoutDetail = try #require(try await store.workout(id: "w", for: .owner))
        let receipt = try #require(workoutDetail.activities?.first)
        #expect(receipt.activityID == "activity-health-a")
        #expect(receipt.hevyExerciseIndex == 4)
        #expect(receipt.question?.recordID == "hevy-w-4")
    }

    /// Review fix (finding 1, PR #187, 28 Sep 2026): a Hevy-held activity's
    /// credited XP is stored under its own ledger id
    /// (`SQLiteActivitySettlement`'s `awardID: activityID`), so
    /// `workout(id:)`'s own wire total deliberately stays the raw,
    /// activity-excluding figure — both apps fold the matching receipt's
    /// `credited` XP back in for display instead (`ActivityReceiptLookup`,
    /// `app/sources/Shared/ActivityReceiptLookup.swift`), which is what
    /// `PhoneActivityReceiptPresentationTests.testHevyRowReceiptSitsUnderItsExercise`
    /// proves at the view layer. The Adventure Log *list*, which has no
    /// per-workout receipt to read client side, folds it in here instead —
    /// this is the test that could fail for that half of the fix: before
    /// it, a Hevy workout whose only XP came from a held activity listed as
    /// 0 XP, contradicting what tapping into it showed.
    @Test func hevyWorkoutListTotalIncludesItsActivityCredit() async throws {
        let database = try IronroadDatabase.inMemory()
        try await database.writer.write { db in
            try claimAward(workoutID: "w", kind: .earned, occurredAt: t0.addingTimeInterval(5400), in: db, for: .owner)
            try writeWorkoutHistory(
                WorkoutDetailPayload(
                    id: "w", title: "Full body", startedAt: t0, endedAt: t0.addingTimeInterval(5400),
                    attributions: [], exercises: [
                        WorkoutExercisePayload(index: 4, title: "Rowing", templateID: nil, sets: [])
                    ],
                    detailsAvailable: true, detailMessage: nil
                ),
                scoringVersion: 6, to: db, for: .owner
            )
        }
        try arrive(hevyRow(), database)
        try arrive(healthRow(), database)
        let store = SQLiteWorkoutHistoryStore(database: database)

        let workoutDetail = try #require(try await store.workout(id: "w", for: .owner))
        let receipt = try #require(workoutDetail.activities?.first { $0.activityID == "activity-hevy-w-4" })
        #expect(receipt.settled == true)
        let creditedTotal = receipt.credited.reduce(0) { $0 + $1.xp }
        #expect(creditedTotal > 0)
        // The detail's own wire total is the raw, pre-fold figure — the
        // fixture's Rowing exercise has no strength sets of its own, so
        // this workout earned nothing outside its held activity.
        #expect(workoutDetail.totalXP == 0)

        let summaries = try await store.recentWorkouts(limit: 10, for: .owner)
        let summary = try #require(summaries.first { $0.id == "w" })
        #expect(
            summary.totalXP == workoutDetail.totalXP + creditedTotal,
            "the Adventure Log list row must include what a Hevy-held activity credited it, not just the workout's own raw XP"
        )
        // Review fix (finding 2, PR #228, 28 Sep 2026): the activity's own
        // synthetic id must never also list — its XP is already folded into
        // "w" above, and it double-counts if both rows show.
        #expect(
            summaries.first(where: { $0.id == "activity-hevy-w-4" }) == nil,
            "a Hevy-held activity's own row must not list separately from its parent Hevy workout: \(summaries.map(\.id))"
        )
    }

    /// Review fix (finding 5, PR #228 re-review, 28 Sep 2026): deleting the
    /// Hevy workout after switch-on must not orphan its held activity's XP
    /// from the Adventure Log. Per the plan's own D4 ("Hevy edits and
    /// deletions remain detection-only"), the activity keeps its credited
    /// XP in skill totals — this pins that skill totals and the list agree
    /// both before and after the delete: before, the credit is folded into
    /// the (still-live) parent Hevy row; after, with no live Hevy touch
    /// left, the activity reverts to listing on its own.
    @Test func aDeletedHevyWorkoutsActivityFallsBackToItsOwnRow() async throws {
        let database = try IronroadDatabase.inMemory()
        try seedHevyWorkout("w", database)
        try arrive(hevyRow(), database)
        try arrive(healthRow(), database)
        let store = SQLiteWorkoutHistoryStore(database: database)

        let before = try await store.recentWorkouts(limit: 10, for: .owner)
        #expect(before.contains { $0.id == "w" })
        #expect(!before.contains { $0.id == "activity-hevy-w-4" },
            "while 'w' is live, the activity's receipt sits under it, not on its own row")
        let totalsBefore = try await database.writer.read { db in try readTotals(in: db, for: .owner) }
        let skillSumBefore = totalsBefore.reduce(0) { $0 + $1.total }
        #expect(abs(before.reduce(0) { $0 + $1.totalXP } - skillSumBefore) < 1e-6)

        try await database.writer.write { db in
            try db.execute(sql: "UPDATE workout_log SET deleted_at = ? WHERE user_id = ? AND workout_id = ?",
                           arguments: [t0.addingTimeInterval(90_000).timeIntervalSince1970, UserID.owner.rawValue, "w"])
        }

        let after = try await store.recentWorkouts(limit: 10, for: .owner)
        #expect(!after.contains { $0.id == "w" }, "the deleted parent workout itself must not list")
        let activityRow = try #require(after.first { $0.id == "activity-hevy-w-4" },
            "with no live Hevy workout left to nest under, the activity must fall back to its own row")
        let totalsAfter = try await database.writer.read { db in try readTotals(in: db, for: .owner) }
        let skillSumAfter = totalsAfter.reduce(0) { $0 + $1.total }
        #expect(abs(skillSumAfter - skillSumBefore) < 1e-6,
            "D4: a Hevy deletion is detection-only and must not change the activity's credited XP")
        #expect(abs(activityRow.totalXP - skillSumAfter) < 1e-6,
            "the activity's own row must now carry exactly the XP skill totals still credit it")
    }

    /// Review fix (finding 2, PR #228, 28 Sep 2026): the probe that found
    /// the Adventure Log listing every Hevy-held activity twice (once as
    /// its own `activity-hevy-…` row, once folded into its parent Hevy
    /// workout) — list rows summed to 8256.0 against 6827.6 in skill
    /// totals. Covers all three shapes finding 9 named: a Hevy-founded
    /// activity with no Health record, one founded by Health then linked
    /// by Hevy (a `linked`, not `founding`, Hevy record — the other id
    /// pattern `activityHasAHevyRecord` must also catch), and a Health-only
    /// activity with no Hevy record at all, which must still list once.
    @Test func listXPSumMatchesSkillTotalsAcrossHevyHealthAndMixedActivities() async throws {
        let database = try IronroadDatabase.inMemory()
        // `hevyRow` always names its own workout "w" (`sourceWorkoutID:
        // "w"` is fixed in the fixture), so both Hevy-touching activities
        // below share one parent workout, at different exercise indices —
        // the same shape as the reviewer's own "Rowing"/"Assault Bike"
        // probe, two activities under one Hevy session.
        try seedHevyWorkout("w", database)

        // Every activity below gets its own type, so none can accidentally
        // cross-match another below (`hevyRow`'s window is fixed to
        // `[t0, t0 + 5400]` regardless of index, so two same-typed Hevy
        // rows would otherwise be indistinguishable match candidates).

        // Hevy-founded, single source (walking): settles only once its
        // window passes.
        try arrive(hevyRow(1, activity: .walking), database)

        // Founded by Health, then linked by a Hevy record (rowing) —
        // completes immediately (both sources), and its Hevy record's
        // link_state is "linked", not "founding": the other id pattern the
        // exclusion must also catch.
        try arrive(healthRow("health-mixed", activity: .rowing, sourceWorkoutID: "health-mixed"), database)
        try arrive(hevyRow(2, activity: .rowing), database)

        // Health-only (cycling): no Hevy record ever touches it.
        try arrive(healthRow("health-only", activity: .cycling, sourceWorkoutID: "health-only"), database)

        // Every activity settles as it is recorded (no settlement window
        // since 15 October 2026); this sweep is a no-op kept so the test
        // also covers a later pass finding nothing to change.
        _ = try await database.writer.write { db in
            try settleDueActivities(now: t0.addingTimeInterval(90_000),
                                    rules: .init(clueScrollRules: .default, randomEventsEnabled: false, randomEventRules: .default),
                                    finalizer: SQLiteWorkoutOutcomeFinalizer(content: EnglishWorkoutOutcomeContentV1(), deliveryCreationEnabled: false),
                                    bodyMassResolver: { _, _, _ in nil }, in: db, for: .owner)
        }

        let store = SQLiteWorkoutHistoryStore(database: database)
        let summaries = try await store.recentWorkouts(limit: 20, for: .owner)

        let hevyHeldRows = summaries.filter { $0.id.hasPrefix("activity-hevy-") || $0.id.hasPrefix("activity-health-mixed") }
        #expect(hevyHeldRows.isEmpty,
            "no Hevy-held activity's own row may list — its receipt sits inside its parent Hevy workout: \(summaries.map(\.id))")
        #expect(summaries.contains { $0.id == "activity-health-only" },
            "a genuinely Health-only activity must still list once: \(summaries.map(\.id))")

        let listTotal = summaries.reduce(0) { $0 + $1.totalXP }
        let skillTotals = try await database.writer.read { db in try readTotals(in: db, for: .owner) }
        let skillSum = skillTotals.reduce(0) { $0 + $1.earned + $1.granted + $1.muscleMemory - $1.decayed }
        // Two different summation orders over the same floating-point
        // terms can differ in the last bit or two; the list and the
        // ledger must agree to XP precision, not to the bit.
        #expect(abs(listTotal - skillSum) < 1e-6,
            "the Adventure Log list's XP sum must equal the skill ledger's own totals, never double-counted: list \(listTotal), skills \(skillSum)")
    }

    @Test func healthOnlyActivityHasItsOwnReceipt() async throws {
        let database = try IronroadDatabase.inMemory()
        try arrive(healthRow(), database)
        let store = SQLiteWorkoutHistoryStore(database: database)
        let ownDetail = try #require(try await store.workout(id: "activity-health-a", for: .owner))
        #expect(ownDetail.activity?.activityID == "activity-health-a")
        // No Hevy workout exists to carry it, so there is nothing to assert
        // "and no Hevy detail lists it" against beyond the id never
        // appearing — trivially true here since "w" was never seeded.
    }

    /// No settlement window (15 October 2026): a single-source activity's
    /// receipt is settled, with its finds, as soon as it is recorded. It also
    /// says whether they still wait in a shut chest, which no page may name.
    @Test func findsAppearTheMomentAnActivityIsRecorded() async throws {
        let row = try recordingThatWins { fullSizeRun($0, source: .hevy) }
        let single = try IronroadDatabase.inMemory()
        try arrive(row, single)
        let won = try lootWon(by: row.activityID, single).map { SessionDropItemPayload(itemID: $0.itemID.rawValue, quantity: $0.quantity) }
        let shut = try #require(try receipt(row.activityID, single))
        #expect(shut.settled == true)
        #expect(shut.finds == won)
        #expect(shut.findsSealed == true)

        _ = try await SQLiteSessionDropStore(database: single).open(workoutID: row.activityID, at: t0.addingTimeInterval(9000), for: .owner)
        let opened = try #require(try receipt(row.activityID, single))
        #expect(opened.finds == won)
        #expect(opened.findsSealed == nil)
    }

    @Test func anActivityThatWonNothingHasNoChestToOpen() throws {
        let database = try IronroadDatabase.inMemory()
        let runs = (0..<20).map { fullSizeRun($0, source: .health) }
        for run in runs { try arrive(run, database) }
        let empty = try #require(try runs.first { try lootWon(by: $0.activityID, database).isEmpty })
        let receipt = try #require(try receipt(empty.activityID, database))
        #expect(receipt.settled && receipt.finds.isEmpty)
        #expect(receipt.findsSealed == nil)
    }

    @Test func skillLedgerNamesTheWorkoutForAHevyHeldActivity() async throws {
        let database = try IronroadDatabase.inMemory()
        try seedHevyWorkout("w", database)
        try arrive(hevyRow(), database)
        try arrive(healthRow(), database)
        let ledger = SQLiteSkillLedgerStore(database: database)
        let page = try await ledger.entries(for: .conditioning, awardLimit: 50, user: .owner)
        let entry = try #require(page.entries.first { $0.workoutID == "activity-hevy-w-4" })
        #expect(entry.parentWorkoutID == "w")
        #expect(entry.parentWorkoutTitle == "Full body")
    }

    // MARK: - What was measured, and the sum behind the XP

    /// Saves an award's entry as it stands, as the server does for every
    /// activity once the account has a scored Energy outcome.
    private func freeze(_ id: String, at capturedAt: Date, _ database: IronroadDatabase) throws {
        let captured = try database.writer.write { db in
            try captureInitialEnergyHistory(source: .init(kind: "award", id: id, capturedAt: capturedAt), in: db, for: .owner)
        }
        #expect(captured)
    }

    private func bySkill(_ attributions: [WorkoutXPAttributionPayload]) -> [String: Double] {
        Dictionary(uniqueKeysWithValues: attributions.map { ($0.skill, $0.xp) })
    }

    /// Both sides hold the same skills, each within the rounding of a stored figure.
    private func agree(_ first: [String: Double], _ second: [String: Double]) -> Bool {
        first.keys.sorted() == second.keys.sorted() && first.allSatisfy { abs($0.value - (second[$0.key] ?? .nan)) < 1e-6 }
    }

    /// The ride an October report asked about: 15.3 km in a quarter of an
    /// hour, with a minute's pause.
    private let fastRide = healthRow("health-ride", activity: .cycling, active: 900, metres: 15_315.3, duration: 960)

    @Test func aFrozenHealthRideKeepsItsStartTime() async throws {
        let database = try IronroadDatabase.inMemory()
        try arrive(fastRide, database)
        let store = SQLiteWorkoutHistoryStore(database: database)
        for frozen in [false, true] {
            if frozen { try freeze("activity-health-ride", at: t0.addingTimeInterval(3_960), database) }
            let detail = try #require(try await store.workout(id: "activity-health-ride", for: .owner))
            #expect(detail.startedAt == t0.addingTimeInterval(3_000), "frozen: \(frozen)")
            #expect(detail.endedAt == t0.addingTimeInterval(3_960), "frozen: \(frozen)")
            let row = try #require(try await store.recentWorkouts(limit: 5, for: .owner).first { $0.id == "activity-health-ride" })
            #expect(row.startedAt == detail.startedAt, "frozen: \(frozen)")
            #expect(row.endedAt == detail.endedAt, "frozen: \(frozen)")
        }
    }

    /// A Hevy row has no start of its own, and gains none when a Health
    /// recording comes to pay it and its workout is then deleted: that
    /// recording's start beside the workout's end would be a made-up time.
    @Test func aHevyFoundedActivityNeverBorrowsAHealthStart() async throws {
        let database = try IronroadDatabase.inMemory()
        try seedHevyWorkout("w", database)
        try arrive(hevyRow(), database)
        try freeze("activity-hevy-w-4", at: t0.addingTimeInterval(5_400), database)
        try arrive(healthRow(), database)
        try await database.writer.write { db in
            try db.execute(sql: "UPDATE workout_log SET deleted_at = ? WHERE workout_id = 'w'",
                           arguments: [t0.addingTimeInterval(90_000).timeIntervalSince1970])
        }
        let detail = try #require(try await SQLiteWorkoutHistoryStore(database: database).workout(id: "activity-hevy-w-4", for: .owner))
        #expect(detail.activity?.activityID == "activity-hevy-w-4")
        #expect(detail.startedAt == nil)
    }

    /// An award from before activities were scored stores its end as its
    /// start: sending that would read as a workout of no minutes at all.
    @Test func anOlderHealthAwardStillHasNoDurationAndNoReceipt() async throws {
        let database = try IronroadDatabase.inMemory()
        let source = try #require(DerivedAwardSources.source(id: "healthkit.workout.endurance"))
        let request = DerivedAwardRequest(awardID: "derived-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2", source: source.id,
                                          skill: .endurance, xp: 100, occurredAt: t0, formulaVersion: 1)
        _ = try await SQLiteDerivedAwardStore(database: database, pilotDropRoll: { 0.999 })
            .record(request, source: source, receivedAt: t0, for: .owner)
        try freeze(request.awardID, at: t0, database)
        let detail = try #require(try await SQLiteWorkoutHistoryStore(database: database).workout(id: request.awardID, for: .owner))
        #expect(detail.startedAt == nil)
        #expect(detail.activity == nil)
    }

    /// Its page has no exercise and no receipt to draw on, live or saved, so the
    /// award itself must come to what its tile shows.
    @Test func anOlderHealthAwardsTileOpensAPageThatAddsUp() async throws {
        let database = try IronroadDatabase.inMemory()
        let source = try #require(DerivedAwardSources.source(id: "healthkit.workout.endurance"))
        let request = DerivedAwardRequest(awardID: "derived-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2", source: source.id,
                                          skill: .endurance, xp: 100, occurredAt: t0, formulaVersion: 1)
        _ = try await SQLiteDerivedAwardStore(database: database, pilotDropRoll: { 0.999 })
            .record(request, source: source, receivedAt: t0, for: .owner)
        let store = SQLiteWorkoutHistoryStore(database: database)
        for frozen in [false, true] {
            if frozen { try freeze(request.awardID, at: t0, database) }
            let detail = try #require(try await store.workout(id: request.awardID, for: .owner))
            let figures = WorkoutSkillTileFigure.figures(attributions: detail.attributions, bonus: detail.bonusAttributions)
            let tile = try #require(figures.first { $0.attribution.skill == Skill.endurance.rawValue }, "frozen: \(frozen)")
            #expect(WorkoutSkillXPSources.hasSources(detail: detail, skill: .endurance), "frozen: \(frozen)")
            #expect(WorkoutSkillXPSources(detail: detail, skill: .endurance).totalXP == tile.attribution.xp, "frozen: \(frozen)")
        }
    }

    /// A list row carries no sources, so it names the app from its id. Both
    /// kinds of activity with a row of their own must name the one their page
    /// does, including Hevy's once its workout is deleted.
    @Test func aRowNamesTheAppItsPageDoes() async throws {
        let database = try IronroadDatabase.inMemory()
        try seedHevyWorkout("w", database)
        try arrive(hevyRow(), database)
        try arrive(fastRide, database)
        try await database.writer.write { db in
            try db.execute(sql: "UPDATE workout_log SET deleted_at = ? WHERE workout_id = 'w'",
                           arguments: [t0.addingTimeInterval(90_000).timeIntervalSince1970])
        }
        let store = SQLiteWorkoutHistoryStore(database: database)
        let rows = try await store.recentWorkouts(limit: 10, for: .owner)
        #expect(Set(rows.map(\.id)) == ["activity-hevy-w-4", "activity-health-ride"])
        for row in rows {
            let app = try #require(ActivityReceipts.recordingApp(entryID: row.id))
            let page = try await store.workout(id: row.id, for: .owner)
            #expect(page?.activity?.sourcesLine == ActivityReceipts.recordedLine(for: app), "\(row.id)")
        }
    }

    @Test func theReceiptCarriesWhatItsRecordingMeasured() async throws {
        let database = try IronroadDatabase.inMemory()
        try arrive(healthRow("health-ride", activity: .cycling, active: 900, metres: 6_250, watts: 187, duration: 1_500), database)
        try arrive(hevyRow(), database)
        let measured = ActivityMeasurementsPayload(
            startedAt: t0.addingTimeInterval(3_000), endedAt: t0.addingTimeInterval(4_500), activeSeconds: 900,
            elapsedSeconds: 1_500, distanceMetres: 6_250, averageWatts: 187)
        let store = SQLiteWorkoutHistoryStore(database: database)
        #expect(try await store.workout(id: "activity-health-ride", for: .owner)?.activity?.measurements == measured)
        try freeze("activity-health-ride", at: t0.addingTimeInterval(4_500), database)
        #expect(try await store.workout(id: "activity-health-ride", for: .owner)?.activity?.measurements == measured)

        // A Hevy row's window is its whole workout's, so it names no start.
        #expect(try receipt("activity-hevy-w-4", database)?.measurements == ActivityMeasurementsPayload(
            startedAt: nil, endedAt: t0.addingTimeInterval(5_400), activeSeconds: 300, elapsedSeconds: nil,
            distanceMetres: 1_000, averageWatts: nil))
    }

    /// Three months off after a long ride leaves muscle memory to pay. The
    /// sum's figures must be the very ones the skill tiles are drawn from.
    @Test func theSumBehindARideIsMadeOfTheFiguresItsTilesShow() async throws {
        let database = try IronroadDatabase.inMemory()
        try arrive(healthRow("health-old", activity: .cycling, start: -90 * 86_400, active: 10_800, metres: 75_000, duration: 10_800), database)
        try arrive(fastRide, database)
        // An account's tiles carry muscle memory once any of its entries is saved.
        try freeze("activity-health-old", at: t0, database)
        let store = SQLiteWorkoutHistoryStore(database: database)
        for frozen in [false, true] {
            if frozen { try freeze("activity-health-ride", at: t0.addingTimeInterval(3_960), database) }
            let detail = try #require(try await store.workout(id: "activity-health-ride", for: .owner))
            let bonus = bySkill(try #require(detail.bonusAttributions))
            #expect(bonus.values.reduce(0, +) > 1, "frozen: \(frozen): without muscle memory this proves nothing")
            let basis = try #require(detail.activity?.basis, "frozen: \(frozen)")
            #expect(abs(basis.baseXP - 11_578.3668) < 1e-6)
            #expect(basis.weekendMultiplier == 1 && basis.energyMultiplier == 1)
            let earned = Dictionary(uniqueKeysWithValues: basis.skills.map { ($0.skill, $0.earnedXP) })
            let memory = Dictionary(uniqueKeysWithValues: basis.skills.map { ($0.skill, $0.muscleMemoryXP) }).filter { $0.value > 0 }
            #expect(agree(earned, bySkill(detail.attributions)), "frozen: \(frozen)")
            #expect(agree(memory, bonus), "frozen: \(frozen)")
            let row = try #require(try await store.recentWorkouts(limit: 5, for: .owner).first { $0.id == "activity-health-ride" })
            #expect(abs(earned.values.reduce(0, +) + memory.values.reduce(0, +) - row.totalXPIncludingMuscleMemory) < 1e-6)
        }
    }

    /// The same time off, with the next row inside a gym workout. The workout
    /// shows that row's XP as its own, so its muscle memory belongs there too.
    @Test func aRowInsideAGymWorkoutBringsItsMuscleMemoryToThatWorkout() async throws {
        let database = try IronroadDatabase.inMemory()
        try arrive(healthRow("health-old", start: -90 * 86_400, active: 10_800, metres: 40_000, duration: 10_800), database)
        try seedHevyWorkout("w", database)
        try arrive(hevyRow(), database)
        try freeze("activity-health-old", at: t0, database)
        let store = SQLiteWorkoutHistoryStore(database: database)
        // The workout and its row are saved one after the other.
        for saved in [[], ["w"], ["w", "activity-hevy-w-4"]] {
            if let id = saved.last { try freeze(id, at: t0.addingTimeInterval(5_400), database) }
            let detail = try #require(try await store.workout(id: "w", for: .owner))
            let row = try #require(detail.activities?.first, "saved: \(saved)")
            let memory = Dictionary(uniqueKeysWithValues: try #require(row.basis).skills.map { ($0.skill, $0.muscleMemoryXP) })
                .filter { $0.value > 0 }
            #expect(!memory.isEmpty, "saved: \(saved): without muscle memory this proves nothing")
            #expect(agree(bySkill(detail.bonusAttributions ?? []), memory), "saved: \(saved)")
            let entry = try #require(try await store.recentWorkouts(limit: 5, for: .owner).first { $0.id == "w" })
            #expect(agree(bySkill(entry.bonusAttributions ?? []), memory), "saved: \(saved)")
            let paid = row.credited.reduce(0) { $0 + $1.xp } + memory.values.reduce(0, +)
            #expect(abs(entry.totalXPIncludingMuscleMemory - paid) < 1e-6, "saved: \(saved)")
        }
    }

    @Test func theLevelsInTheSumAreTheOnesHeldJustBefore() async throws {
        let database = try IronroadDatabase.inMemory()
        try arrive(healthRow("health-first", activity: .cycling, start: -86_400, active: 7_200, metres: 50_000, duration: 7_200), database)
        let held = try await database.writer.read { db in try readTotals(in: db, for: .owner) }
            .reduce(into: [String: Int]()) { $0[$1.skill.rawValue] = $1.level }
        #expect((held["endurance"] ?? 0) > (held["quads"] ?? 0) && (held["quads"] ?? 0) > 1)
        try arrive(fastRide, database)
        let basis = try #require(try receipt("activity-health-ride", database)?.basis)
        #expect(basis.skills.map(\.skill) == ["endurance", "quads", "glutes"])
        for line in basis.skills {
            #expect(line.levelBefore == held[line.skill], "\(line.skill)")
        }
    }

    /// Earned XP in every lifting skill: level 50, except `quads`.
    private func trainLifting(quads: Double, _ database: IronroadDatabase) async throws {
        let awards = SQLiteDerivedAwardStore(database: database, dropRoll: { 0.999 }, gearRoll: { _ in 0.999 },
                                             pilotDropRoll: { 0.999 })
        let source = try #require(DerivedAwardSources.source(id: "healthkit.workout.endurance"))
        for (index, skill) in Skill.lifting.enumerated() {
            let at = t0.addingTimeInterval(Double(index - 20) * 3_600)
            _ = try await awards.record(
                DerivedAwardRequest(awardID: "derived-past-\(skill.rawValue)", source: source.id, skill: skill,
                                    xp: skill == .quads ? quads : Double(LevelCurve.xp(forLevel: 50)), occurredAt: at, formulaVersion: 1),
                source: source, receivedAt: at, scoringVersion: 1, for: .owner)
        }
    }

    /// A muscle more than ten levels below the lifting average is paid at the
    /// average's level until it catches up. The sum still names the level it
    /// holds, whether the ride leaves it behind or closes the gap part-way.
    @Test(arguments: [8, 9], [
        (xp: Double(LevelCurve.xp(forLevel: 17)), level: 17), (xp: Double(LevelCurve.xp(forLevel: 39)) - 100, level: 38)
    ]) func aMuscleCatchingUpIsShownAtItsOwnLevel(versionID: Int, quads: (xp: Double, level: Int)) async throws {
        let version = try #require(ScoringVersion.supported(id: versionID))
        let database = try IronroadDatabase.inMemory()
        try await trainLifting(quads: quads.xp, database)
        try arrive(ActivityAwardRequest(record: fastRide.record, rulesVersion: version.id), database)
        let store = SQLiteWorkoutHistoryStore(database: database)
        for frozen in [false, true] {
            if frozen { try freeze("activity-health-ride", at: t0.addingTimeInterval(3_960), database) }
            let detail = try #require(try await store.workout(id: "activity-health-ride", for: .owner))
            let basis = try #require(detail.activity?.basis, "frozen: \(frozen)")
            #expect(basis.skills.map(\.skill) == ["endurance", "quads", "glutes"], "frozen: \(frozen)")
            #expect(basis.skills.map(\.levelBefore) == [1, quads.level, 50], "frozen: \(frozen)")
            for (line, skill) in zip(basis.skills, [Skill.endurance, .quads, .glutes]) {
                let own = version.levelMultiplier(for: skill, atLevel: try #require(line.levelBefore))
                #expect(abs(line.levelMultiplier - own) < 1e-9, "\(skill), frozen: \(frozen)")
            }
            let earned = Dictionary(uniqueKeysWithValues: basis.skills.map { ($0.skill, $0.earnedXP) })
            #expect(agree(earned, bySkill(detail.attributions)), "frozen: \(frozen)")
        }
    }

    /// Training that arrives late moves the level a later ride is graded at. The
    /// ride's saved entry keeps the level it was saved with, as it keeps its XP.
    @Test func aSavedEntryKeepsTheLevelsItWasSavedWith() async throws {
        let database = try IronroadDatabase.inMemory()
        try await trainLifting(quads: Double(LevelCurve.xp(forLevel: 17)), database)
        try arrive(ActivityAwardRequest(record: fastRide.record, rulesVersion: 9), database)
        try freeze("activity-health-ride", at: t0.addingTimeInterval(3_960), database)
        let late = healthRow("health-late", activity: .cycling, start: -3_600, active: 7_200, metres: 50_000, duration: 7_200)
        try arrive(ActivityAwardRequest(record: late.record, rulesVersion: 9), database)

        let regraded = try #require(try receipt("activity-health-ride", database)?.basis)
        #expect(try #require(regraded.skills[1].levelBefore) > 17, "the late ride must reach the quads, or this proves nothing")
        let detail = try #require(try await SQLiteWorkoutHistoryStore(database: database)
            .workout(id: "activity-health-ride", for: .owner))
        let saved = try #require(detail.activity?.basis)
        #expect(saved.skills.map(\.levelBefore) == [1, 17, 50])
        let earned = Dictionary(uniqueKeysWithValues: saved.skills.map { ($0.skill, $0.earnedXP) })
        #expect(agree(earned, bySkill(detail.attributions)))
    }

    /// Before version 8 no muscle was paid to catch up, so an activity graded
    /// then, with no levels kept, still has them read back out of its XP.
    @Test func anActivityWithNoLevelsKeptStillHasItsSum() async throws {
        let database = try IronroadDatabase.inMemory()
        try arrive(fastRide, database)
        let kept = try #require(try receipt("activity-health-ride", database)?.basis)
        try await database.writer.write { try $0.execute(sql: "UPDATE workout_base_award SET graded_levels_json = NULL") }
        #expect(try receipt("activity-health-ride", database)?.basis == kept)
    }

    /// A Hevy row with a distance then outranks the timed recording and pays
    /// the activity. The saved entry keeps the first recording's XP, so its
    /// facts and its sum must stay the first recording's too.
    @Test func aSavedEntryStillExplainsTheRecordingItWasPaidFor() async throws {
        let database = try IronroadDatabase.inMemory()
        try arrive(healthRow(metres: nil), database)
        try freeze("activity-health-a", at: t0.addingTimeInterval(4_000), database)
        try arrive(hevyRow(), database)

        let current = try #require(try receipt("activity-health-a", database))
        #expect(current.method == .performanceDistance)
        #expect(current.measurements?.distanceMetres == 1_000)
        #expect(current.basis?.creditedMinutes == 5)

        let store = SQLiteWorkoutHistoryStore(database: database)
        let detail = try #require(try await store.workout(id: "activity-health-a", for: .owner))
        let saved = try #require(detail.activity)
        #expect(saved.method == .durationEstimate)
        #expect(saved.measurements == ActivityMeasurementsPayload(
            startedAt: t0.addingTimeInterval(3_000), endedAt: t0.addingTimeInterval(3_320), activeSeconds: 305,
            elapsedSeconds: 320, distanceMetres: nil, averageWatts: nil))
        let basis = try #require(saved.basis)
        #expect(basis.estimateShare == 0.5)
        #expect(basis.paceFactor == nil)
        let earned = Dictionary(uniqueKeysWithValues: basis.skills.map { ($0.skill, $0.earnedXP) })
        #expect(agree(earned, bySkill(saved.credited)))
        #expect(agree(earned, bySkill(detail.attributions)))
    }

    /// A fuller copy from another device is written over the first recording.
    /// The saved entry keeps its first price, so it keeps that recording's
    /// facts and sum, whether that copy or Hevy's row pays now.
    @Test(arguments: [false, true]) func aSavedEntryStillExplainsItselfAfterAFullerCopy(hevyPays: Bool) async throws {
        let database = try IronroadDatabase.inMemory()
        try arrive(healthRow(metres: nil), database)
        try freeze("activity-health-a", at: t0.addingTimeInterval(4_000), database)
        if hevyPays { try arrive(hevyRow(), database) }
        let store = SQLiteWorkoutHistoryStore(database: database)
        let before = try #require(try await store.workout(id: "activity-health-a", for: .owner)?.activity)
        #expect(before.basis != nil && before.measurements?.distanceMetres == nil)
        let fuller = healthRow(metres: 1_200).record
        try await database.writer.write { db in
            _ = try raiseToFullerReading("health-a", with: fuller, at: t0.addingTimeInterval(5_000), in: db, for: .owner)
            #expect(try readActivityRecord(recordID: "health-a", in: db, for: .owner).distanceMetres == 1_200)
        }
        let after = try #require(try await store.workout(id: "activity-health-a", for: .owner)?.activity)
        #expect(after.basis == before.basis && after.measurements == before.measurements)
        #expect(after.method == before.method && after.explanation == before.explanation)
    }

    /// A later rescore moves which version grades the activity, never the XP its
    /// saved entry was given, so that entry keeps its own sum.
    @Test func aSavedEntryKeepsItsSumAfterALaterRescore() async throws {
        let database = try IronroadDatabase.inMemory()
        try arrive(fastRide, database)
        try freeze("activity-health-ride", at: t0.addingTimeInterval(3_960), database)
        try await database.writer.write { db in
            // Version 3 gave Endurance no level multiplier.
            try db.execute(sql: "UPDATE activity SET scoring_version = 3 WHERE activity_id = 'activity-health-ride'")
        }
        let detail = try #require(try await SQLiteWorkoutHistoryStore(database: database)
            .workout(id: "activity-health-ride", for: .owner))
        #expect(try #require(detail.activity?.basis).skills.map(\.levelBefore) == [1, 1, 1])
    }

    /// A Hevy row on a bonus weekend, in a workout paid at three quarters:
    /// both are steps of the sum, live and saved, and neither is mistaken for
    /// a level.
    @Test func aBonusWeekendAndTheWorkoutsEnergyAreNotReadAsALevel() async throws {
        let database = try IronroadDatabase.inMemory()
        let january = Date(timeIntervalSince1970: 1_735_689_600)
        try await SQLiteBonusWeekendStore(database: database).configure(enabled: true, at: january, seed: 42)
        let start = try await database.writer.read { db in
            Date(timeIntervalSince1970: try #require(try Double.fetchOne(
                db, sql: "SELECT MIN(starts_at) FROM bonus_weekend_schedule WHERE year = 2025")))
        }
        let end = start.addingTimeInterval(3_600)
        try await database.writer.write { db in
            try claimAward(workoutID: "w", kind: .earned, occurredAt: end, in: db, for: .owner)
            try writeWorkoutHistory(
                WorkoutDetailPayload(id: "w", title: "Full body", startedAt: start, endedAt: end,
                                     attributions: [], exercises: [], detailsAvailable: true, detailMessage: nil),
                scoringVersion: 6, to: db, for: .owner)
            try writeRecoveryEnergyWorkoutDebit(
                RecoveryEnergyWorkoutDebit(workoutID: "w", occurredAt: end, title: "Full body", cost: 10, formulaVersion: 1),
                pendingXPDeadlineAt: end.addingTimeInterval(999_999), finalizationPolicy: .energyEvidence, to: db, for: .owner)
        }
        try arrive(ActivityAwardRequest(record: ActivityRecord(
            recordID: "hevy-w-4", source: .hevy, sourceWorkoutID: "w", activity: .rowing, windowStart: start, windowEnd: end,
            windowIsExact: false, occurredAt: end, activeSeconds: 300, elapsedSeconds: nil, distanceMetres: 1_000,
            averageWatts: nil), rulesVersion: 6), database)
        try await database.writer.write { db in
            try db.execute(sql: """
                UPDATE recovery_energy_xp_outcome
                SET status = 'applied', pre_workout_balance = 20, tier = 'lowEnergy', multiplier_numerator = 3,
                    multiplier_denominator = 4, energy_rules_version = 1, store_instance_id = 'receipt-test',
                    ledger_revision = 1, workout_cursor = 1, computed_at = ?, evidence_status = 'complete', finalized_at = ?
                WHERE workout_id = 'w'
                """, arguments: [end.timeIntervalSince1970, end.timeIntervalSince1970])
        }
        let store = SQLiteWorkoutHistoryStore(database: database)
        for frozen in [false, true] {
            if frozen { try freeze("activity-hevy-w-4", at: end, database) }
            let row = try #require(try await store.workout(id: "w", for: .owner)?.activities?.first, "frozen: \(frozen)")
            #expect(row.bonusWeekend != nil, "frozen: \(frozen)")
            let basis = try #require(row.basis, "frozen: \(frozen)")
            #expect(basis.weekendMultiplier == 1.5, "frozen: \(frozen)")
            #expect(basis.energyMultiplier == 0.75, "frozen: \(frozen)")
            #expect(abs(basis.baseXP - 700) < 1e-6, "frozen: \(frozen)")
            #expect(basis.skills.map(\.levelBefore) == [1, 1, 1, 1], "frozen: \(frozen)")
            let conditioning = try #require(basis.skills.first)
            #expect(abs(conditioning.earnedXP - 700 * 1.5 * 0.75 * ScoringVersion.v6.levelMultiplier(forLevel: 1)) < 1e-6)
        }
    }

    /// The facts explain an award; they are not the award. A record this
    /// server cannot read takes them away and leaves the receipt standing.
    @Test func aRecordingThatCannotBeReadCostsTheFactsAndNotTheReceipt() async throws {
        let database = try IronroadDatabase.inMemory()
        try arrive(fastRide, database)
        let whole = try #require(try receipt("activity-health-ride", database))
        try await database.writer.write { db in
            try db.execute(sql: "UPDATE activity_record SET activity_type = 'unicycling' WHERE record_id = 'health-ride'")
        }
        let partial = try #require(try receipt("activity-health-ride", database))
        #expect(partial.credited == whole.credited)
        #expect(partial.measurements == nil)
        #expect(partial.basis == nil)
    }
}
