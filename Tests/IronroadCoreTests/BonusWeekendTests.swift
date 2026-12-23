import Foundation
import Testing
@testable import IronroadCore

@Suite struct BonusWeekendTests {
    /// Every weekend ends at the same moment, midnight UTC, and no player should
    /// have to work out what that is on their own clock.
    @Test("Its end is given in the player's own time", arguments: [
        ("Europe/London", "2027-01-02", "the end of Sunday"),
        ("Europe/London", "2027-07-03", "01:00 on Monday"),
        // The clocks change during these two, on the Sunday.
        ("Europe/London", "2027-03-27", "01:00 on Monday"),
        ("Europe/London", "2027-10-30", "the end of Sunday"),
        ("America/New_York", "2027-01-02", "19:00 on Sunday"),
        ("Asia/Kolkata", "2027-01-02", "05:30 on Monday"),
        ("Pacific/Honolulu", "2027-01-02", "14:00 on Sunday"),
        ("Pacific/Kiritimati", "2027-01-02", "14:00 on Monday")
    ])
    func endInLocalTime(zone: String, saturday: String, expected: String) throws {
        let startsAt = try #require(ISO8601DateFormatter().date(from: saturday + "T00:00:00Z"))
        #expect(BonusWeekendSchedule.calendar.component(.weekday, from: startsAt) == 7)
        #expect(BonusWeekend(startsAt: startsAt).endDescription(in: try #require(TimeZone(identifier: zone))) == expected)
    }

    @Test func sixSharedSurprisesEveryYearAndCrossYearGap() throws {
        var last: Date?
        var unique = Set<[Date]>()
        for year in 2000..<2100 {
            let dates = BonusWeekendSchedule.starts(year: year, seed: 12345, previousLastStart: last)
            #expect(dates.count == 6)
            #expect(dates == BonusWeekendSchedule.starts(year: year, seed: 12345, previousLastStart: last))
            for date in dates {
                if let last { #expect(date.timeIntervalSince(last) >= 28 * 86400) }
                last = date
                #expect(BonusWeekendSchedule.calendar.component(.weekday, from: date) == 7)
                #expect(BonusWeekendSchedule.calendar.component(.year, from: date) == year)
            }
            unique.insert(dates.map { $0.addingTimeInterval(-dates[0].timeIntervalSince1970) })
        }
        #expect(unique.count > 90)
        #expect(BonusWeekend.multiplier == 1.5)
        #expect(BonusWeekend.multiplier <= 2)
    }
    @Test func exactUTCWindowAndNoAdvanceDisclosure() {
        let start = Date(timeIntervalSince1970: 1_800_057_600)
        let weekend = BonusWeekend(startsAt: start)
        #expect(!weekend.contains(start.addingTimeInterval(-1)))
        #expect(weekend.contains(start))
        #expect(weekend.contains(weekend.endsAt.addingTimeInterval(-1)))
        #expect(!weekend.contains(weekend.endsAt))
    }
    @Test func derivedFactorStacksAfterGradingAndReplaysWithoutClock() throws {
        let date = Date(timeIntervalSince1970: 1_800_057_600)
        func result(_ factor: Double) throws -> ProjectionState {
            try Projection.replay(stream: [.derivedAward(.init(id: "cardio", occurredAt: date,
                scoringVersion: ScoringVersion.current.id, xpBySkill: [.endurance: 100], source: "health",
                energyMultiplier: 1.1, trainingMultiplier: factor))], versions: ScoringVersion.registry, evaluateDecayThrough: date)
        }
        let normal = try result(1), bonus = try result(1.5)
        #expect(bonus.xpEvents.first!.xp == normal.xpEvents.first!.xp * 1.5)
        #expect(bonus == (try result(1.5)))
    }
    @Test func liveForecastBoostEndsWhenSessionMovesBeyondWeekend() throws {
        let start = Date(timeIntervalSince1970: 1_800_057_600)
        let weekend = BonusWeekend(startsAt: start)
        let session = XPForecast.PlannedSession(id: "cardio-plan", title: "Run", plannedAt: start.addingTimeInterval(60),
            scoringVersion: ScoringVersion.current.id, exercises: [], bodyMassKilograms: 80,
            activities: [.init(key: "run", title: "Run", baseXPBySkill: [.endurance: 100])], energyMultiplier: 1,
            coverage: .init(exerciseCount: 1, estimatedExerciseCount: 1, notEstimated: []), bonusWeekend: weekend)
        #expect(session.trainingMultiplier == 1.5)
        let after = session.moved(to: weekend.endsAt)
        #expect(after.trainingMultiplier == 1)
        let state = try XPForecast.fold(stream: [], versions: ScoringVersion.registry, asOf: start,
            kineticsWallet: .init(balance: 0, remainderUnits: 0)).state
        let live = try XPForecast.forecast(state: state, sessions: [session], horizon: session.plannedAt)
        let ended = try XPForecast.forecast(state: state, sessions: [after], horizon: after.plannedAt)
        #expect(abs(live.sessions[0].xpBySkill[.endurance]! - ended.sessions[0].xpBySkill[.endurance]! * 1.5) < 1e-8)
    }
    /// A session whose time has passed waits at the end of its day. West of UTC
    /// that is after the weekend's end, which is no reason to lose the boost
    /// while doing it now would still earn it.
    @Test func aWaitingSessionKeepsTheBoostUntilTheWeekendEnds() {
        let weekend = BonusWeekend(startsAt: Date(timeIntervalSince1970: 1_800_057_600))
        func boost(at time: Date) -> Double {
            XPForecast.PlannedSession(id: "late", title: "Run", plannedAt: weekend.endsAt.addingTimeInterval(3 * 3_600 - 1),
                scoringVersion: ScoringVersion.current.id, exercises: [], bodyMassKilograms: 80, energyMultiplier: 1,
                coverage: .init(exerciseCount: 1, estimatedExerciseCount: 1, notEstimated: []), bonusWeekend: weekend,
                startsAt: time).trainingMultiplier
        }
        #expect(boost(at: weekend.endsAt.addingTimeInterval(-60)) == 1.5)
        #expect(boost(at: weekend.endsAt) == 1)
    }
    @Test func pendingEnergyForecastKeepsOriginalBoostAndLampGrantsStayNeutral() throws {
        let date = Date(timeIntervalSince1970: 1_800_057_600)
        let stream: [ProjectionEntry] = [.derivedAward(.init(id: "activity", occurredAt: date,
            scoringVersion: ScoringVersion.current.id, xpBySkill: [.endurance: 100], source: "activity",
            energyMultiplier: nil, trainingMultiplier: 1.5)),
            .grant(.init(id: "lamp", occurredAt: date, xpBySkill: [.chest: 100]))]
        let folded = try XPForecast.fold(stream: stream, versions: ScoringVersion.registry, asOf: date,
            kineticsWallet: .init(balance: 0, remainderUnits: 0), pendingEnergyMultiplier: 1)
        let totals = try folded.state.accumulator.totals(evaluateDecayThrough: date)
        #expect(abs(totals[.endurance]!.earned - 100 * ScoringVersion.current.levelMultiplier(forLevel: 1) * 1.5) < 1e-8)
        #expect(totals[.chest]!.granted == 100)
    }

    @Test func muscleMemoryAlsoStacksBeforeEnergy() throws {
        let date = Date(timeIntervalSince1970: 1_800_057_600)
        let setup = DerivedAwardEntry(id: "peak", occurredAt: date.addingTimeInterval(-200 * 86400),
            scoringVersion: 1, xpBySkill: [.prayer: Double(LevelCurve.xp(forLevel: 20))], source: "health")
        func result(_ factor: Double) throws -> ProjectionState {
            try Projection.replay(stream: [.derivedAward(setup), .derivedAward(.init(id: "return", occurredAt: date,
                scoringVersion: 1, xpBySkill: [.prayer: 100], source: "health", energyMultiplier: 0.75,
                trainingMultiplier: factor))], versions: ScoringVersion.registry, evaluateDecayThrough: date)
        }
        let normal = try result(1), bonus = try result(1.5)
        let originalBonus = try #require(normal.muscleMemoryEvents.first { $0.workoutID == "return" })
        let boostedBonus = try #require(bonus.muscleMemoryEvents.first { $0.workoutID == "return" })
        #expect(originalBonus.xpBonus > 0)
        #expect(abs(boostedBonus.xpBonus - originalBonus.xpBonus * 1.5) < 1e-8)
        let earned = try #require(normal.xpEvents.first { $0.workoutID == "return" })
        let boostedEarned = try #require(bonus.xpEvents.first { $0.workoutID == "return" })
        #expect(abs(boostedEarned.xp - earned.xp * 1.5) < 1e-8)
    }

}
