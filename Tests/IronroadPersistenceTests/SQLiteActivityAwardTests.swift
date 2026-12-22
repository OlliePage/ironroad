import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing
@testable import IronroadPersistence

@Suite("SQLite activity awards")
struct SQLiteActivityAwardTests {

    @Test func activityTablesExistWithTheirKeys() throws {
        let database = try IronroadDatabase.inMemory()
        try database.writer.read { db in
            for table in ["activity", "activity_award_skill", "activity_record", "activity_revision"] {
                #expect(try db.tableExists(table), "\(table) missing")
            }
            let recordColumns = Set(try db.columns(in: "activity_record").map(\.name))
            #expect(recordColumns.isSuperset(of: [
                "user_id", "record_id", "activity_id", "source", "source_workout_id", "activity_type",
                "window_start", "window_end", "window_is_exact", "occurred_at", "active_seconds",
                "elapsed_seconds", "distance_metres", "average_watts", "heart_rate_base_xp",
                "rules_version", "link_state", "recorded_at",
            ]))
            let activityColumns = Set(try db.columns(in: "activity").map(\.name))
            #expect(activityColumns.isSuperset(of: [
                "user_id", "activity_id", "activity_type", "occurred_at", "scoring_version", "rules_version",
                "revision", "scored_record_id", "method", "explanation", "speed_factor", "founding_base_xp",
            ]))
        }
    }

    private static let end = Date(timeIntervalSince1970: 86_400 * 20_350 + 11 * 3600)

    private static func row(_ id: String = "hevy-w-4", metres: Double? = 1000, seconds: Double? = 300,
                            activity: ActivityType = .rowing, at: Date = end) -> ActivityAwardRequest {
        ActivityAwardRequest(record: ActivityRecord(
            recordID: id, source: .hevy, sourceWorkoutID: "w", activity: activity,
            windowStart: at.addingTimeInterval(-5400), windowEnd: at, windowIsExact: false, occurredAt: at,
            activeSeconds: seconds, elapsedSeconds: nil, distanceMetres: metres, averageWatts: nil
        ), rulesVersion: 6)
    }

    private static func found(_ request: ActivityAwardRequest, in database: IronroadDatabase) throws -> ActivityScore? {
        try database.writer.write { db in
            let score = try writeFoundingActivity(request, causeKey: "test:\(request.record.recordID)",
                                                  recordedAt: request.record.occurredAt, in: db, for: .owner)
            try performReplay(anchor: request.record.occurredAt, reason: .hevyImport,
                              now: request.record.occurredAt, in: db, for: .owner)
            return score
        }
    }

    private static func earned(_ id: String, _ database: IronroadDatabase) throws -> [Skill: Double] {
        try database.writer.read { db in
            try Row.fetchAll(db, sql: "SELECT skill, xp FROM xp_event WHERE workout_id = ? AND kind = 'earned'",
                             arguments: [id]).reduce(into: [:]) { $0[Skill(rawValue: $1["skill"])!] = $1["xp"] }
        }
    }

    @Test func foundingActivityPaysTheSignedOffSplitGradedByP() throws {
        let database = try IronroadDatabase.inMemory()
        let score = try #require(try Self.found(Self.row(), in: database))
        #expect(abs(score.baseXP - 700) < 1e-9)
        let paid = try Self.earned("activity-hevy-w-4", database)
        let version = ScoringVersion.v6
        for (skill, base) in [(Skill.conditioning, 700.0), (.back, 231), (.hamstrings, 231), (.core, 231)] {
            let p = version.skillsTakingLevelMultiplier.contains(skill) ? version.levelMultiplier(forLevel: 1) : 1
            #expect(abs((paid[skill] ?? 0) - base * p) < 1e-6, "\(skill)")
        }
        let revisions = try database.writer.read { db in
            try Row.fetchAll(db, sql: "SELECT revision, cause FROM activity_revision WHERE activity_id = ?",
                             arguments: ["activity-hevy-w-4"])
        }
        #expect(revisions.count == 1 && (revisions[0]["cause"] as String) == "initial")
    }

    /// An outing that feeds a neglected leg skill is graded like a workout:
    /// under v8 that skill's share takes the lifting average's `P`, and
    /// nothing else on the award moves.
    @Test(arguments: [7, 8]) func aNeglectedLegSkillTakesTheAveragesMultiplierFromV8(_ version: Int) async throws {
        let database = try IronroadDatabase.inMemory()
        let awards = SQLiteDerivedAwardStore(database: database, dropRoll: { 0.999 }, gearRoll: { _ in 0.999 },
                                             pilotDropRoll: { 0.999 })
        // Every lifting skill but quads at level 50, under v1, which has no `P`.
        for (index, skill) in Skill.lifting.filter({ $0 != .quads }).enumerated() {
            let at = Self.end.addingTimeInterval(Double(index - 20) * 3600)
            _ = try await awards.record(
                DerivedAwardRequest(awardID: "derived-past-\(skill.rawValue)", source: "healthkit.workout.endurance", skill: skill,
                                    xp: Double(LevelCurve.xp(forLevel: 50)), occurredAt: at, formulaVersion: 1),
                source: try #require(DerivedAwardSources.source(id: "healthkit.workout.endurance")),
                receivedAt: at, scoringVersion: 1, for: .owner)
        }
        let run = Self.row(metres: 5000, seconds: 1500, activity: .running)
        let score = try #require(try Self.found(ActivityAwardRequest(record: run.record, rulesVersion: version), in: database))
        let paid = try Self.earned("activity-hevy-w-4", database)

        func p(_ level: Double) -> Double { (1089 + level * level) / 1089 }
        let multipliers: [Skill: Double] = [
            .endurance: p(1), .conditioning: p(1), .calves: p(50), .hamstrings: p(50),
            .quads: version == 8 ? p(501.0 / 11) : p(1), // (10 × 50 + 1) / 11 = 45.54…
        ]
        #expect(score.skillShares[.quads] != nil)
        #expect(Set(paid.keys) == Set(score.skillShares.keys))
        for (skill, base) in score.skillShares {
            #expect(abs((paid[skill] ?? 0) - base * (multipliers[skill] ?? 0)) < 1e-6, "\(skill)")
        }
        try await database.writer.write { db in
            try performReplay(anchor: nil, reason: .devReplay, now: Self.end, in: db, for: .owner)
        }
        #expect(try Self.earned("activity-hevy-w-4", database) == paid)
    }

    @Test func providerRetryIsIdempotent() throws {
        let database = try IronroadDatabase.inMemory()
        _ = try Self.found(Self.row(), in: database)
        #expect(try Self.found(Self.row(), in: database) == nil)
        let counts = try database.writer.read { db in
            (try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM activity")!,
             try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM activity_record")!,
             try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM xp_event WHERE workout_id = 'activity-hevy-w-4'")!)
        }
        #expect(counts == (1, 1, 4))
    }

    @Test func replayNeverRescoresActivityEvidence() throws {
        let database = try IronroadDatabase.inMemory()
        _ = try Self.found(Self.row(), in: database)
        let before = try Self.earned("activity-hevy-w-4", database)
        try database.writer.write { db in
            try db.execute(sql: "UPDATE activity_record SET distance_metres = 5000")
            try performReplay(anchor: nil, reason: .devReplay, now: Self.end, in: db, for: .owner)
        }
        #expect(try Self.earned("activity-hevy-w-4", database) == before)
    }

    @Test func activityWorkoutLogRowIsNotReplayedAsAHevyWorkout() throws {
        let database = try IronroadDatabase.inMemory()
        _ = try Self.found(Self.row(), in: database)
        // Would throw missingHistoricalAdaptation if the workout loop read it.
        try database.writer.write { db in
            try performReplay(anchor: nil, reason: .devReplay, now: Self.end, in: db, for: .owner)
        }
    }

    @Test func unscoreableRowIsRecordedWithItsReasonAndNoXP() throws {
        let database = try IronroadDatabase.inMemory()
        let score = try #require(try Self.found(Self.row(metres: 1000, seconds: nil), in: database))
        #expect(score.method == .invalid && score.explanation == .distanceWithoutActiveTime)
        #expect(try Self.earned("activity-hevy-w-4", database).isEmpty)
        let explanation = try database.writer.read { db in
            try String.fetchOne(db, sql: "SELECT explanation FROM activity")
        }
        #expect(explanation == ActivityScoreCopy.distanceWithoutActiveTime.rawValue)
    }

    @Test func flexibilityContinuesTheDailyCurve() throws {
        let database = try IronroadDatabase.inMemory()
        let morning = Self.end.addingTimeInterval(-4 * 3600)
        _ = try Self.found(Self.row("hevy-a-0", metres: nil, seconds: 45 * 60, activity: .yoga, at: morning), in: database)
        let second = try #require(try Self.found(
            Self.row("hevy-b-0", metres: nil, seconds: 30 * 60, activity: .yoga, at: Self.end), in: database))
        #expect(abs(second.baseXP - (15 + 7.5) * 68) < 1e-9)
    }

    @Test func aVersionWithoutActivityRulesIsRefused() throws {
        let database = try IronroadDatabase.inMemory()
        let request = ActivityAwardRequest(record: Self.row().record, rulesVersion: 5)
        #expect(throws: ActivityScoring.Error.versionHasNoActivityRules(versionID: 5)) {
            try database.writer.write { db in
                try writeFoundingActivity(request, causeKey: "k", recordedAt: Self.end, in: db, for: .owner)
            }
        }
    }

    /// Review fix (finding 2, PR #228, 28 Sep 2026): a Hevy-founded
    /// activity's own synthetic id used to list on its own row too — the
    /// double-listing the review caught (list rows summing 8256.0 against
    /// 6827.6 in skill totals). Its receipt belongs inside its parent Hevy
    /// workout's own row instead (owner decision 6), so the list must never
    /// show this id at all. This fixture never seeds "w"'s own `xp_award`
    /// row (`Self.found` only writes the activity's), so the list comes
    /// back empty here; a real Hevy workout always carries its own award,
    /// which is what `ActivityReceiptTests.hevyWorkoutListTotalIncludesItsActivityCredit`
    /// covers with "w" seeded.
    @Test func aHevyFoundedActivityNeverListsItsOwnRow() async throws {
        let database = try IronroadDatabase.inMemory()
        // Review fix (finding 5, PR #228 re-review, 28 Sep 2026): the
        // exclusion now requires the parent Hevy workout's own `workout_log`
        // row to exist and be live (a real Hevy touch always has one in
        // production) — seeded here so this test exercises that path
        // rather than the "no parent row at all" one, which is not a real
        // shape and belongs to `aDeletedHevyWorkoutsActivityFallsBackToItsOwnRow`
        // (`ActivityReceiptTests.swift`) instead.
        try await database.writer.write { db in
            try claimAward(workoutID: "w", kind: .earned, occurredAt: Self.end, in: db, for: .owner)
            try writeWorkoutHistory(
                WorkoutDetailPayload(id: "w", title: "Full body", startedAt: Self.end.addingTimeInterval(-5400), endedAt: Self.end,
                                     attributions: [], exercises: [], detailsAvailable: true, detailMessage: nil),
                scoringVersion: 6, to: db, for: .owner
            )
        }
        _ = try Self.found(Self.row(), in: database)
        let store = SQLiteWorkoutHistoryStore(database: database)
        let recent = try await store.recentWorkouts(limit: 10, for: .owner)
        #expect(!recent.contains { $0.id == "activity-hevy-w-4" })
        let detail = try #require(try await store.workout(id: "activity-hevy-w-4", for: .owner))
        #expect(detail.exercises.isEmpty)
    }

    @Test func rescoreNeverBackpaysOrRepricesActivities() async throws {
        let database = try IronroadDatabase.inMemory()
        _ = try Self.found(Self.row(), in: database)
        let before = try await database.writer.read { db in
            try Row.fetchAll(db, sql: "SELECT skill, base_xp FROM activity_award_skill ORDER BY skill").map(\.description)
        }
        _ = try await SQLiteProjectionStore(database: database)
            .rescore(toScoringVersion: 5, operationID: "restamp-test", now: Self.end.addingTimeInterval(60), for: .owner)
        // Pulls the row into an owned SQLiteTestRowSnapshot inside the read
        // closure, rather than returning a raw Row: GRDB marks Row's
        // Sendable conformance unavailable, and a stricter compiler now
        // catches a non-Sendable value crossing this closure's actor
        // boundary where an older toolchain only warned. Uses the shared
        // snapshot helper (qa-xcode27-test-compile sweep), the same idiom
        // this suite already uses elsewhere for the same reason.
        let after = try await database.writer.read { db in
            (try Row.fetchAll(db, sql: "SELECT skill, base_xp FROM activity_award_skill ORDER BY skill").map(\.description),
             try SQLiteTestRowSnapshot.fetchOne(db, sql: "SELECT scoring_version, rules_version FROM activity")!,
             try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM activity")!)
        }
        #expect(after.0 == before)
        #expect((after.1["scoring_version"] as Int) == 5 && (after.1["rules_version"] as Int) == 6)
        #expect(after.2 == 1)
    }

    // MARK: - Addendum Task A3: a Hevy-founded activity's Energy tier

    private static func healthRow(_ id: String = "health-a", metres: Double? = 990, seconds: Double? = 305, at: Date = end) -> ActivityAwardRequest {
        ActivityAwardRequest(record: ActivityRecord(
            recordID: id, source: .health, sourceWorkoutID: id, activity: .rowing,
            windowStart: at.addingTimeInterval(-320), windowEnd: at, windowIsExact: true, occurredAt: at,
            activeSeconds: seconds, elapsedSeconds: 320, distanceMetres: metres, averageWatts: nil
        ), rulesVersion: 6)
    }

    private static func seedPendingEnergyOutcome(workoutID: String, in db: Database) throws {
        try claimAward(workoutID: workoutID, kind: .earned, occurredAt: Self.end, in: db, for: .owner)
        try writeWorkoutHistory(
            WorkoutDetailPayload(id: workoutID, title: workoutID, startedAt: Self.end.addingTimeInterval(-5400), endedAt: Self.end,
                                 attributions: [], exercises: [], detailsAvailable: true, detailMessage: nil),
            scoringVersion: 6, to: db, for: .owner
        )
        try writeRecoveryEnergyWorkoutDebit(
            RecoveryEnergyWorkoutDebit(workoutID: workoutID, occurredAt: Self.end, title: workoutID, cost: 10, formulaVersion: 1),
            pendingXPDeadlineAt: Self.end.addingTimeInterval(999_999_999), finalizationPolicy: .immediateNeutral, to: db, for: .owner
        )
    }

    private static func applyEnergy(workoutID: String, numerator: Int, denominator: Int, in db: Database) throws {
        try db.execute(sql: """
            UPDATE recovery_energy_xp_outcome
            SET status = 'applied', pre_workout_balance = 100, tier = 'freshLegs',
                multiplier_numerator = ?, multiplier_denominator = ?, energy_rules_version = 1,
                store_instance_id = 'a3-test', ledger_revision = 1, workout_cursor = 1,
                computed_at = ?, evidence_status = 'complete', finalized_at = ?
            WHERE user_id = ? AND workout_id = ?
            """, arguments: [numerator, denominator, Self.end.timeIntervalSince1970, Self.end.timeIntervalSince1970,
                             UserID.owner.rawValue, workoutID])
    }

    private static func creditedTotal(_ skill: Skill, _ database: IronroadDatabase) throws -> Double {
        try database.writer.read { db in try readTotals(in: db, for: .owner) }
            .first { $0.skill == skill }?.total ?? 0
    }

    @Test func hevyFoundedActivityTakesItsWorkoutsEnergyTier() throws {
        let database = try IronroadDatabase.inMemory()
        try database.writer.write { db in try Self.seedPendingEnergyOutcome(workoutID: "w", in: db) }
        _ = try Self.found(Self.row(), in: database)
        try database.writer.write { db in try Self.applyEnergy(workoutID: "w", numerator: 3, denominator: 4, in: db) }
        try database.writer.write { db in
            try performReplay(anchor: nil, reason: .devReplay, now: Self.end.addingTimeInterval(3600), in: db, for: .owner)
        }
        let p = ScoringVersion.v6.levelMultiplier(forLevel: 1)
        let credited = try Self.creditedTotal(.conditioning, database)
        #expect(abs(credited - 700 * 0.75 * p) < 1e-6)
        // Its xp_event row stays pre-Energy, exactly as a workout's does.
        let stored = try Self.earned("activity-hevy-w-4", database)[.conditioning] ?? 0
        #expect(abs(stored - 700 * p) < 1e-6)
    }

    @Test func healthFoundedActivityStaysAtOne() throws {
        let database = try IronroadDatabase.inMemory()
        try database.writer.write { db in
            let resolution = try resolveActivity(Self.healthRow(), causeKey: "test:health-a", recordedAt: Self.end, bodyMassResolver: { _, _, _ in nil }, in: db, for: .owner)
            if let anchor = resolution.replayAnchor {
                try performReplay(anchor: anchor, reason: .hevyImport, now: Self.end, in: db, for: .owner)
            }
        }
        let energyWorkoutID = try database.writer.read { db in
            try String.fetchOne(db, sql: "SELECT energy_workout_id FROM activity WHERE activity_id = 'activity-health-a'") as String?
        }
        #expect(energyWorkoutID == nil)
        // No `energy_workout_id` means the neutral multiplier 1: the totals
        // read must equal the stored (always pre-Energy) xp_event value.
        let stored = try Self.earned("activity-health-a", database)[.conditioning] ?? 0
        #expect(stored > 0)
        let credited = try Self.creditedTotal(.conditioning, database)
        #expect(abs(credited - stored) < 1e-6)
    }

    @Test func pendingEnergyCountsAsZeroUntilFinalised() throws {
        let database = try IronroadDatabase.inMemory()
        try database.writer.write { db in try Self.seedPendingEnergyOutcome(workoutID: "w", in: db) }
        _ = try Self.found(Self.row(), in: database)
        #expect(try Self.creditedTotal(.conditioning, database) == 0)
        let eligible = try database.writer.read { db in
            try kineticsEligibleXP(workoutID: "activity-hevy-w-4", in: db, for: .owner)
        }
        #expect(eligible == 0)

        try database.writer.write { db in try Self.applyEnergy(workoutID: "w", numerator: 1, denominator: 1, in: db) }
        try database.writer.write { db in
            try performReplay(anchor: nil, reason: .devReplay, now: Self.end.addingTimeInterval(3600), in: db, for: .owner)
        }
        let p = ScoringVersion.v6.levelMultiplier(forLevel: 1)
        #expect(abs(try Self.creditedTotal(.conditioning, database) - 700 * p) < 1e-6)
        let eligibleAfter = try database.writer.read { db in
            try kineticsEligibleXP(workoutID: "activity-hevy-w-4", in: db, for: .owner)
        }
        #expect(eligibleAfter > 0)
    }

    /// A second Hevy workout's own single-source activity, so a resolved
    /// (3/4) and a still-pending activity can coexist in one database
    /// without sharing `energy_workout_id` — `Self.row()` always uses
    /// workout id "w".
    private static func rowFor(workoutID: String, recordID: String, metres: Double? = 1000, seconds: Double? = 300, at: Date = end) -> ActivityAwardRequest {
        ActivityAwardRequest(record: ActivityRecord(
            recordID: recordID, source: .hevy, sourceWorkoutID: workoutID, activity: .rowing,
            windowStart: at.addingTimeInterval(-5400), windowEnd: at, windowIsExact: false, occurredAt: at,
            activeSeconds: seconds, elapsedSeconds: nil, distanceMetres: metres, averageWatts: nil
        ), rulesVersion: 6)
    }

    /// Strategist follow-up (A3 review): owner decision 1 binds every place
    /// that reads credited XP, not only `SQLiteSkillXPStore.totals`. Seeds a
    /// Hevy-founded activity resolved at 3/4 alongside one still pending, and
    /// asserts `SQLiteSkillXPStore.totals`, the skill ledger
    /// (`SQLiteSkillLedgerStore`), Atrophy's legacy pre-projection evaluator
    /// (the exact fragment `legacyDecayPlan` runs — this account has no
    /// `workout_scoring_input`/`derived_award` row, so that is the path a
    /// real evaluation takes) and the decay digest's snapshot
    /// (`SQLiteDecayDigestStore`) all credit the identical figure: the
    /// resolved activity's share, and nothing at all from the pending one.
    @Test func everyEnergyReadSiteCreditsTheSameFigureForAHevyFoundedActivity() async throws {
        let database = try IronroadDatabase.inMemory()
        try await database.writer.write { db in
            try Self.seedPendingEnergyOutcome(workoutID: "w-resolved", in: db)
            try Self.seedPendingEnergyOutcome(workoutID: "w-pending", in: db)
        }
        _ = try Self.found(Self.rowFor(workoutID: "w-resolved", recordID: "hevy-resolved-1"), in: database)
        _ = try Self.found(Self.rowFor(workoutID: "w-pending", recordID: "hevy-pending-1"), in: database)
        try await database.writer.write { db in try Self.applyEnergy(workoutID: "w-resolved", numerator: 3, denominator: 4, in: db) }
        try await database.writer.write { db in
            try performReplay(anchor: nil, reason: .devReplay, now: Self.end.addingTimeInterval(3600), in: db, for: .owner)
        }
        let p = ScoringVersion.v6.levelMultiplier(forLevel: 1)
        let expected = 700 * 0.75 * p

        // 1. SQLiteSkillXPStore.totals.
        let totals = try await SQLiteSkillXPStore(database: database).totals(for: .owner)
        let totalsFigure = try #require(totals.first { $0.skill == .conditioning }).total
        #expect(abs(totalsFigure - expected) < 1e-6)

        // 2. The skill ledger: exactly the resolved activity's row: the
        // pending one's 'earned' row is excluded outright, not shown at zero.
        let ledger = try await SQLiteSkillLedgerStore(database: database).entries(for: .conditioning, awardLimit: 10, user: .owner)
        let ledgerAwards = ledger.entries.filter { $0.workoutID.hasPrefix("activity-") }
        #expect(ledgerAwards.count == 1)
        #expect(abs((ledgerAwards.first?.xp ?? 0) - expected) < 1e-6)

        // 3. Atrophy's legacy pre-projection evaluator: calls its own real
        // `legacyPeakXP` (review finding 9) rather than restating the query,
        // so a future regression in the join breaks this test too.
        let hasRecordedInputs = try await database.writer.read { db in
            try Bool.fetchOne(db, sql: """
                SELECT EXISTS (SELECT 1 FROM workout_scoring_input) OR EXISTS (SELECT 1 FROM derived_award)
                """) ?? false
        }
        #expect(!hasRecordedInputs, "this account must take the legacy decay path for this test to mean anything")
        let decayPeak = try await database.writer.read { db in
            try legacyPeakXP(.conditioning, in: db, for: .owner)
        }
        #expect(abs(decayPeak - expected) < 1e-6)

        // 4. The decay digest's own snapshot (same legacy fallback, since
        // this account has no recorded inputs either).
        let digest = try await SQLiteDecayDigestStore(database: database, enabled: true)
            .skillsSnapshot(at: Self.end.addingTimeInterval(3600), for: .owner)
        let digestFigure = try #require(digest?.totals.first { $0.skill == .conditioning }).total
        #expect(abs(digestFigure - expected) < 1e-6)
    }
}
