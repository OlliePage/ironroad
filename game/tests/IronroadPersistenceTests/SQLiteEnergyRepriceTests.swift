import Foundation
import GRDB
import HevyKit
import IronroadCore
import IronroadServer
import Testing
@testable import IronroadPersistence

private struct RepriceTemplates: ExerciseTemplateProviding {
    func templates(forIDs ids: [String]) async throws -> [String: HevyExerciseTemplate] {
        let values = [
            "bench": HevyExerciseTemplate(id: "bench", title: "Bench", type: "weight_reps", primaryMuscleGroup: .chest,
                                          secondaryMuscleGroups: [.triceps], isCustom: false),
            "squat": HevyExerciseTemplate(id: "squat", title: "Squat", type: "weight_reps", primaryMuscleGroup: .quadriceps,
                                          secondaryMuscleGroups: [.glutes], isCustom: false)
        ]
        return values.filter { ids.contains($0.key) }
    }
}

/// The production timeline of 11-14 Oct 2026 (UTC), from the read-only copy
/// of 14 Oct 13:51 BST: rules v2 priced Day 1 Upper at 107 and Day 2 Lower at
/// 122, so Day 2 started at -23 and paid Exhausted x0.25. Ollie's ruling the
/// same day withdrew v2 and asked for Day 2 to be rescored.
@Suite("Energy re-price after rules v2 was withdrawn")
struct SQLiteEnergyRepriceTests {
    static func utc(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }

    let epochV2 = utc("2026-10-11T17:12:24Z")
    let reading77 = utc("2026-10-13T16:13:15Z")
    let day1Start = utc("2026-10-13T16:20:01Z"), day1End = utc("2026-10-13T17:21:16Z")
    let readingMorning = utc("2026-10-14T07:21:30Z"), readingScored = utc("2026-10-14T08:49:51Z")
    let day2Start = utc("2026-10-14T10:22:12Z"), day2End = utc("2026-10-14T11:17:36Z")
    let phoneConfirmed = utc("2026-10-14T11:57:00Z")
    let day3Start = utc("2026-10-14T12:40:00Z"), day3End = utc("2026-10-14T13:20:00Z")
    let day3Confirmed = utc("2026-10-14T13:30:00Z")
    /// The order the runbook requires: the server switches to rules v3 first.
    let epochV3 = utc("2026-10-14T15:30:00Z")
    let repricedAt = utc("2026-10-14T16:00:00Z")

    private func process(_ database: IronroadDatabase, id: String, title: String, template: String,
                         start: Date, end: Date, cached: Bool) async throws {
        let format = ISO8601DateFormatter()
        let workout = HevyWorkout(id: id, title: title, startTime: format.string(from: start), endTime: format.string(from: end),
            exercises: [HevyExercise(title: template, exerciseTemplateID: template,
                                     sets: (0..<6).map { _ in HevySet(type: .normal, weightKg: 100, reps: 8) })])
        try await ScoringWorkoutProcessor(fetchWorkout: { _ in workout }, templates: RepriceTemplates(),
            scoreStore: SQLiteWorkoutScoreStore(database: database, bodyMassResolver: { _, _, _ in 80 },
                workoutXPFinalizationPolicy: cached ? .energyEvidence : .immediateNeutral, now: { end }, user: .owner,
                pilotDropRoll: { 0.999 }),
            configuration: BodyweightConfiguration(bodyMassKilograms: 80), scoringVersion: .current,
            dropRoll: { 0.999 }, gearRoll: { _ in 0.999 }).process(workoutID: id)
    }

    private func upload(_ database: IronroadDatabase, balance: Int, at asOf: Date, cursor: Int64,
                        sleepSource: RecoveryEnergySnapshotUploadPayload.SleepSource? = nil,
                        revisionCursor: Int64? = nil) async throws {
        let v3 = asOf >= epochV3
        let payload = RecoveryEnergySnapshotUploadPayload(snapshotID: UUID().uuidString.lowercased(),
            storeInstanceID: "phone", ledgerRevision: 1, energyRulesVersion: v3 ? 3 : 2, balance: balance, asOf: asOf,
            workoutCursor: cursor, passiveAnchor: v3 ? epochV3 : epochV2, sleepSource: sleepSource,
            timeZoneIdentifier: sleepSource == nil ? nil : "Europe/London", costRevisionCursor: revisionCursor)
        let result = try await SQLiteRecoveryEnergySnapshotStore(database: database)
            .store(payload, body: APIJSONCoding.encode(payload), receivedAt: asOf.addingTimeInterval(30), for: .owner)
        guard case .stored = result else { throw SQLiteRecoveryEnergyXPError.invalidStoredOutcome(workoutID: "reading \(result)") }
    }

    private func confirm(_ workoutID: String, balance: Int, at instant: Date, in database: IronroadDatabase) async throws {
        let store = SQLiteRecoveryEnergyXPStore(database: database, bodyMassResolver: { _, _, _ in 80 }, now: { instant })
        let challenge = try #require(try await store.pendingChallenges(limit: 50, for: .owner).challenges
            .first { $0.workoutID == workoutID })
        let attestation = RecoveryEnergyXPAttestationPayload(formulaVersion: challenge.formulaVersion,
            evidenceVersion: challenge.evidenceVersion, workoutID: workoutID, challenge: challenge.challenge,
            preWorkoutBalance: balance, energyRulesVersion: challenge.energyRulesVersion, storeInstanceID: "phone",
            ledgerRevision: 9, workoutCursor: challenge.requiredDebitCursor, computedAt: instant,
            evidenceStatus: .complete)
        guard case .applied = try await store.apply(attestation, for: .owner) else {
            throw SQLiteRecoveryEnergyXPError.invalidStoredOutcome(workoutID: "phone confirmation of \(workoutID)")
        }
    }

    /// Eleven earlier workouts put Day 1's debit at sequence 12, as in production.
    /// `laterWorkoutConfirmedAt100` adds a third session the phone confirmed
    /// as Fresh legs, which no server replay can see.
    func production(confirmDay2: Bool = true, laterWorkoutConfirmedAt100: Bool = false,
                    rulesV3: Bool = true) async throws -> IronroadDatabase {
        let database = try IronroadDatabase.inMemory()
        for index in 1...11 {
            let end = Self.utc("2026-09-20T18:00:00Z").addingTimeInterval(Double(index) * 86_400)
            try await process(database, id: "earlier-\(index)", title: "Earlier \(index)", template: index.isMultiple(of: 2) ? "squat" : "bench",
                              start: end.addingTimeInterval(-1_800), end: end, cached: false)
        }
        try await SQLiteRecoveryEnergyRules.record(version: 2, at: epochV2, in: database)
        try await upload(database, balance: 77, at: reading77, cursor: 11)
        try await process(database, id: "day-1-upper", title: "Day 1: Upper (Strength)", template: "bench",
                          start: day1Start, end: day1End, cached: true)
        try await upload(database, balance: -23, at: readingMorning, cursor: 12)
        try await upload(database, balance: -23, at: readingScored, cursor: 12)
        try await process(database, id: "day-2-lower", title: "Day 2: Lower (Strength)", template: "squat",
                          start: day2Start, end: day2End, cached: true)
        try await database.writer.write { db in
            // v2's effort prices; with too few reference sessions here the
            // formula fell back to duration, so set production's values.
            try db.execute(sql: "UPDATE recovery_energy_workout_debit SET cost = 107 WHERE workout_id = 'day-1-upper'")
            try db.execute(sql: "UPDATE recovery_energy_workout_debit SET cost = 122 WHERE workout_id = 'day-2-lower'")
        }
        if confirmDay2 {
            try await confirm("day-2-lower", balance: -23, at: phoneConfirmed, in: database)
        }
        if laterWorkoutConfirmedAt100 {
            try await process(database, id: "day-3-rest", title: "Day 3: Mobility", template: "bench",
                              start: day3Start, end: day3End, cached: true)
            try await confirm("day-3-rest", balance: 100, at: day3Confirmed, in: database)
        }
        if rulesV3 {
            try await SQLiteRecoveryEnergyRules.record(version: 3, at: epochV3, in: database)
        }
        return database
    }

    private func outcome(_ id: String, _ database: IronroadDatabase) async throws -> SQLiteTestRowSnapshot {
        try await database.writer.read { db in
            try #require(try SQLiteTestRowSnapshot.fetchOne(db, sql: """
                SELECT outcome.*, debit.sequence, debit.cost FROM recovery_energy_xp_outcome outcome
                JOIN recovery_energy_workout_debit debit ON debit.workout_id = outcome.workout_id
                WHERE outcome.workout_id = ?
                """, arguments: [id]))
        }
    }

    private func store(_ database: IronroadDatabase) -> SQLiteRecoveryEnergyXPStore {
        SQLiteRecoveryEnergyXPStore(database: database, bodyMassResolver: { _, _, _ in 80 }, now: { repricedAt })
    }

    @Test func theFixtureMatchesProduction() async throws {
        let database = try await production()
        let day1 = try await outcome("day-1-upper", database)
        #expect(day1["sequence"] as Int64 == 12 && day1["cost"] as Int == 107 && day1["formula_version"] as Int == 1)
        #expect(day1["tier"] as String == "normal" && day1["pre_workout_balance"] as Int == 77)
        let day2 = try await outcome("day-2-lower", database)
        #expect(day2["sequence"] as Int64 == 13 && day2["cost"] as Int == 122)
        #expect(day2["tier"] as String == "exhausted" && day2["pre_workout_balance"] as Int == -23)
        #expect(day2.optional("check_confirmed_at") as Double? == phoneConfirmed.timeIntervalSince1970)
        #expect(try await database.writer.read { db in
            try String.fetchAll(db, sql: "SELECT formula_version FROM recovery_energy_workout_debit WHERE workout_id LIKE 'day-%'")
        } == ["2", "2"])
    }

    @Test func dryRunPrintsTheTableAndChangesNothing() async throws {
        let database = try await production()
        let before = try await SQLiteEnergyCheckTests().snapshot(database)
        let report = try await store(database).repriceWithdrawnRulesV2(operationID: "rules-v2-withdrawn", now: repricedAt, dryRun: true)
        print(report.table())
        #expect(try await SQLiteEnergyCheckTests().snapshot(database) == before)
        #expect(report.dryRun && report.revisionsWritten == 2)
        let day1 = try #require(report.workouts.first { $0.workoutID == "day-1-upper" })
        #expect(day1.oldCost == 107 && day1.newCost == 20)
        #expect(day1.oldBalance == 77 && day1.newBalance == 77 && day1.newTier == "normal")
        let day2 = try #require(report.workouts.first { $0.workoutID == "day-2-lower" })
        #expect(day2.oldCost == 122 && day2.newCost == 19)
        #expect(day2.oldTier == "exhausted" && day2.newTier == "normal")
        #expect(day2.oldMultiplier == "x0.25" && day2.newMultiplier == "x1.00")
        #expect(day2.newBalance == 60)
        #expect(day2.xpAfter == day2.xpBefore * 4)
        #expect(day2.result == "corrected")
        #expect(report.workouts.map(\.workoutID) == ["day-1-upper", "day-2-lower"])
    }

    /// Replaying from the reading before Day 1 (77 at 16:13): the v2 tick at
    /// 17:12 makes 78, Day 1 at its v1 price 20 leaves 58, and the 23:12 and
    /// 05:12 ticks give 60. Adding the price difference to the -23 reading
    /// instead would give 64, because 78 - 107 clamped at -25 lost 4 points.
    @Test func applyRescoresDay2AsNormalAndKeepsEveryInvariant() async throws {
        let database = try await production()
        let levelsBefore = try await SQLiteSkillXPStore(database: database).totals(for: .owner)
        let day2Before = try await outcome("day-2-lower", database)
        let report = try await store(database).repriceWithdrawnRulesV2(operationID: "rules-v2-withdrawn", now: repricedAt, dryRun: false)
        let day2 = try #require(report.workouts.first { $0.workoutID == "day-2-lower" })
        #expect(day2.newBalance == 60 && day2.newTier == "normal" && day2.xpAfter == day2.xpBefore * 4)

        let after = try await outcome("day-2-lower", database)
        #expect(after["tier"] as String == "normal" && after["pre_workout_balance"] as Int == 60)
        #expect(after["multiplier_numerator"] as Int == 1 && after["multiplier_denominator"] as Int == 1)
        // The original score and the phone's confirmation are preserved.
        #expect(after["scored_tier"] as String == "exhausted" && after["scored_balance"] as Int == -23)
        #expect(after.optional("check_confirmed_at") as Double? == day2Before.optional("check_confirmed_at") as Double?)
        #expect(after.optional("energy_snapshot_row") as Int64? == 1, "the reading of 77, not the -23 that holds 107")
        let day1 = try await outcome("day-1-upper", database)
        #expect(day1["tier"] as String == "normal" && day1["pre_workout_balance"] as Int == 77)

        let levelsAfter = try await SQLiteSkillXPStore(database: database).totals(for: .owner)
        for total in levelsAfter {
            let old = try #require(levelsBefore.first { $0.skill == total.skill })
            #expect(total.level >= old.level && total.total >= old.total, "\(total.skill) went down")
        }
        #expect(levelsAfter.first { $0.skill == .quads }!.total > levelsBefore.first { $0.skill == .quads }!.total)

        try await database.writer.read { db throws -> Void in
            let check = try #require(try Row.fetchOne(db, sql: "SELECT * FROM recovery_energy_check WHERE source = 'rulesRevision'"))
            #expect(check["workout_id"] as String == "day-2-lower" && check["changed"] as Int == 1)
            #expect(check["from_tier"] as String == "exhausted" && check["from_balance"] as Int == -23)
            #expect(check["to_tier"] as String == "normal" && check["to_balance"] as Int == 60)
            #expect(check["snapshot_row"] as Int64 == 1 && check["floor_award_id"] as String? == nil)
            // The Energy history shows the correction against the workout.
            let history = try readHistoricalEnergyChecks(in: db, for: .owner)
            let entry = try #require(history.first { $0.workoutID == "day-2-lower" && $0.payload.source == "rulesRevision" })
            #expect(entry.payload.toBalance == 60 && entry.payload.xpChange > 0 && !entry.payload.levelKept)
            #expect(try Int.fetchOne(db, sql: """
                SELECT COUNT(*) FROM energy_history_adjustment WHERE operation_kind = 'energyCheck' AND operation_key = ?
                """, arguments: [check["operation_key"] as String])! > 0)
            let revisions = try Row.fetchAll(db, sql: "SELECT * FROM recovery_energy_debit_revision ORDER BY sequence")
            #expect(revisions.map { $0["workout_id"] as String } == ["day-1-upper", "day-2-lower"])
            #expect(revisions.map { $0["revised_cost"] as Int } == [20, 19])
            #expect(revisions.allSatisfy { ($0["reason"] as String) == "rules v2 withdrawn 14 Oct 2026"
                && ($0["operation_key"] as String) == "energy-reprice:rules-v2-withdrawn" && ($0["formula_version"] as Int) == 1 })
            // The debit feed older phones read is untouched.
            #expect(try Int.fetchAll(db, sql: "SELECT cost FROM recovery_energy_workout_debit WHERE workout_id LIKE 'day-%' ORDER BY sequence") == [107, 122])
        }
        // The workout page shows the revised cost.
        let detail = try #require(try await SQLiteWorkoutHistoryStore(database: database).workout(id: "day-2-lower", for: .owner))
        #expect(detail.recoveryEnergyDebit?.cost == 19 && detail.recoveryEnergyDebit?.formulaVersion == 1)
        let summary = try await SQLiteWorkoutHistoryStore(database: database).recentWorkouts(limit: 50, for: .owner)
        #expect(summary.first { $0.id == "day-1-upper" }?.recoveryEnergyDebit?.cost == 20)
    }

    @Test func namingAPlayerLeavesEverybodyElseAlone() async throws {
        let database = try await production()
        let before = try await SQLiteEnergyCheckTests().snapshot(database)
        func reprice(_ player: UserID) async throws -> Int {
            try await store(database).repriceWithdrawnRulesV2(
                operationID: "rules-v2-withdrawn", now: repricedAt, dryRun: false, only: player).revisionsWritten
        }
        #expect(try await reprice(UserID("friend-1")) == 0)
        #expect(try await SQLiteEnergyCheckTests().snapshot(database) == before)
        #expect(try await reprice(.owner) == 2)
    }

    @Test func aSecondApplyChangesNothing() async throws {
        let database = try await production()
        _ = try await store(database).repriceWithdrawnRulesV2(operationID: "rules-v2-withdrawn", now: repricedAt, dryRun: false)
        let before = try await SQLiteEnergyCheckTests().snapshot(database)
        for operation in ["rules-v2-withdrawn", "rules-v2-withdrawn-again"] {
            let again = try await store(database).repriceWithdrawnRulesV2(operationID: operation, now: repricedAt.addingTimeInterval(60), dryRun: false)
            #expect(again.revisionsWritten == 0)
            #expect(again.workouts.allSatisfy { !$0.result.hasPrefix("corrected") && $0.xpAfter == $0.xpBefore })
        }
        #expect(try await SQLiteEnergyCheckTests().snapshot(database) == before)
    }

    /// With Day 2 still unconfirmed, the re-price leaves its check open, and
    /// the automatic re-estimate agrees with it rather than undoing it.
    @Test func theSweepAgreesWithTheRepriceAndAnUnconfirmedCheckStaysOpen() async throws {
        let database = try await production(confirmDay2: false)
        _ = try await store(database).repriceWithdrawnRulesV2(operationID: "rules-v2-withdrawn", now: repricedAt, dryRun: false)
        let day2 = try await outcome("day-2-lower", database)
        #expect(day2["tier"] as String == "normal" && day2.optional("check_confirmed_at") as Double? == nil)
        let before = try await SQLiteEnergyCheckTests().snapshot(database)
        let sweep = try await store(database).reestimateOpen(at: repricedAt.addingTimeInterval(60), limit: 100)
        #expect(sweep.changedCount == 0)
        #expect(try await SQLiteEnergyCheckTests().snapshot(database) == before)
    }

    /// After the re-price, a later workout scores from a reading the phone
    /// took with the revisions applied; an older phone's reading that still
    /// holds the old prices is passed over for the reading before them.
    @Test func laterEstimatesStartOnlyFromReadingsFreeOfTheOldPrices() async throws {
        let database = try await production()
        _ = try await store(database).repriceWithdrawnRulesV2(operationID: "rules-v2-withdrawn", now: repricedAt, dryRun: false)
        let start = Self.utc("2026-10-14T17:00:00Z")
        func estimate() async throws -> CachedEnergyEstimate {
            try await database.writer.read { db in
                try shadowEstimate(workoutID: "next", startedAt: start, at: start, for: .owner, in: db)
            }
        }
        // An older phone still counting 107 and 122: back to the reading of 77,
        // then both revised debits and the v2 ticks: 60 at 05:12, 61 at the
        // 11:12 tick, and Day 2 at its v1 price 19 leaves 42.
        try await upload(database, balance: -25, at: Self.utc("2026-10-14T16:30:00Z"), cursor: 13)
        let stale = try await estimate()
        #expect(stale.snapshotRow == 1 && stale.balance == 42 && stale.debits == 2)
        // A v3 phone that applied both revisions and counts standard nights.
        try await upload(database, balance: 44, at: Self.utc("2026-10-14T16:40:00Z"), cursor: 13,
                         sleepSource: .assumed, revisionCursor: 2)
        let fresh = try await estimate()
        #expect(fresh.balance == 44 && fresh.debits == 0 && fresh.assumedNights == 0)
        // A revision cursor the server never issued is refused.
        let payload = RecoveryEnergySnapshotUploadPayload(snapshotID: UUID().uuidString.lowercased(), storeInstanceID: "phone",
            ledgerRevision: 1, energyRulesVersion: 2, balance: 44, asOf: Self.utc("2026-10-14T16:45:00Z"), workoutCursor: 13,
            passiveAnchor: epochV2, costRevisionCursor: 3)
        let refused = try await SQLiteRecoveryEnergySnapshotStore(database: database)
            .store(payload, body: APIJSONCoding.encode(payload), receivedAt: Self.utc("2026-10-14T16:45:30Z"), for: .owner)
        #expect(refused == .invalid("cursor ahead"))
    }

    @Test func refusesWhileRulesV2StillPricesNewWorkouts() async throws {
        let database = try await production(rulesV3: false)
        let before = try await SQLiteEnergyCheckTests().snapshot(database)
        for dryRun in [true, false] {
            await #expect(throws: RecoveryEnergyRepriceError.rulesV3NotInForce(latestVersion: 2)) {
                try await store(database).repriceWithdrawnRulesV2(operationID: "rules-v2-withdrawn", now: repricedAt, dryRun: dryRun)
            }
        }
        #expect(try await SQLiteEnergyCheckTests().snapshot(database) == before)
        #expect(RecoveryEnergyRepriceError.rulesV3NotInForce(latestVersion: 2).description.contains("ENERGY_RULES_VERSION=3"))
    }

    /// The re-price only ever repays XP. Day 3 started after both re-priced
    /// debits, so it is rechecked, but the phone confirmed it at 100 (it saw
    /// what the server cannot), and the replay's lower figure must not undo it.
    @Test func aLaterWorkoutTheReplayWouldLowerIsLeftAsScored() async throws {
        let database = try await production(laterWorkoutConfirmedAt100: true)
        let day3Before = try await outcome("day-3-rest", database)
        #expect(day3Before["tier"] as String == "freshLegs" && day3Before["pre_workout_balance"] as Int == 100)
        let report = try await store(database).repriceWithdrawnRulesV2(operationID: "rules-v2-withdrawn", now: repricedAt, dryRun: false)
        print(report.table())
        let day3 = try #require(report.workouts.first { $0.workoutID == "day-3-rest" })
        #expect(day3.result.hasSuffix("left as scored (would lower)"), "\(day3.result)")
        #expect(day3.oldTier == "freshLegs" && day3.newTier == "freshLegs" && day3.xpAfter == day3.xpBefore)
        let after = try await outcome("day-3-rest", database)
        #expect(after["tier"] as String == "freshLegs" && after["pre_workout_balance"] as Int == 100)
        #expect(try await database.writer.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM recovery_energy_check WHERE source = 'rulesRevision' AND workout_id = 'day-3-rest'")
        } == 0)
        // Day 2 is still repaid.
        let day2 = try #require(report.workouts.first { $0.workoutID == "day-2-lower" })
        #expect(day2.result == "corrected" && day2.newTier == "normal")
    }

    @Test func theRevisionFeedPagesInRevisionOrder() async throws {
        let database = try await production()
        let feed = SQLiteRecoveryEnergyCostRevisionStore(database: database)
        #expect(try await feed.revisions(after: 0, limit: 10, for: .owner).revisions.isEmpty)
        _ = try await store(database).repriceWithdrawnRulesV2(operationID: "rules-v2-withdrawn", now: repricedAt, dryRun: false)
        let first = try await feed.revisions(after: 0, limit: 1, for: .owner)
        #expect(first.revisions.map(\.workoutID) == ["day-1-upper"] && first.hasMore && first.nextCursor == 1)
        #expect(try first.validated(after: 0) == first)
        let rest = try await feed.revisions(after: first.nextCursor, limit: 10, for: .owner)
        #expect(rest.revisions == [.init(sequence: 2, workoutID: "day-2-lower", cost: 19, formulaVersion: 1)] && !rest.hasMore)
        #expect(try await feed.revisions(after: 0, limit: 10, for: UserID("other")).revisions.isEmpty)
    }
}
