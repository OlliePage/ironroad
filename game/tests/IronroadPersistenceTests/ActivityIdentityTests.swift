import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing
@testable import IronroadPersistence

// hevyRow, healthRow, arrive, state and t0 live in ActivityIdentityTestSupport.swift,
// shared with ActivitySettlementTests and ActivityAnswerRouteTests.

@Suite("Activity identity: linking, revision and settlement")
struct ActivityIdentityTests {

    @Test func activityRevisionIsARecordableProjectionReason() throws {
        let database = try IronroadDatabase.inMemory()
        try database.writer.write { db in
            _ = try recordProjectionRun(reason: .activityRevision, now: Date(timeIntervalSince1970: 1_758_300_000),
                                        workoutsReplayed: 0, levelsChanged: [:], in: db, for: .owner)
        }
    }

    // MARK: Task 3 — resolve as founded, linked or pending

    @Test func crossSourceOrderDoesNotDoubleAward() throws {
        for order in [[hevyRow(), healthRow()], [healthRow(), hevyRow()]] {
            let database = try IronroadDatabase.inMemory()
            for request in order { try arrive(request, database) }
            let result = try state(database)
            #expect(result.activities == 1 && result.paidIDs.count == 1)
            let records = try database.writer.read { db in
                try String.fetchAll(db, sql: "SELECT link_state FROM activity_record ORDER BY link_state")
            }
            #expect(records == ["founding", "linked"])
        }
    }

    @Test func linkedAwardIsIndependentOfArrivalOrder() throws {
        let a = try IronroadDatabase.inMemory(), b = try IronroadDatabase.inMemory()
        try arrive(hevyRow(), a); try arrive(healthRow(watts: 110), a)
        try arrive(healthRow(watts: 110), b); try arrive(hevyRow(), b)
        #expect(try state(a).base == state(b).base)
        #expect(try state(a).base["conditioning"] != nil)
    }

    @Test func doubtfulCandidateIsPaidOnceAndAsks() throws {
        let database = try IronroadDatabase.inMemory()
        try arrive(hevyRow(), database)
        let before = try state(database)
        #expect(try arrive(healthRow(metres: 800), database).kind == .pending(activityID: "activity-hevy-w-4"))
        #expect(try state(database).base == before.base)
        #expect(try state(database).activities == 1)
    }

    @Test func unansweredQuestionStaysCountedOnceThroughReplay() throws {
        let database = try IronroadDatabase.inMemory()
        try arrive(hevyRow(), database); try arrive(healthRow(metres: 800), database)
        try database.writer.write { db in
            try performReplay(anchor: nil, reason: .devReplay, now: t0.addingTimeInterval(86_400 * 30), in: db, for: .owner)
        }
        #expect(try state(database).paidIDs == ["activity-hevy-w-4"])
    }

    @Test func historicalRowsWithoutIdentityAreNeverMatched() async throws {
        let database = try IronroadDatabase.inMemory()
        // A legacy v5 Health award for the same row, recorded before the switch.
        let source = DerivedAwardSources.source(id: "healthkit.workout.conditioning")!
        _ = try await SQLiteDerivedAwardStore(database: database, pilotDropRoll: { 0.999 }).record(
            DerivedAwardRequest(awardID: "derived-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2", source: source.id,
                                skill: .conditioning, xp: 500, occurredAt: t0.addingTimeInterval(3320), formulaVersion: 5),
            source: source, receivedAt: t0.addingTimeInterval(3320), for: .owner)
        guard case .founded = try arrive(hevyRow(), database).kind else { Issue.record("expected a new activity"); return }
    }

    // MARK: Task 4 — linking re-prices under the stamped rules

    @Test func richerLateEvidenceRevisesTheAwardEitherWay() throws {
        let database = try IronroadDatabase.inMemory()
        try arrive(hevyRow(active: 300, metres: nil), database)          // duration estimate
        let estimated = try state(database).base["conditioning"]!
        try arrive(healthRow(), database)                                 // distance with time
        let measured = try state(database).base["conditioning"]!
        #expect(measured != estimated)
        let revisions = try database.writer.read { db in
            try Row.fetchAll(db, sql: "SELECT revision, cause, scored_record_id FROM activity_revision ORDER BY revision")
        }
        #expect(revisions.map { $0["cause"] as String } == ["initial", "linked"])
        #expect((revisions[1]["scored_record_id"] as String) == "health-a")
    }

    @Test func linkWithoutAChangeStillAuditsBothSources() throws {
        let database = try IronroadDatabase.inMemory()
        try arrive(healthRow(), database)
        let before = try state(database).base
        try arrive(hevyRow(), database)                                  // same rank, Health keeps paying
        #expect(try state(database).base == before)
        #expect(try database.writer.read { db in try Int.fetchOne(db, sql: "SELECT MAX(revision) FROM activity_revision") } == 2)
    }

    @Test func linkRevisionEarlierThanTheIngestAnchorIsReplayed() throws {
        let database = try IronroadDatabase.inMemory()
        try arrive(healthRow(metres: nil), database)                    // Health founds at t0+3320, active time only
        try database.writer.write { db in
            // The Hevy commit replays from its own end (t0+5400), later than the activity.
            let resolution = try resolveActivity(hevyRow(), causeKey: "k", recordedAt: t0.addingTimeInterval(5400), bodyMassResolver: { _, _, _ in nil }, in: db, for: .owner)
            let anchor = min(t0.addingTimeInterval(5400), resolution.replayAnchor ?? .distantFuture)
            try performReplay(anchor: anchor, reason: .hevyImport, now: t0.addingTimeInterval(5400), in: db, for: .owner)
        }
        let paid = try database.writer.read { db in
            try Double.fetchOne(db, sql: "SELECT xp FROM xp_event WHERE workout_id = 'activity-health-a' AND skill = 'conditioning'")
        }
        let expectedBase = try ActivityScoring.score(hevyRow().record.evidence(), version: .v6).skillShares[.conditioning]!
        let p = ScoringVersion.v6.levelMultiplier(forLevel: 1)
        #expect(abs((paid ?? 0) - expectedBase * p) < 1e-6)
    }

    // Owner decision 1 (addendum Task A3): the Energy tier follows the
    // founding record and a link never moves it, whichever record founded.
    @Test func linkNeverChangesTheEnergyTier() throws {
        let hevyFirst = try IronroadDatabase.inMemory(), healthFirst = try IronroadDatabase.inMemory()
        try arrive(hevyRow(), hevyFirst); try arrive(healthRow(), hevyFirst)
        try arrive(healthRow(), healthFirst); try arrive(hevyRow(), healthFirst)
        func tier(_ database: IronroadDatabase) throws -> String? {
            try database.writer.read { db in try String.fetchOne(db, sql: "SELECT energy_workout_id FROM activity") as String? }
        }
        #expect(try tier(hevyFirst) == "w")
        #expect(try tier(healthFirst) == nil)
    }

    // MARK: Task 6 — D5: what a revision moves, what stands, atomicity

    @Test func revisionLeavesKineticsAndDropsStanding() async throws {
        let database = try IronroadDatabase.inMemory()
        // `kinetics_policy.enabled_at` is stamped with the real wall clock at
        // migration time; this fixture's calendar (19 September 2025) predates
        // that, so Kinetics would never forge without this override.
        try await database.writer.write { try $0.execute(sql: "UPDATE kinetics_policy SET enabled_at = 0") }
        // Health founds first with rewards, from duration only: an estimate
        // of 140 × (320 / 60) × 0.5 ≈ 373 base XP for rowing.
        let uuid = "8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2"
        let submission = HealthActivitySubmission(
            submissionID: "health-\(uuid)", workoutUUID: uuid, sourceRevision: 1, activity: .rowing,
            startedAt: t0.addingTimeInterval(3000), endedAt: t0.addingTimeInterval(3320),
            activeSeconds: nil, distanceMetres: nil, averageWatts: nil, method: .durationEstimate,
            heartRateBaseXP: nil, formulaVersion: 6)
        let record = try HealthActivities.validate(submission, now: t0.addingTimeInterval(3400))
        _ = try await SQLiteHealthActivityStore(database: database, dropRoll: { 0 }, pilotDropRoll: { 0.999 })
            .record(submission, record: record, receivedAt: t0.addingTimeInterval(3400), for: .owner)
        // It settled as it was recorded (no settlement window since
        // 15 October 2026), so there is already loot to protect.
        #expect(try await database.writer.read({ db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM activity_settlement")
        }) == 1)
        func rewards() async throws -> [String] {
            try await database.writer.read { db in
                try Row.fetchAll(db, sql: "SELECT * FROM kinetics_forge ORDER BY workout_id").map(\.description)
                    + Row.fetchAll(db, sql: "SELECT * FROM session_drop ORDER BY workout_id, item_id").map(\.description)
                    + Row.fetchAll(db, sql: "SELECT * FROM skill_pet ORDER BY skill").map(\.description)
            }
        }
        let before = try await rewards()
        #expect(!before.isEmpty)
        let baseBefore = try state(database).base["conditioning"]!
        // A slow Hevy row, 500 m in 5:00 (speed factor 0.5, 175 base XP):
        // nothing comparable, so it is doubtful; Same makes it pay, because
        // distance with time outranks duration only. The award falls.
        try arrive(hevyRow(active: 300, metres: 500), database)
        _ = try await database.writer.write { db in
            try answerActivityQuestion(recordID: "hevy-w-4", answer: .same, answeredAt: t0.addingTimeInterval(9000),
                                       bodyMassResolver: { _, _, _ in nil }, in: db, for: .owner)
        }
        try await database.writer.write { db in
            try performReplay(anchor: nil, reason: .devReplay, now: t0.addingTimeInterval(86_400), in: db, for: .owner)
        }
        #expect(try state(database).base["conditioning"]! < baseBefore)
        #expect(try await rewards() == before)
    }

    @Test func revisionIsNotANewSession() throws {
        let database = try IronroadDatabase.inMemory()
        try arrive(hevyRow(active: 300, metres: nil), database)
        let before = try database.writer.read { db in
            (try Double.fetchOne(db, sql: "SELECT occurred_at FROM activity")!,
             try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM correction_event")!)
        }
        try arrive(healthRow(), database)
        let after = try database.writer.read { db in
            (try Double.fetchOne(db, sql: "SELECT occurred_at FROM activity")!,
             try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM correction_event")!)
        }
        #expect(after == before)
    }

    @Test func correctionIsAtomicAndIdempotent() throws {
        let database = try IronroadDatabase.inMemory()
        try arrive(hevyRow(active: 300, metres: nil), database)
        let snapshot = try database.writer.read { db in try Row.fetchAll(db, sql: "SELECT * FROM xp_event ORDER BY id").map(\.description) }
        #expect(throws: ActivityRevisionFailpointError.injected) {
            try database.writer.write { db in
                _ = try resolveActivity(healthRow(), causeKey: "k", recordedAt: t0, failpoint: .afterRevisionRow, bodyMassResolver: { _, _, _ in nil }, in: db, for: .owner)
            }
        }
        #expect(try database.writer.read { db in try Row.fetchAll(db, sql: "SELECT * FROM xp_event ORDER BY id").map(\.description) } == snapshot)
        #expect(try database.writer.read { db in try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM activity_record") } == 1)
        try arrive(healthRow(), database)
        try arrive(healthRow(), database)
        #expect(try database.writer.read { db in try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM activity_revision") } == 2)
    }

    @Test func replayFromScratchMatchesIncrementalState() throws {
        let database = try IronroadDatabase.inMemory()
        try arrive(hevyRow(3, active: 300, metres: nil), database)
        try arrive(hevyRow(4), database)
        try arrive(healthRow(), database)
        try arrive(healthRow("health-b", start: 3400, metres: 700), database)
        func projected() throws -> [String] {
            try database.writer.read { db in
                try Row.fetchAll(db, sql: "SELECT workout_id, skill, xp FROM xp_event ORDER BY workout_id, skill").map(\.description)
                    + Row.fetchAll(db, sql: "SELECT workout_id, skill, xp_bonus FROM muscle_memory_event ORDER BY workout_id, skill").map(\.description)
            }
        }
        let incremental = try projected()
        try database.writer.write { db in
            try performReplay(anchor: nil, reason: .devReplay, now: t0.addingTimeInterval(86_400), in: db, for: .owner)
        }
        #expect(try projected() == incremental)
    }

    // MARK: Task 7 — "Same activity?" answers

    @Test func sameAnswerLinksAndRevises() throws {
        let database = try IronroadDatabase.inMemory()
        try arrive(hevyRow(active: 300, metres: nil), database)
        try arrive(healthRow(active: 250), database)                     // active 17 % apart: doubtful
        let outcome = try database.writer.write { db in
            try answerActivityQuestion(recordID: "health-a", answer: .same, answeredAt: t0.addingTimeInterval(9000), bodyMassResolver: { _, _, _ in nil }, in: db, for: .owner)
        }
        guard case .answered = outcome else { Issue.record("\(outcome)"); return }
        #expect(try database.writer.read { db in try String.fetchOne(db, sql: "SELECT link_state FROM activity_record WHERE record_id = 'health-a'") } == "linked")
        #expect(try state(database).activities == 1)
    }

    @Test func separateAnswerPaysTheSecondAsItsOwnAward() throws {
        let database = try IronroadDatabase.inMemory()
        try arrive(hevyRow(), database)
        try arrive(healthRow(metres: 800), database)
        _ = try database.writer.write { db in
            try answerActivityQuestion(recordID: "health-a", answer: .separate, answeredAt: t0.addingTimeInterval(9000), bodyMassResolver: { _, _, _ in nil }, in: db, for: .owner)
        }
        let result = try state(database)
        #expect(result.activities == 2)
        #expect(result.paidIDs == ["activity-hevy-w-4", "activity-health-a"])
        let rewards = try database.writer.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM session_drop_roll WHERE workout_id = 'activity-health-a'")
        }
        #expect(rewards != 0)
    }

    @Test func answersAreIdempotentAndFinal() throws {
        let database = try IronroadDatabase.inMemory()
        try arrive(hevyRow(), database)
        try arrive(healthRow(metres: 800), database)
        func answer(_ a: ActivityAnswer) throws -> IronroadPersistence.ActivityAnswerOutcome {
            try database.writer.write { db in
                try answerActivityQuestion(recordID: "health-a", answer: a, answeredAt: t0.addingTimeInterval(9000), bodyMassResolver: { _, _, _ in nil }, in: db, for: .owner)
            }
        }
        guard case .answered = try answer(.separate) else { Issue.record("first"); return }
        guard case .duplicate = try answer(.separate) else { Issue.record("repeat"); return }
        #expect(try answer(.same) == .conflict)
        #expect(try state(database).activities == 2)
    }

    /// Review finding 10 (PR #187, 28 Sep 2026), fixed before the flag goes
    /// on: a repeated Separate answer used to return only the revision row's
    /// own activity (`[newActivityID]`), dropping the pending activity the
    /// record left behind that the first answer named
    /// (`[pendingActivityID, newActivityID]`) —
    /// `ActivityAnswerReceiptPayload`'s own doc comment promises both ids
    /// for Separate, first answer or retry. A client reconciling by
    /// `activityIDs` after a retried request must see the identical shape.
    @Test func repeatedSeparateAnswerReturnsTheSameTwoActivityIDsAsTheFirst() throws {
        let database = try IronroadDatabase.inMemory()
        try arrive(hevyRow(), database)
        try arrive(healthRow(metres: 800), database)
        func answer() throws -> ActivityAnswerReceiptPayload {
            let outcome = try database.writer.write { db in
                try answerActivityQuestion(recordID: "health-a", answer: .separate, answeredAt: t0.addingTimeInterval(9000),
                                           bodyMassResolver: { _, _, _ in nil }, in: db, for: .owner)
            }
            switch outcome {
            case .answered(let receipt), .duplicate(let receipt): return receipt
            default: Issue.record("\(outcome)"); throw ActivityRevisionFailpointError.injected
            }
        }
        let first = try answer()
        let repeatAnswer = try answer()
        #expect(first.duplicate == false)
        #expect(repeatAnswer.duplicate == true)
        #expect(first.activityIDs.count == 2)
        #expect(repeatAnswer.activityIDs == first.activityIDs)
        #expect(repeatAnswer.activityIDs == ["activity-hevy-w-4", "activity-health-a"])
    }
}
