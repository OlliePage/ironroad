import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing
@testable import IronroadPersistence

@Suite("Authoritative weekly skill training XP")
struct SQLiteSkillWeeklyXPTests {
    private func instant(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }

    private func seedAward(_ id: String, xp: Double, at: Date, in db: Database,
                           user: UserID = .owner, kind: XPKind = .earned) throws {
        try claimAward(workoutID: id, kind: kind, occurredAt: at, in: db, for: user)
        try db.execute(sql: """
            INSERT INTO xp_event(user_id,workout_id,skill,xp,kind,occurred_at)
            VALUES (?,?,'chest',?,?,?)
            """, arguments: [user.rawValue, id, xp, kind.rawValue, at.timeIntervalSince1970])
    }

    @Test("Thirteen weeks and over one hundred exercise rows never truncate to a ledger page")
    func wholeHistoryAndEmptyWeeks() async throws {
        let database = try IronroadDatabase.inMemory()
        let now = instant("2026-10-28T12:00:00Z")
        let calendar = SkillWeeklyXP.calendar
        let current = try #require(calendar.dateInterval(of: .weekOfYear, for: now)?.start)
        try await database.writer.write { db in
            for week in 0...12 where week != 3 {
                let date = calendar.date(byAdding: .weekOfYear, value: week - 12, to: current)!.addingTimeInterval(3_600)
                for visit in 0..<10 {
                    let id = "week-\(week)-visit-\(visit)"
                    try seedAward(id, xp: 30, at: date, in: db)
                    try db.execute(sql: "INSERT INTO workout_log(user_id,workout_id,title,ended_at) VALUES ('owner',?,'Curls',?)",
                        arguments: [id, date.timeIntervalSince1970])
                    for exercise in 0..<2 {
                        try db.execute(sql: "INSERT INTO workout_exercise(user_id,workout_id,exercise_index,title) VALUES ('owner',?,?,'Curl')", arguments: [id, exercise])
                        try db.execute(sql: "INSERT INTO workout_set(user_id,workout_id,exercise_index,set_index,set_type,is_scored) VALUES ('owner',?,?,0,'normal',1)", arguments: [id, exercise])
                        try db.execute(sql: "INSERT INTO workout_set_xp(user_id,workout_id,exercise_index,set_index,skill,xp) VALUES ('owner',?,?,0,'chest',15)", arguments: [id, exercise])
                    }
                }
            }
            try seedAward("future-week", xp: 999, at: calendar.date(byAdding: .weekOfYear, value: 1, to: current)!, in: db)
        }
        let store = SQLiteSkillLedgerStore(database: database, now: { now })
        let oneAward = try await store.entries(for: .chest, awardLimit: 1, includeDecayEvents: false, user: .owner)
        let largePage = try await store.entries(for: .chest, awardLimit: 100, user: .owner)
        let history = try #require(oneAward.weeklyXP)
        #expect(oneAward.entries.count == 1) // Future legacy award has no exercise trace.
        #expect(oneAward.hasMore)
        #expect(history == largePage.weeklyXP)
        #expect(history.count == 12)
        #expect(history.map(\.weekStart) == SkillWeeklyXP.weekStarts(containing: now))
        #expect(history.map(\.xp) == (1...12).map { $0 == 3 ? 0.0 : 300.0 })
        #expect(history.reduce(0) { $0 + $1.xp } == 3_300)
        let rowCount = try await database.writer.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM workout_set_xp")!
        }
        #expect(rowCount > 100)
    }

    @Test("A new skill has twelve known zero weeks, also with an empty ledger page")
    func zeroHistory() async throws {
        let database = try IronroadDatabase.inMemory()
        let now = instant("2026-01-01T12:00:00Z")
        let store = SQLiteSkillLedgerStore(database: database, now: { now })
        for limit in [0, 1, 100] {
            let page = try await store.entries(for: .chest, awardLimit: limit, user: .owner)
            #expect(page.entries.isEmpty)
            #expect(page.weeklyXP?.count == 12)
            #expect(page.weeklyXP?.allSatisfy { $0.xp == 0 } == true)
        }
    }

    @Test("Account, London Monday boundaries, grants, decay and memory stay separate")
    func exclusionsAndAccountIsolation() async throws {
        let database = try IronroadDatabase.inMemory()
        let now = instant("2026-03-30T12:00:00Z")
        let monday = instant("2026-03-29T23:00:00Z")
        let other = try UserID("weekly-other")
        try await database.writer.write { db in
            try seedAward("before-midnight", xp: 20, at: monday.addingTimeInterval(-1), in: db)
            try seedAward("at-midnight", xp: 30, at: monday, in: db)
            try seedAward("lamp", xp: 9_999, at: monday, in: db, kind: .granted)
            try seedAward("foreign", xp: 777, at: monday, in: db, user: other)
            try db.execute(sql: "INSERT INTO muscle_memory_event(user_id,workout_id,skill,xp_bonus,occurred_at) VALUES ('owner','at-midnight','chest',500,?)", arguments: [monday.timeIntervalSince1970])
            try db.execute(sql: "INSERT INTO skill_decay_event(user_id,skill,evaluated_day,xp_removed,occurred_at) VALUES ('owner','chest','2026-03-30',400,?)", arguments: [monday.timeIntervalSince1970])
            // A foreign pending Energy row deliberately shares the owner's award ID.
            try db.execute(sql: "INSERT INTO workout_log(user_id,workout_id,title,ended_at) VALUES ('weekly-other','at-midnight','Foreign',?)", arguments: [monday.timeIntervalSince1970])
            try db.execute(sql: "INSERT INTO recovery_energy_workout_debit(user_id,workout_id,started_at,occurred_at,title,cost,formula_version) VALUES ('weekly-other','at-midnight',?,?,'Foreign',10,1)", arguments: [monday.timeIntervalSince1970, monday.timeIntervalSince1970])
            try db.execute(sql: "INSERT INTO recovery_energy_xp_outcome(user_id,workout_id,challenge,status,deadline_at,multiplier_numerator,multiplier_denominator,formula_version,evidence_version,issued_energy_rules_version) VALUES ('weekly-other','at-midnight','weekly-foreign','pending',?,1,1,1,1,1)", arguments: [now.timeIntervalSince1970])
            // An actual legacy pending outcome contributes no progression XP.
            // Modern provisional cached/no-cache awards are already terminal.
            try seedAward("legacy-pending", xp: 888, at: monday, in: db)
            try db.execute(sql: "INSERT INTO workout_log(user_id,workout_id,title,ended_at) VALUES ('owner','legacy-pending','Pending',?)", arguments: [monday.timeIntervalSince1970])
            try db.execute(sql: "INSERT INTO recovery_energy_workout_debit(user_id,workout_id,started_at,occurred_at,title,cost,formula_version) VALUES ('owner','legacy-pending',?,?,'Pending',10,1)", arguments: [monday.timeIntervalSince1970, monday.timeIntervalSince1970])
            try db.execute(sql: "INSERT INTO recovery_energy_xp_outcome(user_id,workout_id,challenge,status,deadline_at,multiplier_numerator,multiplier_denominator,formula_version,evidence_version,issued_energy_rules_version) VALUES ('owner','legacy-pending','weekly-own-pending','pending',?,1,1,1,1,1)", arguments: [now.timeIntervalSince1970])
        }
        let store = SQLiteSkillLedgerStore(database: database, now: { now })
        let own = try #require(try await store.entries(for: .chest, awardLimit: 1, user: .owner).weeklyXP)
        let foreign = try #require(try await store.entries(for: .chest, awardLimit: 1, user: other).weeklyXP)
        #expect(own.suffix(2).map(\.xp) == [20, 30])
        #expect(own.reduce(0) { $0 + $1.xp } == 50)
        #expect(foreign.last?.xp == 777)
    }

    @Test("Protected history cursors do not limit the canonical earned series")
    func cursorIndependence() async throws {
        let database = try IronroadDatabase.inMemory()
        let now = instant("2026-10-15T12:00:00Z")
        try await database.writer.write { db in
            for index in 0..<3 {
                let date = now.addingTimeInterval(Double(-index * 86_400))
                let id = "source-\(index)"
                try seedAward(id, xp: Double(10 + index), at: date, in: db)
                try captureInitialEnergyHistory(source: .init(kind: "award", id: id, capturedAt: date,
                    requireReceiptAgreement: false), in: db, for: .owner)
            }
        }
        let store = SQLiteSkillLedgerStore(database: database, now: { now })
        let first = try await store.entries(for: .chest, awardLimit: 1, user: .owner)
        let cursor = try #require(first.nextCursor)
        let second = try await store.entries(for: .chest, awardLimit: 1, includeDecayEvents: true, after: cursor, user: .owner)
        #expect(first.entries.map(\.id) != second.entries.map(\.id))
        #expect(first.weeklyXP == second.weeklyXP)
        #expect(first.weeklyXP?.last?.xp == 33)
    }

    @Test("Modern provisional earned XP and its Energy check include Bonus once without rewriting frozen history")
    func canonicalEnergyBonusAndFrozenHistory() async throws {
        let database = try IronroadDatabase.inMemory()
        let ordinary = try IronroadDatabase.inMemory()
        let bonus = SQLiteBonusWeekendStore(database: database)
        try await bonus.configure(enabled: true, at: instant("2026-01-01T00:00:00Z"), seed: 42)
        let start = try await database.writer.read { db in
            Date(timeIntervalSince1970: try #require(try Double.fetchOne(db,
                sql: "SELECT MIN(starts_at) FROM bonus_weekend_schedule WHERE year = 2026")))
        }
        let now = start.addingTimeInterval(3_600)
        let fixture = SQLiteEnergyCheckReplayTests()
        try await fixture.process(database, id: "weekend", at: now, sets: 3, cardio: true, cached: true)
        try await fixture.process(ordinary, id: "weekend", at: now, sets: 3, cardio: true, cached: true)
        let ledger = SQLiteSkillLedgerStore(database: database, now: { now })
        let provisional = try #require(try await ledger.entries(for: .chest, awardLimit: 1, user: .owner).weeklyXP?.last?.xp)
        let baseline = try #require(try await SQLiteSkillXPStore(database: ordinary).totals(for: .owner).first { $0.skill == .chest })
        #expect(provisional > 0)
        #expect(abs(provisional - baseline.earned * BonusWeekend.multiplier) < 1e-8)
        let original = try #require(try await SQLiteWorkoutHistoryStore(database: database)
            .workout(id: "weekend", frozenOriginal: true, for: .owner))
        let originalBytes = try #require(try await database.writer.read { db in
            try String.fetchOne(db, sql: "SELECT display_json FROM energy_history_source WHERE user_id='owner' AND source_kind='award' AND source_id='weekend'")
        })
        #expect(original.bonusWeekend?.startsAt == start)
        let energy = SQLiteRecoveryEnergyXPStore(database: database, bodyMassResolver: { _, _, _ in 80 }, now: { now })
        let challenge = try #require(try await energy.pendingChallenges(limit: 50, for: .owner).challenges.first)
        let evidence = RecoveryEnergyXPAttestationPayload(formulaVersion: challenge.formulaVersion, evidenceVersion: challenge.evidenceVersion,
            workoutID: "weekend", challenge: challenge.challenge, preWorkoutBalance: 100,
            energyRulesVersion: challenge.energyRulesVersion, storeInstanceID: "phone", ledgerRevision: 1,
            workoutCursor: challenge.requiredDebitCursor, computedAt: now, evidenceStatus: .complete)
        guard case .applied = try await energy.apply(evidence, for: .owner) else {
            Issue.record("The issued Energy check must apply"); return
        }
        let totals = try await SQLiteSkillXPStore(database: database).totals(for: .owner)
        let rules = try #require(RecoveryEnergyXPRules.supported(formulaVersion: challenge.formulaVersion,
            evidenceVersion: challenge.evidenceVersion))
        let activitySkills = try await database.writer.read { db in
            try String.fetchAll(db, sql: "SELECT DISTINCT skill FROM xp_event WHERE user_id='owner' AND workout_id LIKE 'activity-%' AND xp > 0")
                .compactMap(Skill.init(rawValue:))
        }
        #expect(!activitySkills.isEmpty)
        #expect(abs(try #require(totals.first { $0.skill == .chest }).earned
            - provisional * rules.freshLegsMultiplier.value) < 1e-8)
        for skill in [Skill.chest] + activitySkills {
            let series = try #require(try await ledger.entries(for: skill, awardLimit: 1, user: .owner).weeklyXP)
            let total = try #require(totals.first { $0.skill == skill })
            #expect(total.earned > 0)
            #expect(abs(series.reduce(0) { $0 + $1.xp } - total.earned) < 1e-8)
        }
        try await bonus.configure(enabled: false, at: now)
        let after = try #require(try await database.writer.read { db in
            try String.fetchOne(db, sql: "SELECT display_json FROM energy_history_source WHERE user_id='owner' AND source_kind='award' AND source_id='weekend'")
        })
        #expect(after == originalBytes)
    }
}
