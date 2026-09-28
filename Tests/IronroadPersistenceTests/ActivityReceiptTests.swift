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

    /// Review fix (finding 1, PR #187, 28 Sep 2026): a Hevy-held activity's
    /// credited XP is stored under its own ledger id
    /// (`SQLiteActivitySettlement`'s `awardID: activityID`), so
    /// `workout(id:)`'s own wire total deliberately stays the raw,
    /// activity-excluding figure — both apps fold the matching receipt's
    /// `credited` XP back in for display instead (`ActivityReceiptLookup`,
    /// `Apps/Shared/ActivityReceiptLookup.swift`), which is what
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

        // The single-source Hevy-founded activity needs its deadline to
        // pass before it settles and earns an xp_award row at all
        // (`resolveActivity`'s isComplete requires both sources).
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

    @Test func findsAppearOnlyOnceSettled() throws {
        // Two records complete an activity immediately on link, so a
        // single-source one is what shows the pre-settlement state.
        let single = try IronroadDatabase.inMemory()
        try arrive(hevyRow(), single)
        let receiptBefore = try #require(try receipt("activity-hevy-w-4", single))
        #expect(receiptBefore.settled == false)
        #expect(receiptBefore.finds.isEmpty)
        _ = try single.writer.write { db in
            try settleDueActivities(now: t0.addingTimeInterval(90_000),
                                    rules: .init(clueScrollRules: .default, randomEventsEnabled: false, randomEventRules: .default),
                                    finalizer: SQLiteWorkoutOutcomeFinalizer(content: EnglishWorkoutOutcomeContentV1(), deliveryCreationEnabled: false),
                                    bodyMassResolver: { _, _, _ in nil }, in: db, for: .owner)
        }
        let receiptAfter = try #require(try receipt("activity-hevy-w-4", single))
        #expect(receiptAfter.settled == true)
        let storedDrops = try single.writer.read { db in
            try Row.fetchAll(db, sql: "SELECT item_id, quantity FROM session_drop WHERE workout_id = 'activity-hevy-w-4' ORDER BY item_id")
                .map { SessionDropItemPayload(itemID: $0["item_id"], quantity: $0["quantity"]) }
        }
        #expect(receiptAfter.finds == storedDrops)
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
}
