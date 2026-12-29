import Foundation
import Testing

@testable import IronroadCore

private let calendar = XPForecastCalendar(timeZone: TimeZone(identifier: "Europe/London")!)
private func date(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }

private func up(_ skill: String, _ from: Int, _ to: Int) -> XPForecastLevelUpPayload { .init(skill: skill, from: from, to: to) }

private func session(_ id: String, day: String, at: String, title: String, xp: Double = 9_738,
                     ups: [XPForecastLevelUpPayload] = [], power: (Int, Int) = (35, 35),
                     estimated: Int = 5) -> XPForecastSessionPayload {
    let levels = ups.reduce(0) { $0 + $1.to - $1.from }
    return .init(planID: id, routineID: "r-\(id)", title: title, plannedAt: date(at), day: day, xp: xp,
                 skills: [.init(skill: "chest", xp: xp)], muscleMemoryXP: 0, powerBefore: power.0, powerAfter: power.1,
                 totalLevelBefore: 495, totalLevelAfter: 495 + levels, levelUps: ups, nextLevels: [],
                 kineticsForged: 2, topSkill: "chest",
                 coverage: .init(exerciseCount: 5, estimatedExerciseCount: estimated, isComplete: estimated == 5, notEstimated: []),
                 assumptions: [], exercises: [], activities: [], scoringContext: nil)
}

private func forecast(asOf: String = "2026-10-05T06:00:00Z", from: String = "2026-10-04T23:00:00Z",
                      sessions: [XPForecastSessionPayload], actualDays: [XPForecastActualDayPayload] = [],
                      nextPower: XPForecastPowerDatePayload? = nil) -> XPForecastPayload {
    let standing = XPForecastStandingPayload(power: 35, totalLevel: 495, skills: [])
    let scenario = XPForecastScenarioPayload(end: standing, xpEarned: 0, xpEarnedBySkill: [], atrophy: 0,
                                             atrophyBySkill: [], kineticsForged: 0)
    return .init(asOf: date(asOf), from: date(from), to: date(from).addingTimeInterval(7 * 86_400),
                 timeZone: "Europe/London", periodStart: standing, now: standing, rest: scenario, plan: scenario,
                 sessions: sessions, actualDays: actualDays, nextPower: nextPower, nextLevellingPlanID: nil,
                 milestone: nil, assumptions: [], kineticsBalance: 0, kineticsRemainderXP: 0)
}

/// The board's sample week: Push A Monday, Pull A Tuesday, Legs A Thursday
/// evening (Power 35 to 36), a run on Saturday.
private let week = [
    session("p1", day: "2026-10-05", at: "2026-10-05T17:00:00Z", title: "Push A",
            ups: [up("chest", 41, 42), up("shoulders", 35, 36), up("triceps", 38, 39)]),
    session("p2", day: "2026-10-06", at: "2026-10-06T17:00:00Z", title: "Pull A",
            ups: [up("back", 44, 45), up("biceps", 31, 32), up("forearms", 30, 31)]),
    session("p3", day: "2026-10-08", at: "2026-10-08T17:00:00Z", title: "Legs A",
            ups: [up("glutes", 37, 38), up("quads", 39, 40), up("calves", 20, 21)], power: (35, 36)),
    session("p4", day: "2026-10-10", at: "2026-10-10T09:00:00Z", title: "5 km easy", ups: [up("endurance", 30, 32)],
            power: (36, 36))
]

@Suite("XP forecast nudges")
struct XPForecastNudgeTests {
    @Test("Sunday evening: the coming week's sessions, levels and the day Power rises")
    func weekAhead() throws {
        let nudge = try #require(XPForecastNudges.weekAhead(week: forecast(sessions: week), calendar: calendar))
        #expect(nudge.kind == .weekAhead)
        #expect(nudge.title == "Your week on the road")
        #expect(nudge.body == "Four sessions as planned: 11 levels, and Power 36 by Thursday.")
        #expect(nudge.sendAt == date("2026-10-04T18:00:00Z"))
        #expect(nudge.push == .init(nudge: .weekAhead, day: "2026-10-05", planID: nil))
    }

    @Test("An empty week sends nothing; a week with no levels names its XP")
    func weekAheadEdges() throws {
        #expect(XPForecastNudges.weekAhead(week: forecast(sessions: []), calendar: calendar) == nil)
        let one = [session("p1", day: "2026-10-05", at: "2026-10-05T17:00:00Z", title: "Push A", xp: 4_200)]
        let nudge = try #require(XPForecastNudges.weekAhead(week: forecast(sessions: one), calendar: calendar))
        #expect(nudge.body == "One session as planned: +4,200 XP.")
    }

    @Test("A training day at 07:30: the session and how many skills are ready to level")
    func trainingDay() throws {
        let nudge = try #require(XPForecastNudges.sessionDay(
            today: forecast(sessions: week), at: date("2026-10-05T06:00:00Z"), calendar: calendar))
        #expect(nudge.kind == .trainingDay)
        #expect(nudge.title == "Push A today")
        #expect(nudge.body == "Three skills are ready to level.")
        #expect(nudge.sendAt == date("2026-10-05T06:30:00Z"))
        #expect(nudge.levelUps.map(\.to) == [42, 36, 39])
        #expect(nudge.push == .init(nudge: .trainingDay, day: "2026-10-05", planID: "p1"))
    }

    @Test("An early session moves the nudge to an hour before it, never before 06:00")
    func earlySession() throws {
        let early = [session("e", day: "2026-10-05", at: "2026-10-05T05:30:00Z", title: "Push A")]
        let nudge = try #require(XPForecastNudges.sessionDay(
            today: forecast(asOf: "2026-10-05T04:00:00Z", sessions: early), at: date("2026-10-05T04:00:00Z"),
            calendar: calendar))
        #expect(nudge.sendAt == date("2026-10-05T05:00:00Z"))
        #expect(nudge.body == "+9,738 XP on the way.")
    }

    @Test("An evening session that raises Power is the big one at 17:00")
    func powerTonight() throws {
        let nudge = try #require(XPForecastNudges.sessionDay(
            today: forecast(asOf: "2026-10-08T06:00:00Z", sessions: week), at: date("2026-10-08T06:00:00Z"),
            calendar: calendar))
        #expect(nudge.kind == .powerDay)
        #expect(nudge.title == "Power 36 is tonight")
        #expect(nudge.body == "Legs A takes you there, with Quads 40 and Glutes 38 on the way.")
        #expect(nudge.sendAt == date("2026-10-08T16:00:00Z"))
        #expect(nudge.leadSkill == .quads)
    }

    @Test("A morning session that raises Power is announced in the morning, as today")
    func powerToday() throws {
        let morning = [session("m", day: "2026-10-08", at: "2026-10-08T09:00:00Z", title: "Legs A",
                               ups: [up("quads", 39, 40)], power: (35, 36))]
        let nudge = try #require(XPForecastNudges.sessionDay(
            today: forecast(asOf: "2026-10-08T05:00:00Z", sessions: morning), at: date("2026-10-08T05:00:00Z"),
            calendar: calendar))
        #expect(nudge.title == "Power 36 is today")
        #expect(nudge.body == "Legs A takes you there, with Quads 40 on the way.")
        #expect(nudge.sendAt == date("2026-10-08T06:30:00Z"))
    }

    @Test("A day already trained, or with nothing left planned, sends nothing")
    func nothingToSay() {
        let done = XPForecastActualDayPayload(day: "2026-10-05", titles: ["Push A"], xp: 9_000, skills: [], levelUps: [],
                                              powerBefore: 35, powerAfter: 35, topSkill: "chest", kineticsForged: 2)
        #expect(XPForecastNudges.sessionDay(today: forecast(sessions: week, actualDays: [done]),
                                            at: date("2026-10-05T06:00:00Z"), calendar: calendar) == nil)
        #expect(XPForecastNudges.sessionDay(today: forecast(sessions: week),
                                            at: date("2026-10-07T06:00:00Z"), calendar: calendar) == nil)
    }

    @Test("A slipped session can still land Power on the same day")
    func slipped() {
        let now = date("2026-10-07T06:00:00Z")
        let thursday = XPForecastPowerDatePayload(power: 36, reachedAt: date("2026-10-08T17:00:00Z"), planID: "p3")
        let with = forecast(asOf: "2026-10-07T06:00:00Z", sessions: week, nextPower: thursday)
        let without = forecast(asOf: "2026-10-07T06:00:00Z", sessions: week,
                               nextPower: .init(power: 36, reachedAt: date("2026-10-10T09:00:00Z"), planID: "p4"))
        let nudge = XPForecastNudges.slipped(
            planID: "p2", title: "Pull A", missedOn: date("2026-10-06T17:00:00Z"), with: with, without: without,
            at: now, calendar: calendar)
        #expect(nudge.kind == .sessionSlipped)
        #expect(nudge.title == "You missed Pull A")
        #expect(nudge.body == "Do it today and Power 36 still lands on Thursday.")
        #expect(nudge.sendAt == date("2026-10-07T07:00:00Z"))
        #expect(nudge.push == .init(nudge: .sessionSlipped, day: "2026-10-07", planID: "p2"))
    }

    @Test("Without a Power change a slipped session names the skills it still levels")
    func slippedLevels() {
        let now = date("2026-10-07T06:00:00Z")
        let moved = session("p2", day: "2026-10-07", at: "2026-10-07T17:00:00Z", title: "Pull A",
                            ups: [up("back", 44, 45), up("biceps", 31, 32)])
        let nudge = XPForecastNudges.slipped(
            planID: "p2", title: "Pull A", missedOn: date("2026-10-06T17:00:00Z"),
            with: forecast(sessions: [moved]), without: forecast(sessions: []), at: now, calendar: calendar)
        #expect(nudge.body == "Do it today and two skills still level.")
        let plain = XPForecastNudges.slipped(
            planID: "p2", title: "Pull A", missedOn: date("2026-10-06T17:00:00Z"),
            with: forecast(sessions: []), without: forecast(sessions: []), at: now, calendar: calendar)
        #expect(plain.body == "Do it today and it still counts this week.")
    }

    @Test("A missed Sunday is told on Monday like any other day, and that its week ended without it")
    func missedSunday() {
        let now = date("2026-10-05T07:00:00Z")
        func told(_ moved: [XPForecastSessionPayload], others: [String] = []) -> XPForecastNudge {
            XPForecastNudges.slipped(planID: "p", title: "Pull A", others: others, missedOn: date("2026-10-04T17:00:00Z"),
                                     with: forecast(sessions: moved), without: forecast(sessions: []), at: now, calendar: calendar)
        }
        let plain = told([])
        #expect(plain.title == "You missed Pull A" && plain.body == "Last week ended without it.")
        #expect(plain.sendAt == now && plain.day == "2026-10-05")
        let levels = session("p", day: "2026-10-05", at: "2026-10-05T17:00:00Z", title: "Pull A", ups: [up("back", 44, 45)])
        #expect(told([levels]).body == "Last week ended without it. Do it today and Back still levels.")
        let two = told([levels], others: ["Push A"])
        #expect(two.title == "You missed Push A and Pull A")
        #expect(two.body == "Last week ended without them. Do Pull A today and Back still levels.")
    }

    @Test("A day with its own session says what yesterday missed")
    func todayTellsYesterday() throws {
        let today = try #require(XPForecastNudges.sessionDay(today: forecast(sessions: week), at: date("2026-10-05T06:00:00Z"), calendar: calendar))
        let told = XPForecastNudges.telling(today, missed: ["Legs A"])
        #expect(told.title == today.title && told.body == today.body + " You missed Legs A yesterday.")
        #expect(XPForecastNudges.telling(today, missed: []) == today)
    }

    @Test("A moved session keeps its time of day, or goes to the evening once that has passed")
    func movedInstant() {
        #expect(XPForecastNudges.movedInstant(of: date("2026-10-06T17:00:00Z"), to: date("2026-10-07T07:00:00Z"),
                                              calendar: calendar) == date("2026-10-07T17:00:00Z"))
        #expect(XPForecastNudges.movedInstant(of: date("2026-10-06T06:00:00Z"), to: date("2026-10-07T07:00:00Z"),
                                              calendar: calendar) == date("2026-10-07T17:00:00Z"))
    }

    @Test("The Watch's Today card: the session, its levels, its XP and the next Power day")
    func watchToday() {
        let thursday = XPForecastPowerDatePayload(power: 36, reachedAt: date("2026-10-08T17:00:00Z"), planID: "p3")
        let model = XPForecastWatchTodayModel(forecast: forecast(sessions: week, nextPower: thursday),
                                              now: date("2026-10-05T06:00:00Z"), calendar: calendar)
        #expect(model.title == "Push A")
        #expect(model.levelUps.map(\.to) == [42, 36, 39])
        #expect(model.xp == "+9,738 XP")
        #expect(model.power == 35)
        #expect(model.nextPower == "36 on Thursday")
        let rest = XPForecastWatchTodayModel(forecast: forecast(sessions: week), now: date("2026-10-07T06:00:00Z"),
                                             calendar: calendar)
        #expect(rest.title == "Rest day")
        #expect(rest.xp == nil)
        #expect(rest.nextPower == nil)
    }

    /// "+0 XP" would read as a session worth nothing.
    @Test("What nothing could be estimated for is never given as 0 XP")
    func nothingEstimated() {
        let morning = date("2026-10-05T06:00:00Z")
        let flow = session("m", day: "2026-10-05", at: "2026-10-05T17:00:00Z", title: "Mobility", xp: 0, estimated: 0)
        let swim = session("s", day: "2026-10-05", at: "2026-10-05T18:00:00Z", title: "Swim", xp: 0, estimated: 0)
        let push = session("p", day: "2026-10-05", at: "2026-10-05T19:00:00Z", title: "Push A", xp: 900, estimated: 1)
        /// The Watch's Today card, the morning's notification and Sunday's.
        func said(_ sessions: [XPForecastSessionPayload]) -> [String?] {
            let read = forecast(sessions: sessions)
            return [XPForecastWatchTodayModel(forecast: read, now: morning, calendar: calendar).xp,
                    XPForecastNudges.sessionDay(today: read, at: morning, calendar: calendar)?.body,
                    XPForecastNudges.weekAhead(week: read, calendar: calendar)?.body]
        }
        #expect(said([flow]) == ["Not estimated", "Its XP isn't estimated.", "One session as planned."])
        #expect(said([flow, swim]) == ["Not estimated", "Their XP isn't estimated.", "Two sessions as planned."])
        #expect(said([flow, push]) == ["+900 XP", "+900 XP on the way.", "Two sessions as planned: +900 XP."])
    }
}
