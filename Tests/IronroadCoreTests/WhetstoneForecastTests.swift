import Foundation
import Testing
@testable import IronroadCore

private let now = Date(timeIntervalSince1970: 1_800_000_000)
private func day(_ days: Double) -> Date { now.addingTimeInterval(days * 86_400) }
private let current = ScoringVersion.current

private let bench = LiftingXP.Exercise(
    id: "bench", sets: Array(repeating: .init(weightKilograms: 80, repetitions: 8, kind: .normal), count: 4),
    attribution: [.init(skill: .chest, share: 1), .init(skill: .triceps, share: 0.33)])

private func workout(_ id: String, at date: Date) -> ProjectionEntry {
    .workout(WorkoutEntry(id: id, occurredAt: date, scoringVersion: current.id, exercises: [bench], energyMultiplier: 1,
                          bodyMassKilograms: 80, deleted: false))
}

/// `it-charged-items`: the plan counts what a stone at work will pay, as
/// `SQLiteWhetstoneStore` pays it.
@Suite("XP forecast: a Whetstone at work")
struct WhetstoneForecastTests {
    /// High enough that the next level is many sessions away.
    private static let past = ProjectionEntry.derivedAward(DerivedAwardEntry(
        id: "past", occurredAt: day(-10), scoringVersion: current.id, xpBySkill: [.chest: Double(LevelCurve.xp(forLevel: 90))],
        source: "activity", energyMultiplier: 1))

    private func state(_ stones: [Skill: Double], history: [ProjectionEntry] = [WhetstoneForecastTests.past]) throws -> XPForecast.State {
        var state = try XPForecast.fold(stream: history, versions: ScoringVersion.registry, asOf: now,
                                        kineticsWallet: .init(balance: 0, remainderUnits: 0)).state
        state.whetstonesLeft = stones
        return state
    }

    private func plan(_ days: Double) -> XPForecast.PlannedSession {
        .init(id: "day-\(days)", title: "Push", plannedAt: day(days), scoringVersion: current.id, exercises: [bench], bodyMassKilograms: 80,
              energyMultiplier: 1, coverage: .init(exerciseCount: 1, estimatedExerciseCount: 1, notEstimated: []))
    }

    /// What one session earns in Chest with no stone, muscle memory left out.
    private func oneSession() throws -> Double {
        let plain = try XPForecast.forecast(state: try state([:]), sessions: [plan(1)], horizon: day(1)).sessions[0]
        return try #require(plain.xpBySkill[.chest]) - (plain.muscleMemoryBySkill[.chest] ?? 0)
    }

    @Test("Each session that trains its skill is paid again until the stone runs out, and nothing else of it moves")
    func paysUntilItRunsOut() throws {
        let sessions = [plan(1), plan(2), plan(3)], earned = try oneSession()
        let plain = try XPForecast.forecast(state: try state([:]), sessions: sessions, horizon: day(5))
        let paid = try XPForecast.forecast(state: try state([.chest: earned * 1.5]), sessions: sessions, horizon: day(5))
        #expect(plain.sessions.allSatisfy { $0.whetstoneBySkill.isEmpty })
        #expect(paid.sessions.map { Set($0.whetstoneBySkill.keys) } == [[.chest], [.chest], []])
        #expect(abs(paid.sessions[0].whetstoneXP - earned) < 1e-6)
        #expect(abs(paid.sessions[1].whetstoneXP - earned / 2) < 1e-6)
        #expect(paid.sessions.map { $0.assumptions.contains(.whetstone) } == [true, true, false])

        let (with, without) = (paid.sessions[0], plain.sessions[0])
        #expect(abs(with.xp - without.xp - earned) < 1e-6)
        #expect(abs(with.after.xpBySkill[.chest]! - without.after.xpBySkill[.chest]! - earned) < 1e-6)
        #expect(with.exercises == without.exercises && with.kineticsForged == without.kineticsForged)

        // The plan ends exactly where the same three real sessions would.
        let real = try Projection.replay(stream: [
            Self.past, workout("a", at: day(1)), workout("b", at: day(2)), workout("c", at: day(3)),
            .grant(.init(id: "whetstone:1:a", occurredAt: day(1), xpBySkill: [.chest: earned])),
            .grant(.init(id: "whetstone:1:b", occurredAt: day(2), xpBySkill: [.chest: earned / 2]))
        ], versions: ScoringVersion.registry, evaluateDecayThrough: day(5))
        for skill in Skill.allCases {
            #expect(abs(paid.plan.end.xpBySkill[skill]! - real.totals[skill]!.total) < 1e-6, "\(skill)")
        }
    }

    @Test("A comeback and a shake on the session are not paid twice")
    func boostsAreNotDoubled() throws {
        let earned = try oneSession()
        var start = try state([.chest: 1_000_000])
        start.waitingDrink = WorkoutDrinkPayload(itemID: "creatine_shake", multiplier: 1.1)
        start.comebackGapStartedAt = day(-10)
        let session = try XPForecast.forecast(state: start, sessions: [plan(1)], horizon: day(1)).sessions[0]
        #expect(session.comebackMultiplier == 2 && session.drinkMultiplier == 1.1)
        #expect(abs(session.whetstoneXP - earned) < 1e-6)
    }

    @Test("Repeats to the next level count the stone for as long as it lasts", arguments: [0, 1, 1.5, 4.5, 1_000])
    func repeats(sessionsHeld: Double) throws {
        let earned = try oneSession()
        let session = try XPForecast.forecast(state: try state([.chest: earned * sessionsHeld]), sessions: [plan(1)], horizon: day(1)).sessions[0]
        let next = try #require(session.nextLevels[.chest])
        let rate = try #require(session.xpBySkill[.chest]) - session.whetstoneXP, left = earned * max(0, sessionsHeld - 1)
        var count = 1
        while Double(count) * rate + min(left, Double(count) * earned) < next.xpRemaining { count += 1 }
        #expect(count > 2 && next.repeats == count)
    }

    @Test("The date of the next Power milestone counts it as the plan does")
    func theMilestoneAgrees() throws {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let push = plan(1), weeks = (0..<40).map { push.moved(to: day(1 + Double($0) * 7), id: "push#\($0)") }
        func reached(_ stones: [Skill: Double]) throws -> [Date] {
            let start = try state(stones, history: [])
            let planned = try XPForecast.forecast(state: start, sessions: weeks, horizon: day(300)).sessions
            return try Set(planned.map(\.after.power)).sorted().dropFirst().map { power in
                let found = try XPForecast.dateReaching(power: power, state: start, cycle: [push], cycleDays: 7, calendar: utc, maximumCycles: 40)
                let date = try #require(found)
                #expect(date == planned.first { $0.after.power >= power }?.plannedAt, "Power \(power)")
                return date
            }
        }
        #expect(try reached([.chest: 1_000_000, .triceps: 1_000_000]) != reached([:]))
    }

    @Test("A day already done counts what a stone added to its sessions, and no lamp")
    func doneDays() throws {
        let stream: [ProjectionEntry] = [
            workout("early", at: day(-9)), workout("late", at: day(-3)),
            .grant(.init(id: "whetstone:1:early", occurredAt: day(-3), xpBySkill: [.chest: 10])),
            .grant(.init(id: "whetstone:1:late", occurredAt: day(-2), xpBySkill: [.chest: 20])),
            .grant(.init(id: "whetstone:1:deleted", occurredAt: day(-2), xpBySkill: [.chest: 30])),
            .grant(.init(id: "lamp", occurredAt: day(-2), xpBySkill: [.chest: 40]))
        ]
        let credits = try XPForecast.foldRecordingCredits(
            stream: stream, versions: ScoringVersion.registry, asOf: now, kineticsWallet: .init(balance: 0, remainderUnits: 0),
            creditsFrom: day(-4)).credits
        #expect(credits.map(\.entryID) == ["late", "whetstone:1:late"])
        #expect(credits.map(\.occurredAt) == [day(-3), day(-3)])
        #expect(credits.last?.xpBySkill == [.chest: 20])
    }
}
