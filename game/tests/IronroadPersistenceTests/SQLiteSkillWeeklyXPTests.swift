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
            #expect(page.todayXP == 0)
        }
    }

    @Test("Today runs from London midnight to London midnight, not from UTC midnight", arguments: [
        ("2026-07-14T22:59:59Z", 10.0), // Tuesday, 23:59:59 in London
        ("2026-07-14T23:00:00Z", 60.0), // Wednesday, midnight
        ("2026-07-15T22:59:59Z", 60.0), // Wednesday, 23:59:59
        ("2026-07-15T23:00:00Z", 80.0)  // Thursday, midnight
    ])
    func todayAcrossLondonMidnight(_ clock: String, _ today: Double) async throws {
        let database = try IronroadDatabase.inMemory()
        let now = instant(clock)
        try await database.writer.write { db in
            try seedAward("tuesday-last-second", xp: 10, at: instant("2026-07-14T22:59:59Z"), in: db)
            try seedAward("wednesday-midnight", xp: 20, at: instant("2026-07-14T23:00:00Z"), in: db)
            try seedAward("wednesday-last-second", xp: 40, at: instant("2026-07-15T22:59:59Z"), in: db)
            try seedAward("thursday-midnight", xp: 80, at: instant("2026-07-15T23:00:00Z"), in: db)
        }
        let page = try await SQLiteSkillLedgerStore(database: database, now: { now })
            .entries(for: .chest, awardLimit: 1, user: .owner)
        #expect(page.todayXP == today)
        #expect(page.weeklyXP?.last?.xp == 150)
    }

    @Test("The 23-hour and 25-hour days when the clocks change are whole days", arguments: [
        ("2026-03-29T00:00:00Z", "2026-03-29T23:00:00Z", 23.0),
        ("2026-10-24T23:00:00Z", "2026-10-26T00:00:00Z", 25.0)
    ])
    func todayOnClockChangeDays(_ first: String, _ next: String, _ hours: Double) async throws {
        let database = try IronroadDatabase.inMemory()
        let start = instant(first), end = instant(next)
        #expect(end.timeIntervalSince(start) == hours * 3_600)
        try await database.writer.write { db in
            try seedAward("day-before", xp: 1, at: start.addingTimeInterval(-1), in: db)
            try seedAward("first-second", xp: 2, at: start, in: db)
            try seedAward("last-second", xp: 4, at: end.addingTimeInterval(-1), in: db)
            try seedAward("day-after", xp: 8, at: end, in: db)
        }
        for now in [start, start.addingTimeInterval(43_200), end.addingTimeInterval(-1)] {
            let page = try await SQLiteSkillLedgerStore(database: database, now: { now })
                .entries(for: .chest, awardLimit: 1, user: .owner)
            #expect(page.todayXP == 6)
        }
    }

    @Test("Seven days add up to that week's figure, also when the clocks change",
          arguments: ["2026-03-23T00:00:00Z", "2026-10-18T23:00:00Z"])
    func sevenDaysMakeTheWeek(_ monday: String) async throws {
        let database = try IronroadDatabase.inMemory()
        let calendar = SkillWeeklyXP.calendar
        let start = instant(monday)
        let midnights = try (0...7).map { try #require(calendar.date(byAdding: .day, value: $0, to: start)) }
        // Each day is worth four times the day before it, so no wrong split adds up.
        let worth = (0..<7).map { pow(4, Double($0)) }
        try await database.writer.write { db in
            for day in 0..<7 {
                try seedAward("first-second-\(day)", xp: worth[day], at: midnights[day], in: db)
                try seedAward("last-second-\(day)", xp: 2 * worth[day],
                    at: midnights[day + 1].addingTimeInterval(-1), in: db)
            }
        }
        var sum = 0.0
        for day in 0..<7 {
            let noon = midnights[day].addingTimeInterval(43_200)
            let page = try await SQLiteSkillLedgerStore(database: database, now: { noon })
                .entries(for: .chest, awardLimit: 1, user: .owner)
            let today = try #require(page.todayXP)
            #expect(today == 3 * worth[day])
            #expect(page.weeklyXP?.last == WeeklyXPPayload(weekStart: start, xp: 16_383))
            sum += today
        }
        #expect(sum == 16_383)
    }

    @Test("One clock reading decides both figures while Sunday turns into Monday")
    func oneClockReading() async throws {
        let database = try IronroadDatabase.inMemory()
        let clock = PassingMidnightClock(first: instant("2026-07-19T22:59:59Z"), later: instant("2026-07-19T23:00:00Z"))
        try await database.writer.write { db in
            try seedAward("sunday", xp: 7, at: instant("2026-07-19T12:00:00Z"), in: db)
            try seedAward("monday", xp: 9, at: instant("2026-07-19T23:00:00Z"), in: db)
        }
        let page = try await SQLiteSkillLedgerStore(database: database, now: { clock.now() })
            .entries(for: .chest, awardLimit: 1, user: .owner)
        #expect(page.todayXP == 7)
        #expect(page.weeklyXP?.last?.xp == 7)
        #expect(clock.readings == 1)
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
        let ownPage = try await store.entries(for: .chest, awardLimit: 1, user: .owner)
        let foreignPage = try await store.entries(for: .chest, awardLimit: 1, user: other)
        let own = try #require(ownPage.weeklyXP)
        let foreign = try #require(foreignPage.weeklyXP)
        #expect(own.suffix(2).map(\.xp) == [20, 30])
        #expect(own.reduce(0) { $0 + $1.xp } == 50)
        #expect(foreign.last?.xp == 777)
        // All of them fall on this same London Monday: only the training counts.
        #expect(ownPage.todayXP == 30)
        #expect(foreignPage.todayXP == 777)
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
        #expect(first.todayXP == 10)
        #expect(second.todayXP == 10)
    }

    /// The Watch's skill page asks for ten rows. Each night of decay is one of
    /// them, so after a break they would be all that the page holds.
    @Test("A short page without decay still reaches the last session after a long break")
    func decayDoesNotCrowdOutTraining() async throws {
        let database = try IronroadDatabase.inMemory()
        let now = instant("2026-10-15T12:00:00Z")
        try await database.writer.write { db in
            let trained = now.addingTimeInterval(-20 * 86_400)
            try seedAward("last-session", xp: 1_000, at: trained, in: db)
            try captureInitialEnergyHistory(source: .init(kind: "award", id: "last-session", capturedAt: trained,
                requireReceiptAgreement: false), in: db, for: .owner)
            for day in 4...15 {
                try db.execute(sql: """
                    INSERT INTO skill_decay_event(user_id,skill,evaluated_day,xp_removed,occurred_at) VALUES ('owner','chest',?,5,?)
                    """, arguments: [String(format: "2026-10-%02d", day), now.addingTimeInterval(Double(day - 15) * 86_400).timeIntervalSince1970])
            }
        }
        let store = SQLiteSkillLedgerStore(database: database, now: { now })
        let withDecay = try await store.entries(for: .chest, awardLimit: 10, user: .owner)
        #expect(withDecay.entries.map(\.kind) == Array(repeating: SkillLedgerEntryKind.decay, count: 10))
        let without = try await store.entries(for: .chest, awardLimit: 10, includeDecayEvents: false, user: .owner)
        #expect(without.entries.map(\.kind) == ["earned"])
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
        let unchecked = try await ledger.entries(for: .chest, awardLimit: 1, user: .owner)
        let provisional = try #require(unchecked.weeklyXP?.last?.xp)
        let baseline = try #require(try await SQLiteSkillXPStore(database: ordinary).totals(for: .owner).first { $0.skill == .chest })
        #expect(provisional > 0)
        #expect(abs(provisional - baseline.earned * BonusWeekend.multiplier) < 1e-8)
        #expect(unchecked.todayXP == provisional)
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
        let checked = try await ledger.entries(for: .chest, awardLimit: 1, user: .owner)
        #expect(abs(try #require(checked.todayXP) - provisional * rules.freshLegsMultiplier.value) < 1e-8)
        for skill in [Skill.chest] + activitySkills {
            let page = try await ledger.entries(for: skill, awardLimit: 1, user: .owner)
            let series = try #require(page.weeklyXP)
            let total = try #require(totals.first { $0.skill == skill })
            #expect(total.earned > 0)
            #expect(abs(series.reduce(0) { $0 + $1.xp } - total.earned) < 1e-8)
            #expect(page.todayXP == series.last?.xp) // The only workout so far is today's.
        }
        try await bonus.configure(enabled: false, at: now)
        let after = try #require(try await database.writer.read { db in
            try String.fetchOne(db, sql: "SELECT display_json FROM energy_history_source WHERE user_id='owner' AND source_kind='award' AND source_id='weekend'")
        })
        #expect(after == originalBytes)
    }
}

/// Reads one time first and another ever after, as if midnight passed between.
private final class PassingMidnightClock: @unchecked Sendable {
    private let first: Date, later: Date
    private let lock = NSLock()
    private var count = 0

    init(first: Date, later: Date) { self.first = first; self.later = later }

    var readings: Int { lock.withLock { count } }

    func now() -> Date {
        lock.withLock {
            count += 1
            return count == 1 ? first : later
        }
    }
}
