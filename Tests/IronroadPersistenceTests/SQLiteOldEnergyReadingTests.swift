import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Logging
import Testing
@testable import IronroadPersistence

private let day: TimeInterval = 86_400
private let limit: TimeInterval = 72 * 3_600
private let start = utc("2026-12-17T18:00:00Z")
private func utc(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }

/// Energy comes from the iPhone. Left at home it sends nothing, and the server
/// cannot see the sleep since, so a reading that old says nothing about where
/// a workout started.
@Suite("Old Energy readings")
struct SQLiteOldEnergyReadingTests {
    typealias SleepSource = RecoveryEnergySnapshotUploadPayload.SleepSource
    /// Rules v3 from the first of the month, its recovery ticks every three
    /// hours from midnight.
    private let anchor = utc("2026-12-01T00:00:00Z")

    // MARK: - Which readings count

    /// Zero at the reading, then 23 recovery ticks: 23 is Low Energy, x0.75.
    @Test("A reading exactly 72 hours old counts, and one second more counts as none",
          arguments: [SleepSource.measured, nil])
    func seventyTwoHoursIsTheLimit(sleep: SleepSource?) async throws {
        let onTheLimit = try await database()
        try await upload(onTheLimit, balance: 0, at: start.addingTimeInterval(-limit), sleep: sleep)
        try await commit(onTheLimit)
        let counted = try await outcome(onTheLimit)
        #expect(counted["evidence_source"] as String == "cachedSnapshot" && counted["status"] as String == "applied")
        #expect(counted["pre_workout_balance"] as Int == 23 && counted["tier"] as String == "lowEnergy")
        #expect(counted["multiplier_numerator"] as Int == 3 && counted["multiplier_denominator"] as Int == 4)
        #expect(try await chest(onTheLimit) == 300)

        let past = try await database()
        try await upload(past, balance: 0, at: start.addingTimeInterval(-limit - 1), sleep: sleep)
        try await commit(past)
        try await expectNoReading(past)
        #expect(try await chest(past) == 400)
    }

    /// The server counts a standard night for each morning, so these readings
    /// do not drift: fourteen nights bring zero back to 100, x1.10.
    @Test("A reading from a phone with Sleep recovery off counts at 14 days old")
    func sleepRecoveryOffDoesNotGoOld() async throws {
        let database = try await database()
        try await upload(database, balance: 0, at: start.addingTimeInterval(-14 * day),
                         sleep: .assumed, zone: "Europe/London")
        try await commit(database)
        let row = try await outcome(database)
        #expect(row["evidence_source"] as String == "cachedSnapshot" && row["tier"] as String == "freshLegs")
        #expect(abs(try await chest(database) - 440) < 1e-9)
    }

    /// No nights can be counted without knowing where 07:00 falls.
    @Test("Sleep recovery off in a time zone this server does not know goes old like any other")
    func anUnknownTimeZoneGoesOld() async throws {
        let database = try await database()
        try await upload(database, balance: 0, at: start.addingTimeInterval(-limit - 1),
                         sleep: .assumed, zone: "Middle/Nowhere")
        try await commit(database)
        try await expectNoReading(database)
    }

    @Test("When the newest reading is too old, an older one never steps forward in its place")
    func anOlderReadingNeverStepsForward() async throws {
        let database = try await database()
        try await upload(database, balance: 0, at: start.addingTimeInterval(-6 * day),
                         sleep: .assumed, zone: "Europe/London")
        try await upload(database, balance: 0, at: start.addingTimeInterval(-4 * day), sleep: .measured)
        try await commit(database)
        try await expectNoReading(database)
    }

    /// A reading that still holds a re-priced workout's old cost is passed
    /// over, so the age that matters is the one before it.
    @Test("A fresh reading passed over for an old price leaves the older one's age to decide")
    func aSkippedFreshReadingDoesNotHideAnOldOne() async throws {
        let database = try await database()
        try await upload(database, balance: 0, at: start.addingTimeInterval(-5 * day), sleep: .measured)
        try await commit(database, "repriced", startedAt: start.addingTimeInterval(-4 * day))
        try await upload(database, balance: 12, at: start.addingTimeInterval(-3_600), sleep: .measured, cursor: 1)
        #expect(try await estimate(database).snapshotRow == 2, "Until the price changes, the fresh reading counts.")
        try await database.writer.write { db in
            try db.execute(sql: """
                INSERT INTO recovery_energy_debit_revision
                    (user_id, workout_id, revised_cost, formula_version, reason, operation_key, recorded_at)
                VALUES ('owner', 'repriced', 8, 1, 'test', 'test', ?)
                """, arguments: [start.timeIntervalSince1970])
        }
        #expect(try await estimate(database).balance == nil)

        let recorder = EnergyLogRecorder()
        try await commit(database, logger: recorder)
        try await expectNoReading(database)
        let line = try #require(recorder.entries.first { $0.message == "Workout scored provisionally" })
        #expect(line.metadata["reason"] == "reading too old")
        #expect(line.metadata["reading_seconds_before_start"] == "432000.0")
        #expect(line.metadata["newest_reading_seconds_before_start"] == "3600.0")
    }

    @Test("A provisional score says why, with both ages only when a reading was too old",
          arguments: ["no start time", "no snapshot", "reading too old"])
    func theLogSaysWhy(reason: String) async throws {
        let database = try await database()
        if reason != "no snapshot" {
            try await upload(database, balance: 37, at: start.addingTimeInterval(-limit - 1), sleep: .measured)
        }
        let recorder = EnergyLogRecorder()
        try await commit(database, startedAt: reason == "no start time" ? nil : start, logger: recorder)
        let line = try #require(recorder.entries.first { $0.message == "Workout scored provisionally" })
        var expected: Logger.Metadata = ["user_id": "owner", "workout_id": "workout", "reason": .string(reason)]
        if reason == "reading too old" {
            expected["reading_seconds_before_start"] = "259201.0"
            expected["newest_reading_seconds_before_start"] = "259201.0"
        }
        #expect(line.metadata == expected)
    }

    // MARK: - Afterwards

    @Test("The sweep leaves a workout with too old a reading alone, even when a late cost arrives")
    func theSweepLeavesItAlone() async throws {
        let database = try await database()
        try await upload(database, balance: 0, at: start.addingTimeInterval(-5 * day), sleep: .measured)
        try await commit(database)
        try await commit(database, "late", startedAt: start.addingTimeInterval(-day),
                         scoredAt: start.addingTimeInterval(3_660))
        try await expectSweepsChangeNothing(database, attempted: 2)
        try await expectNoReading(database)
    }

    /// What the server did until now, and must not undo: x0.75 from a reading
    /// that was already four days old.
    @Test("A workout already scored from an old reading keeps that score")
    func anEarlierScoreStands() async throws {
        let database = try await database()
        try await upload(database, balance: 0, at: start.addingTimeInterval(-limit), sleep: .measured)
        try await commit(database)
        try await database.writer.write { db in
            try db.execute(sql: "UPDATE recovery_energy_snapshot SET as_of = as_of - 86400")
        }
        try await expectSweepsChangeNothing(database, attempted: 1)
        #expect(try await outcome(database)["tier"] as String == "lowEnergy")
        #expect(try await chest(database) == 300)
    }

    /// 400 XP is level 5. At x0.25 it would be level 2, so the check stops at
    /// the 388 XP level 5 begins with.
    @Test("An iPhone that checks in within seven days still puts the workout right, up or down",
          arguments: [(100, 440.0), (50, 400.0), (7, 388.0)])
    func aLaterCheckStillCounts(balance: Int, total: Double) async throws {
        let database = try await database()
        try await upload(database, balance: 0, at: start.addingTimeInterval(-5 * day), sleep: .measured)
        try await commit(database)
        try await expectNoReading(database)
        let instant = start.addingTimeInterval(7 * day - 1)
        guard case .applied = try await check(database, balance: balance, at: instant) else {
            Issue.record("The check is still open"); return
        }
        #expect(abs(try await chest(database) - total) < 1e-9)
        #expect(try await outcome(database)["pre_workout_balance"] as Int == balance)
    }

    @Test("After seven days the normal rate stands, whatever the iPhone knows")
    func aCheckAfterSevenDaysChangesNothing() async throws {
        let database = try await database()
        try await upload(database, balance: 0, at: start.addingTimeInterval(-5 * day), sleep: .measured)
        try await commit(database)
        guard case .duplicate = try await check(database, balance: 7, at: start.addingTimeInterval(7 * day)) else {
            Issue.record("The check is closed"); return
        }
        try await expectNoReading(database)
        #expect(try await chest(database) == 400)
    }

    // MARK: - With a second device

    /// The iPhone was opened during the workout, so the iPad carried on from a
    /// moment after it began and can say nothing about its start. Only the
    /// iPhone can.
    @Test("The iPhone that kept Energy when the workout began still puts it right after an iPad took over")
    func theFormerKeeperMayAnswer() async throws {
        let database = try await database()
        try await upload(database, balance: 0, at: start.addingTimeInterval(-4 * day), sleep: .measured)
        try await handOver(database)
        try await commit(database)
        try await expectNoReading(database)
        guard case .applied = try await check(database, balance: 100, at: start.addingTimeInterval(3 * 3_600)) else {
            Issue.record("The iPhone knows what the workout started with"); return
        }
        #expect(abs(try await chest(database) - 440) < 1e-9)
    }

    /// A reading more than fourteen days old goes when a new one comes, so the
    /// first after the start has to say who it was.
    @Test("It still may when the reading from before the workout has been cleared away")
    func theFormerKeeperMayAnswerWithoutItsOldReading() async throws {
        let database = try await database()
        try await upload(database, balance: 0, at: start.addingTimeInterval(-15 * day), sleep: .measured)
        try await handOver(database)
        #expect(try await database.writer.read { try Double.fetchOne($0, sql: "SELECT MIN(as_of) FROM recovery_energy_snapshot") }
                == start.addingTimeInterval(1_800).timeIntervalSince1970)
        try await commit(database)
        guard case .applied = try await check(database, balance: 100, at: start.addingTimeInterval(3 * 3_600)) else {
            Issue.record("The iPhone knows what the workout started with"); return
        }
    }

    /// The iPad was opened half an hour in, so it carried on from the iPhone's
    /// old reading over the start. By morning the iPhone keeps Energy again,
    /// and began from the iPad's reading, after the start.
    @Test("An iPad that took over during the workout still puts it right after the iPhone took back", arguments: [5.0, 1.0])
    func theKeeperInBetweenMayAnswer(daysOld: Double) async throws {
        let database = try await database()
        let old = try await upload(database, balance: 0, at: start.addingTimeInterval(-daysOld * day), sleep: .measured)
        let between = try await upload(database, from: "tablet", balance: 70, at: start.addingTimeInterval(1_800),
                                       sleep: .measured, continues: old)
        try await upload(database, balance: 90, at: start.addingTimeInterval(14 * 3_600), sleep: .measured, continues: between)
        try await commit(database)
        let scoredFrom = try await outcome(database).optional("store_instance_id") as String?
        #expect(scoredFrom == (daysOld > 3 ? nil : "phone"))
        guard case .applied = try await check(database, by: "tablet", balance: 100, at: start.addingTimeInterval(15 * 3_600)) else {
            Issue.record("The iPad knows what the workout started with"); return
        }
        #expect(abs(try await chest(database) - 440) < 1e-9)
    }

    /// An app from before devices shared one Energy carries nothing on. Once
    /// the keeper has been silent for long enough its own count is taken, but
    /// what it says of earlier workouts is not.
    @Test("An older app that kept Energy for a while with a count of its own may not answer once another device keeps it again")
    func anUnrelatedCountMayNotAnswer() async throws {
        let database = try await database()
        try await upload(database, balance: 0, at: start.addingTimeInterval(-5 * day), sleep: .measured)
        let own = try await upload(database, from: "older-app", balance: 100, at: start.addingTimeInterval(1_800), sleep: nil,
                                   anchor: anchor.addingTimeInterval(3_600))
        try await upload(database, balance: 90, at: start.addingTimeInterval(38 * 3_600), sleep: .measured, continues: own)
        try await commit(database)
        guard case .pending = try await check(database, by: "older-app", balance: 7, at: start.addingTimeInterval(39 * 3_600)) else {
            Issue.record("It never saw this player's Energy"); return
        }
        try await expectNoReading(database)
    }

    @Test("A device that never kept this player's Energy may not answer, and the keeper may")
    func onlyAKeeperMayAnswer() async throws {
        let database = try await database()
        try await upload(database, balance: 0, at: start.addingTimeInterval(-4 * day), sleep: .measured)
        try await handOver(database)
        try await commit(database)
        guard case .pending = try await check(database, by: "stranger", balance: 7, at: start.addingTimeInterval(3 * 3_600)) else {
            Issue.record("It has nothing to say about this player's Energy"); return
        }
        try await expectNoReading(database)
        guard case .applied = try await check(database, by: "tablet", balance: 50, at: start.addingTimeInterval(4 * 3_600)) else {
            Issue.record("The keeper always may"); return
        }
    }

    /// The iPhone reads half an hour into the workout, and the iPad carries on
    /// from that an hour after it.
    private func handOver(_ database: IronroadDatabase) async throws {
        let last = try await upload(database, balance: 40, at: start.addingTimeInterval(1_800), sleep: .measured)
        try await upload(database, from: "tablet", balance: 41, at: start.addingTimeInterval(2 * 3_600), sleep: .measured,
                         continues: last)
    }

    // MARK: - The worked table

    /// The table in the design of 26 December 2026: an hour at 18:00 on four
    /// days a week, last reading 50 on the Sunday evening before.
    @Test("Two weeks without the iPhone pay the normal rate throughout")
    func theWorkedTable() async throws {
        let database = try await database()
        try await upload(database, balance: 50, at: utc("2026-12-06T21:00:00Z"), sleep: .measured)
        let dates = ["07", "08", "10", "11", "14", "15", "17", "18"]
        for date in dates {
            try await commit(database, date, startedAt: utc("2026-12-\(date)T18:00:00Z"), cost: 20)
        }
        let (before, after, sources) = try await database.writer.read { db in
            let reading = rollForwardSnapshot(from: try #require(try Row.fetchOne(db, sql: "SELECT * FROM recovery_energy_snapshot")))
            let schedule = try readRecoveryEnergyRulesSchedule(from: db)
            // The same reading and costs with no limit on its age, which is
            // what every workout was scored from before.
            let before = try dates.map { date in
                let startedAt = utc("2026-12-\(date)T18:00:00Z")
                let debits = try readRollForwardDebitRows(after: 0, excluding: date, from: reading.passiveAnchor,
                    before: startedAt, for: .owner, in: db).map {
                        RecoveryEnergyRollForward.Debit(sequence: $0["sequence"], workoutID: $0["workout_id"],
                            occurredAt: Date(timeIntervalSince1970: $0["occurred_at"]), cost: $0["cost"])
                    }
                let balance = try RecoveryEnergyRollForward.balance(from: reading, debits: debits,
                    excludingWorkoutID: date, workoutStartedAt: startedAt, schedule: schedule)
                let multiplier = RecoveryEnergyXPCalculator.multiplier(for: RecoveryEnergyXPCalculator.tier(for: balance))
                return Double(multiplier.numerator) / Double(multiplier.denominator)
            }
            let after = try Double.fetchAll(db, sql: """
                SELECT CAST(multiplier_numerator AS REAL) / multiplier_denominator
                FROM recovery_energy_xp_outcome ORDER BY workout_id
                """)
            let sources = try String.fetchAll(db, sql: "SELECT evidence_source FROM recovery_energy_xp_outcome ORDER BY workout_id")
            return (before, after, sources)
        }
        #expect(before == [1, 1, 1, 0.75, 1, 0.75, 0.75, 0.25])
        #expect(after == [1, 1, 1, 1, 1, 1, 1, 1])
        #expect(sources == ["cachedSnapshot", "cachedSnapshot", "none", "none", "none", "none", "none", "none"])
    }

    // MARK: - Helpers

    private func database() async throws -> IronroadDatabase {
        let database = try IronroadDatabase.inMemory()
        try await SQLiteRecoveryEnergyRules.record(version: 3, at: anchor, in: database)
        return database
    }

    /// Returns the reading's ID, for another device to carry on from.
    @discardableResult
    private func upload(_ database: IronroadDatabase, from store: String = "phone", balance: Int, at asOf: Date,
                        sleep: SleepSource?, zone: String? = nil, cursor: Int64 = 0,
                        continues: String? = nil, anchor: Date? = nil) async throws -> String {
        let payload = RecoveryEnergySnapshotUploadPayload(snapshotID: UUID().uuidString.lowercased(),
            storeInstanceID: store, ledgerRevision: 1, energyRulesVersion: 3, balance: balance, asOf: asOf,
            workoutCursor: cursor, passiveAnchor: anchor ?? self.anchor, sleepSource: sleep, timeZoneIdentifier: zone,
            continuesSnapshotID: continues)
        let result = try await SQLiteRecoveryEnergySnapshotStore(database: database)
            .store(payload, body: APIJSONCoding.encode(payload), receivedAt: asOf, for: .owner)
        if case .stored = result {} else { Issue.record("The reading was not stored: \(result)") }
        return payload.snapshotID
    }

    /// 400 Chest XP before Energy, an hour long, scored as it ends unless it came in late.
    private func commit(_ database: IronroadDatabase, _ id: String = "workout", startedAt: Date? = start,
                        scoredAt: Date? = nil, cost: Int = 10,
                        logger recorder: EnergyLogRecorder = EnergyLogRecorder()) async throws {
        let end = (startedAt ?? start).addingTimeInterval(3_600)
        let shares = [WorkoutXPAttributionPayload(skill: .chest, xp: 400)]
        let debit = RecoveryEnergyWorkoutDebit(workoutID: id, startedAt: startedAt, occurredAt: end,
            title: "Bench", cost: cost, formulaVersion: 1)
        let workout = WorkoutDetailPayload(id: id, title: "Bench", startedAt: startedAt, endedAt: end,
            attributions: shares, exercises: [.init(index: 0, title: "Bench", templateID: "bench", sets: [
                .init(index: 0, type: "normal", weightKilograms: 100, repetitions: 5, distanceMetres: nil,
                      durationSeconds: nil, rpe: nil, attributions: shares, isScored: true, message: nil)
            ])], detailsAvailable: true, detailMessage: nil, recoveryEnergyDebit: debit)
        _ = try await SQLiteWorkoutScoreStore(database: database, now: { scoredAt ?? end }, user: .owner,
            visitorLogger: Logger(label: "test.old-energy") { _ in EnergyCapturingLogHandler(recorder: recorder) },
            pilotDropRoll: { 0.999 })
            .commit(workoutID: id, xpBySkill: [.chest: 400], kind: .earned, occurredAt: end, rollingBests: [:],
                    workout: workout, recoveryEnergyDebit: debit)
        // An Energy check replays the workout, which needs what it was scored from.
        let input = WorkoutScoringInput(bodyMassAtIngestKilograms: 80, exercises: [
            .init(sourceExerciseIndex: 0, exerciseType: "weight_reps",
                  sets: [.init(sourceSetIndex: 0, effectiveLoadAtIngest: 100)], modifiersBySkill: [:])
        ])
        let json = String(decoding: try JSONEncoder().encode(input), as: UTF8.self)
        try await database.writer.write { db in
            try db.execute(sql: "INSERT INTO workout_scoring_input (user_id, workout_id, input_json) VALUES ('owner', ?, ?)",
                           arguments: [id, json])
        }
    }

    private func check(_ database: IronroadDatabase, by store: String = "phone", balance: Int,
                       at instant: Date) async throws -> WorkoutEnergyXPApplyResult {
        let row = try await outcome(database)
        let attestation = RecoveryEnergyXPAttestationPayload(formulaVersion: row["formula_version"],
            evidenceVersion: row["evidence_version"], workoutID: "workout", challenge: row["challenge"],
            preWorkoutBalance: balance, energyRulesVersion: row["issued_energy_rules_version"], storeInstanceID: store,
            ledgerRevision: 2, workoutCursor: 1, computedAt: instant, evidenceStatus: .complete)
        return try await SQLiteRecoveryEnergyXPStore(database: database, now: { instant }).apply(attestation, for: .owner)
    }

    private func estimate(_ database: IronroadDatabase) async throws -> CachedEnergyEstimate {
        try await database.writer.read { db in
            try shadowEstimate(workoutID: "workout", startedAt: start, at: start, for: .owner, in: db)
        }
    }

    private func outcome(_ database: IronroadDatabase) async throws -> SQLiteTestRowSnapshot {
        try await database.writer.read { db in
            try #require(try SQLiteTestRowSnapshot.fetchOne(db,
                sql: "SELECT * FROM recovery_energy_xp_outcome WHERE workout_id = 'workout'"))
        }
    }

    private func chest(_ database: IronroadDatabase) async throws -> Double {
        try #require(try await SQLiteSkillXPStore(database: database).totals(for: .owner).first { $0.skill == .chest }).total
    }

    /// The same row a player with no reading at all gets.
    private func expectNoReading(_ database: IronroadDatabase, sourceLocation: SourceLocation = #_sourceLocation) async throws {
        let row = try await outcome(database)
        #expect(row["evidence_source"] as String == "none" && row["status"] as String == "neutralUnavailable",
                sourceLocation: sourceLocation)
        #expect(row["multiplier_numerator"] as Int == 1 && row["multiplier_denominator"] as Int == 1,
                sourceLocation: sourceLocation)
        #expect(row["scored_status"] as String == "neutralUnavailable", sourceLocation: sourceLocation)
        #expect(row["check_closes_at"] as Double == start.timeIntervalSince1970 + 7 * day, sourceLocation: sourceLocation)
        for column in ["pre_workout_balance", "tier", "energy_snapshot_row", "scored_balance", "computed_at", "check_confirmed_at"] {
            #expect(row.optional(column) as DatabaseValue? == nil, "\(column)", sourceLocation: sourceLocation)
        }
    }

    private func expectSweepsChangeNothing(_ database: IronroadDatabase, attempted: Int,
                                           sourceLocation: SourceLocation = #_sourceLocation) async throws {
        let before = try await database.writer.read { try SQLiteTestRowSnapshot.fetchEveryTable($0) }
        let store = SQLiteRecoveryEnergyXPStore(database: database)
        for pass in 1...3 {
            let batch = try await store.reestimateOpen(at: start.addingTimeInterval(3_600 + Double(pass) * 300), limit: 100)
            #expect(batch.attemptedCount == attempted && batch.changedCount == 0, sourceLocation: sourceLocation)
        }
        #expect(try await database.writer.read { try SQLiteTestRowSnapshot.fetchEveryTable($0) } == before,
                sourceLocation: sourceLocation)
    }
}
