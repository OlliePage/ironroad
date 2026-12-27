import IronroadCore
import IronroadServer
import Foundation
import GRDB
import Testing

@testable import IronroadPersistence

// A midnight UTC instant, matching the decay and muscle-memory suites' own
// precedent, so day arithmetic is exact.
private let dayZero = Date(timeIntervalSince1970: 86_400 * 19_700)
private let secondsPerDay: Double = 86_400
private let tolerance = 1e-6

private let enduranceSource = DerivedAwardSources.source(id: "healthkit.workout.endurance")!
private let mindfulSource = DerivedAwardSources.source(id: "healthkit.mindful-minutes")!

private func makeRequest(
    awardID: String = "derived-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2",
    source: String = enduranceSource.id,
    skill: Skill = .endurance,
    xp: Double = 1_250,
    occurredAt: Date = dayZero,
    formulaVersion: Int = 1
) -> DerivedAwardRequest {
    DerivedAwardRequest(
        awardID: awardID, source: source, skill: skill, xp: xp,
        occurredAt: occurredAt, formulaVersion: formulaVersion
    )
}

private func xp(_ level: Int) -> Double {
    Double(LevelCurve.xp(forLevel: level))
}

private func xpEventRows(
    workoutID: String,
    in database: IronroadDatabase
) throws -> [(skill: String, xp: Double, kind: String)] {
    try database.writer.read { db in
        try Row.fetchAll(
            db,
            sql: "SELECT skill, xp, kind FROM xp_event WHERE workout_id = ? ORDER BY id",
            arguments: [workoutID]
        ).map { ($0["skill"], $0["xp"], $0["kind"]) }
    }
}

@Suite("SQLite derived award store")
struct SQLiteDerivedAwardStoreTests {

    @Test("Earned XP without its historical source refuses causal scoring before writes")
    func unknownEarnedSourceRefusesMutation() async throws {
        let database = try IronroadDatabase.inMemory()
        try await SQLiteSkillXPStore(database: database).append(workoutID: "orphan-history", xpBySkill: [.endurance: xp(50)],
            kind: .earned, occurredAt: dayZero, for: .owner)
        let before = try await database.writer.read { db in
            try Row.fetchAll(db, sql: "SELECT * FROM xp_event ORDER BY id").map(\.description)
        }
        let request = makeRequest(occurredAt: dayZero.addingTimeInterval(60 * secondsPerDay))
        await #expect(throws: SQLiteProjectionStoreError.missingHistoricalAdaptation(workoutID: "orphan-history")) {
            try await SQLiteDerivedAwardStore(database: database, pilotDropRoll: { 0.999 }).record(request, source: enduranceSource, receivedAt: request.occurredAt, for: .owner)
        }
        let after = try await database.writer.read { db in
            (try Row.fetchAll(db, sql: "SELECT * FROM xp_event ORDER BY id").map(\.description),
             try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM derived_award"),
             try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM projection_run"))
        }
        #expect(after.0 == before && after.1 == 0 && after.2 == 0)
    }

    @Test("A recorded award appears in SQLiteSkillXPStore.totals as earned")
    func recordedAwardAppearsAsEarned() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteDerivedAwardStore(database: database, pilotDropRoll: { 0.999 })
        let request = makeRequest()

        let result = try await store.record(
            request, source: enduranceSource, receivedAt: dayZero, for: .owner
        )
        guard case .recorded(let totals, _) = result else {
            Issue.record("Expected .recorded, got \(result)")
            return
        }
        // Decision 39: from v4 endurance takes P at its own level, so the
        // 1,250 base is credited at P(1) under the current version, exactly
        // as the prayer test below expects for its 600. The stored base
        // stays 1,250 (asserted on the derived_award row elsewhere).
        let expectedEarned = 1_250 * ScoringVersion.current.levelMultiplier(forLevel: 1)
        #expect(abs(totals.earned - expectedEarned) < tolerance)
        #expect(totals.granted == 0)

        let skillTotals = try await SQLiteSkillXPStore(database: database).totals(for: .owner)
        let endurance = try #require(skillTotals.first { $0.skill == .endurance })
        #expect(abs(endurance.earned - expectedEarned) < tolerance)

        let rows = try xpEventRows(workoutID: request.awardID, in: database)
        #expect(rows.count == 1)
        #expect(rows.first?.skill == Skill.endurance.rawValue)
        #expect(rows.first?.kind == XPKind.earned.rawValue)
    }

    @Test("GET /workouts' store lists it with the source title and zero exercises")
    func listedWithSourceTitleAndNoExercises() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteDerivedAwardStore(database: database, pilotDropRoll: { 0.999 })
        let request = makeRequest(source: mindfulSource.id, skill: .prayer, xp: 600)

        _ = try await store.record(
            request, source: mindfulSource, receivedAt: dayZero, for: .owner
        )

        let rows = try await SQLiteWorkoutHistoryStore(database: database)
            .recentWorkouts(limit: 50, for: .owner)
        let row = try #require(rows.first { $0.id == request.awardID })
        #expect(row.title == "Mindful minutes")
        #expect(row.exerciseCount == 0)
        #expect(row.detailsAvailable == true)
        let expectedProgression = 600 * ScoringVersion.current.levelMultiplier(forLevel: 1)
        #expect(abs(row.totalXP - expectedProgression) < tolerance)
        #expect(row.attributions.first { $0.skill == Skill.prayer.rawValue }?.xp == expectedProgression)
        let recordedBase = try await database.writer.read { db in
            try Double.fetchOne(db, sql: "SELECT xp FROM derived_award WHERE award_id = ?", arguments: [request.awardID])
        }
        #expect(recordedBase == 600)
    }

    @Test("The same request twice answers .duplicate with one xp_event row")
    func sameRequestTwiceIsDuplicate() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteDerivedAwardStore(database: database, pilotDropRoll: { 0.999 })
        let request = makeRequest()

        let first = try await store.record(
            request, source: enduranceSource, receivedAt: dayZero, for: .owner
        )
        guard case .recorded = first else {
            Issue.record("Expected .recorded, got \(first)")
            return
        }

        let second = try await store.record(
            request, source: enduranceSource,
            receivedAt: dayZero.addingTimeInterval(60), for: .owner
        )
        guard case .duplicate(let totals, _) = second else {
            Issue.record("Expected .duplicate, got \(second)")
            return
        }
        // The base 1,250 credited at P(1) under the current version (decision 39).
        #expect(abs(totals.earned - 1_250 * ScoringVersion.current.levelMultiplier(forLevel: 1)) < tolerance)

        let rows = try xpEventRows(workoutID: request.awardID, in: database)
        #expect(rows.count == 1)
    }

    @Test("A changed xp under the same awardID answers .conflict and writes nothing")
    func changedBodyIsConflict() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteDerivedAwardStore(database: database, pilotDropRoll: { 0.999 })
        let request = makeRequest(xp: 1_250)

        let first = try await store.record(
            request, source: enduranceSource, receivedAt: dayZero, for: .owner
        )
        guard case .recorded = first else {
            Issue.record("Expected .recorded, got \(first)")
            return
        }

        let changed = makeRequest(xp: 999)
        let second = try await store.record(
            changed, source: enduranceSource, receivedAt: dayZero, for: .owner
        )
        #expect(second == .conflict)

        // Nothing about the first record moved: one event, the base 1,250
        // credited at P(1) under the current version (decision 39).
        let rows = try xpEventRows(workoutID: request.awardID, in: database)
        #expect(rows.count == 1)
        #expect(abs((rows.first?.xp ?? 0) - 1_250 * ScoringVersion.current.levelMultiplier(forLevel: 1)) < tolerance)
    }

    @Test("A decayed endurance skill regains under muscle memory")
    func decayedSkillRegainsUnderMuscleMemory() async throws {
        let database = try IronroadDatabase.inMemory()
        let xpStore = SQLiteSkillXPStore(database: database)
        try await seedRecordedPeak(database: database)
        let decayStore = SQLiteSkillDecayStore(database: database)
        // Cardio grace is 7 days; 60 idle days take endurance well below peak.
        let sixtyDaysOn = dayZero.addingTimeInterval(60 * secondsPerDay)
        _ = try await decayStore.evaluate(at: sixtyDaysOn, for: .owner)
        let before = try #require(
            try await xpStore.totals(for: .owner).first { $0.skill == .endurance }
        )
        #expect(before.peakLevel == 50)
        #expect(before.level < 50)

        let store = SQLiteDerivedAwardStore(database: database, pilotDropRoll: { 0.999 })
        let request = makeRequest(
            awardID: "derived-1a2b3c4d-1234-4321-8765-1234567890ab",
            xp: 1_000,
            occurredAt: sixtyDaysOn
        )
        let result = try await store.record(
            request, source: enduranceSource, receivedAt: request.occurredAt, for: .owner
        )
        guard case .recorded(let after, _) = result else {
            Issue.record("Expected .recorded, got \(result)")
            return
        }
        // The muscle-memory bonus reads the base; the credited progression
        // carries P at the decayed level the skill held before the award
        // (decision 39: endurance takes P under the current version).
        let expectedBonus = (MuscleMemory.Rules.default.multiplier - 1) * 1_000
        let expectedProgression = 1_000 * ScoringVersion.current.levelMultiplier(forLevel: before.level)
        #expect(abs(after.muscleMemory - expectedBonus) < tolerance)
        #expect(abs(after.total - (before.total + expectedProgression + expectedBonus)) < tolerance)
    }

    @Test("Atrophy's grace resets: no new decay row the day after a derived award")
    func gracePeriodResets() async throws {
        let database = try IronroadDatabase.inMemory()
        let xpStore = SQLiteSkillXPStore(database: database)
        try await seedRecordedPeak(database: database)
        let decayStore = SQLiteSkillDecayStore(database: database)
        let tenDaysOn = dayZero.addingTimeInterval(10 * secondsPerDay)
        let firstBatch = try await decayStore.evaluate(at: tenDaysOn, for: .owner)
        #expect(firstBatch.appendedRowCount > 0)

        let store = SQLiteDerivedAwardStore(database: database, pilotDropRoll: { 0.999 })
        let freshSession = dayZero.addingTimeInterval(11 * secondsPerDay)
        let request = makeRequest(
            awardID: "derived-2b3c4d5e-2345-4321-8765-234567890abc",
            xp: 500,
            occurredAt: freshSession
        )
        _ = try await store.record(
            request, source: enduranceSource, receivedAt: freshSession, for: .owner
        )

        // A day later, still well inside the fresh 7-day grace: nothing new.
        let dayAfterSession = freshSession.addingTimeInterval(secondsPerDay)
        let secondBatch = try await decayStore.evaluate(at: dayAfterSession, for: .owner)
        #expect(secondBatch.appendedRowCount == 0)
        #expect(secondBatch.totalXPRemoved == 0)
    }

    @Test(
        "A zero-XP award is recorded, adds nothing to totals, and still resets Atrophy's grace — the assumption HANDOVER advertises"
    )
    func zeroXPAwardRecordsAndResetsGrace() async throws {
        let database = try IronroadDatabase.inMemory()
        let xpStore = SQLiteSkillXPStore(database: database)
        try await seedRecordedPeak(database: database)
        let decayStore = SQLiteSkillDecayStore(database: database)
        let tenDaysOn = dayZero.addingTimeInterval(10 * secondsPerDay)
        let firstBatch = try await decayStore.evaluate(at: tenDaysOn, for: .owner)
        #expect(firstBatch.appendedRowCount > 0)
        let freshSession = dayZero.addingTimeInterval(11 * secondsPerDay)
        _ = try await decayStore.evaluate(at: freshSession, for: .owner)
        let before = try #require(
            try await xpStore.totals(for: .owner).first { $0.skill == .endurance }
        )

        let store = SQLiteDerivedAwardStore(database: database, pilotDropRoll: { 0.999 })
        let request = makeRequest(
            awardID: "derived-3c4d5e6f-3456-4321-8765-34567890abcd",
            xp: 0,
            occurredAt: freshSession
        )
        let result = try await store.record(
            request, source: enduranceSource, receivedAt: freshSession, for: .owner
        )
        guard case .recorded(let after, _) = result else {
            Issue.record("Expected .recorded, got \(result)")
            return
        }
        // Zero XP is accepted and recorded, but adds nothing to the total.
        #expect(abs(after.total - before.total) < tolerance)

        let rows = try xpEventRows(workoutID: request.awardID, in: database)
        #expect(rows.count == 1)
        #expect(rows.first?.xp == 0)

        // A day later, still well inside the fresh 7-day grace: nothing
        // new, proving the zero-XP award reset Atrophy's grace exactly as
        // a nonzero one does (SQLiteDerivedAwardStoreTests.gracePeriodResets
        // proves the same for a nonzero award).
        let dayAfterSession = freshSession.addingTimeInterval(secondsPerDay)
        let secondBatch = try await decayStore.evaluate(at: dayAfterSession, for: .owner)
        #expect(secondBatch.appendedRowCount == 0)
        #expect(secondBatch.totalXPRemoved == 0)
    }

    @Test("A second account cannot see the first's derived award")
    func secondAccountInvisible() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteDerivedAwardStore(database: database, pilotDropRoll: { 0.999 })
        let other = try UserID("second-account")
        // Distinct award ids, as two real accounts would generate: `xp_award`
        // claims a marker on `(workout_id, kind)` alone, with no `user_id`
        // in that key (the same shape every award type shares today, not a
        // rule this store introduces — see HANDOVER, *Multi-user seams*:
        // accounts are an explicit non-goal). Two accounts racing the exact
        // same client-generated UUID is not a scenario this store — or any
        // existing award path — claims to arbitrate.
        let ownerRequest = makeRequest(awardID: "derived-11111111-1111-4111-8111-111111111111")
        let otherRequest = makeRequest(awardID: "derived-22222222-2222-4222-8222-222222222222")

        _ = try await store.record(
            ownerRequest, source: enduranceSource, receivedAt: dayZero, for: .owner
        )

        let otherTotalsBefore = try await SQLiteSkillXPStore(database: database).totals(for: other)
        let enduranceBefore = try #require(otherTotalsBefore.first { $0.skill == .endurance })
        #expect(enduranceBefore.earned == 0)

        let result = try await store.record(
            otherRequest, source: enduranceSource, receivedAt: dayZero, for: other
        )
        guard case .recorded(let otherAfter, _) = result else {
            Issue.record("Expected .recorded for a distinct account, got \(result)")
            return
        }
        // This overload stamps the current scoring version, independently of
        // the client's formulaVersion. Each account starts at level one.
        let levelOneMultiplier = ScoringVersion.current.levelMultiplier(forLevel: 1)
        #expect(abs(otherAfter.earned - otherRequest.xp * levelOneMultiplier) < tolerance)

        // The owner's totals are unaffected by the other account's award.
        let ownerTotals = try await SQLiteSkillXPStore(database: database).totals(for: .owner)
        let ownerEndurance = try #require(ownerTotals.first { $0.skill == .endurance })
        #expect(abs(ownerEndurance.earned - ownerRequest.xp * levelOneMultiplier) < tolerance)
    }

    @Test(
        "A recorded derived award renders through both read paths: title, XP, no exercise trace and detailsAvailable false throughout"
    )
    func rendersThroughBothReadPaths() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteDerivedAwardStore(database: database, pilotDropRoll: { 0.999 })
        let request = makeRequest(xp: 900)

        _ = try await store.record(
            request, source: enduranceSource, receivedAt: dayZero, for: .owner
        )

        let detail = try #require(
            try await SQLiteWorkoutHistoryStore(database: database)
                .workout(id: request.awardID, for: .owner)
        )
        #expect(detail.title == "Steady-state effort")
        // Both read paths expose credited XP, including v4's P(1), not base XP.
        let expectedEarned = request.xp * ScoringVersion.current.levelMultiplier(forLevel: 1)
        #expect(abs(detail.totalXP - expectedEarned) < tolerance)
        #expect(detail.exercises == [])
        #expect(detail.detailsAvailable == false)

        let ledger = try await SQLiteSkillLedgerStore(database: database)
            .entries(for: .endurance, awardLimit: 50, user: .owner)
        let entry = try #require(ledger.entries.first { $0.workoutID == request.awardID })
        #expect(entry.workoutTitle == "Steady-state effort")
        #expect(abs(entry.xp - expectedEarned) < tolerance)
        #expect(entry.detailsAvailable == false)
    }

    @Test("record stamps derived_award.scoring_version and workout_log.scoring_version with the version passed")
    func recordStampsVersion() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteDerivedAwardStore(database: database, pilotDropRoll: { 0.999 })
        let request = makeRequest()

        // Deliberately v2: both stamped columns' own SQL `DEFAULT 1` equals
        // v1's id, so a test that passed v1 could pass even if the Swift
        // call site never bound either column. v2 cannot — this holds
        // regardless of what `ScoringVersion.current` resolves to, since
        // this test passes the version explicitly and never reads `current`
        // at all.
        _ = try await store.record(
            request, source: enduranceSource, receivedAt: dayZero,
            scoringVersion: ScoringVersion.v2.id, for: .owner
        )

        let versions = try await database.writer.read { db -> (Int?, Int?) in
            let derivedAwardVersion = try Int.fetchOne(
                db,
                sql: "SELECT scoring_version FROM derived_award WHERE award_id = ?",
                arguments: [request.awardID]
            )
            let workoutLogVersion = try Int.fetchOne(
                db,
                sql: "SELECT scoring_version FROM workout_log WHERE workout_id = ?",
                arguments: [request.awardID]
            )
            return (derivedAwardVersion, workoutLogVersion)
        }
        #expect(versions.0 == ScoringVersion.v2.id)
        #expect(versions.1 == ScoringVersion.v2.id)
    }

    @Test("received_at is the injected clock, not occurredAt")
    func receivedAtIsTheInjectedClock() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteDerivedAwardStore(database: database, pilotDropRoll: { 0.999 })
        let occurredAt = dayZero
        let receivedAt = dayZero.addingTimeInterval(3 * 60 * 60)
        let request = makeRequest(occurredAt: occurredAt)

        _ = try await store.record(
            request, source: enduranceSource, receivedAt: receivedAt, for: .owner
        )

        let storedReceivedAt = try await database.writer.read { db in
            try Double.fetchOne(
                db,
                sql: "SELECT received_at FROM derived_award WHERE award_id = ?",
                arguments: [request.awardID]
            )
        }
        #expect(storedReceivedAt == receivedAt.timeIntervalSince1970)
    }
}

/// A real legacy derived stream supplies both the recorded base and the dated
/// training context. Bare earned rows cannot prove that history during replay.
private func seedRecordedPeak(database: IronroadDatabase) async throws {
    let store = SQLiteDerivedAwardStore(database: database, pilotDropRoll: { 0.999 })
    for index in 1...2 {
        let request = makeRequest(awardID: "derived-00000000-0000-4000-8000-" + String(format: "%012d", index), xp: xp(50) / 2)
        let source = try DerivedAwards.validate(request, now: dayZero)
        _ = try await store.record(request, source: source, receivedAt: dayZero, scoringVersion: 1, for: .owner)
    }
}
