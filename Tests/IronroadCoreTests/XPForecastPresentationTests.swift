import Foundation
import Testing

@testable import IronroadCore

private let calendar = XPForecastCalendar(timeZone: TimeZone(identifier: "Europe/London")!)
private enum iso {
    static func date(from text: String) -> Date? { ISO8601DateFormatter().date(from: text) }
}
// Wednesday 7 October 2026, 09:00 London.
private let today = iso.date(from: "2026-10-07T08:00:00Z")!

private func standing(power: Int, total: Int) -> XPForecastStandingPayload {
    .init(power: power, totalLevel: total, skills: [])
}

private func scenario(power: Int, total: Int, xp: Double = 0, kinetics: Int64 = 0) -> XPForecastScenarioPayload {
    .init(end: standing(power: power, total: total), xpEarned: xp, xpEarnedBySkill: [], atrophy: 0, atrophyBySkill: [],
          kineticsForged: kinetics)
}

private func session(_ id: String, day: String, at: String, title: String, top: String, xp: Double, levels: Int,
                     power: (Int, Int) = (35, 35), kinetics: Int64 = 2, estimated: Int = 5,
                     context: XPForecastScoringContextPayload? = nil) -> XPForecastSessionPayload {
    .init(planID: id, routineID: "r-\(id)", title: title, plannedAt: iso.date(from: at)!, day: day, xp: xp,
          skills: [.init(skill: top, xp: xp * 0.6), .init(skill: "triceps", xp: xp * 0.2)], muscleMemoryXP: 0,
          powerBefore: power.0, powerAfter: power.1, totalLevelBefore: 500, totalLevelAfter: 500 + levels,
          levelUps: [], nextLevels: [.init(skill: top, level: 43, xpRemaining: 1_000, repeats: 2)], kineticsForged: kinetics,
          topSkill: top, coverage: .init(exerciseCount: 5, estimatedExerciseCount: estimated, isComplete: estimated == 5, notEstimated: []),
          assumptions: [], exercises: [], activities: [], scoringContext: context)
}

private func payload(sessions: [XPForecastSessionPayload], actualDays: [XPForecastActualDayPayload] = [],
                     nextPower: XPForecastPowerDatePayload? = nil, nextLevelling: String? = nil,
                     milestone: XPForecastPowerDatePayload? = nil, start: Int = 495, now: Int = 495, end: Int = 506,
                     rest: Int = 495, monday: String = "2026-10-04T23:00:00Z", startPower: Int = 35,
                     planXP: Double = 0, ended: [XPForecastEndedPlanPayload]? = nil) -> XPForecastPayload {
    .init(asOf: today, from: iso.date(from: monday)!, to: iso.date(from: monday)!.addingTimeInterval(7 * 86_400),
          timeZone: "Europe/London", periodStart: standing(power: startPower, total: start), now: standing(power: 35, total: now),
          rest: scenario(power: 35, total: rest), plan: scenario(power: 36, total: end, xp: planXP, kinetics: 7),
          sessions: sessions, actualDays: actualDays, endedPlans: ended, nextPower: nextPower, nextLevellingPlanID: nextLevelling,
          milestone: milestone, assumptions: [], kineticsBalance: 3, kineticsRemainderXP: 1_200)
}

@Suite("XP forecast presentation")
struct XPForecastPresentationTests {

    private func ended(_ title: String, _ day: String, done: Bool) -> XPForecastEndedPlanPayload {
        .init(planID: "\(title)-\(day)", title: title, day: day, isDone: done)
    }

    @Test("A planned day that was not trained is marked missed, and a done day keeps what it missed beside it")
    func missedDays() {
        let monday = XPForecastActualDayPayload(day: "2026-10-05", titles: ["Push A"], xp: 10_120, skills: [], levelUps: [],
                                                powerBefore: 35, powerAfter: 35, topSkill: "chest", kineticsForged: 2)
        let read = payload(sessions: [], actualDays: [monday], ended: [
            ended("Push A", "2026-10-05", done: true), ended("5 km run", "2026-10-05", done: false), ended("Pull A", "2026-10-06", done: false)])
        let week = XPForecastWeekModel(payload: read, weekOffset: 0, today: today, calendar: calendar)
        #expect(week.tiles.map(\.state) == [.done, .missed, .free, .free, .free, .free, .free])
        #expect(week.tiles.map(\.missed) == [["5 km run"], ["Pull A"], [], [], [], [], []])
        #expect(week.tiles[1].icon == .missed && !week.tiles[1].canPlan)
        #expect(week.kept == nil, "The week still runs")
        let month = XPForecastMonthModel(payload: read, monthOffset: 0, today: today, calendar: calendar).cells.filter(\.inMonth)
        #expect(month[5].state == .missed && month[5].missed == ["Pull A"])
        #expect(month[4].state == .done && month[4].missed == ["5 km run"])
    }

    @Test("A week that has ended says how much of its plan was done, and one with no plan says nothing")
    func keptOfAnEndedWeek() {
        func kept(_ plans: [XPForecastEndedPlanPayload]?) -> XPForecastWeekModel.Kept? {
            XPForecastWeekModel(payload: payload(sessions: [], monday: "2026-09-27T23:00:00Z", ended: plans),
                                weekOffset: -1, today: today, calendar: calendar).kept
        }
        let five = (28...30).map { ended("Push A", "2026-09-\($0)", done: true) } + (1...2).map { ended("Legs A", "2026-10-0\($0)", done: false) }
        #expect(kept(five)?.words == "3 of 5 sessions" && kept(five)?.isShort == true)
        #expect(kept([five[0]])?.words == "1 of 1 session" && kept([five[0]])?.isShort == false)
        #expect(kept([five[4]])?.words == "0 of 1 session")
        #expect(kept(nil) == nil)
    }

    @Test("Week tiles: done days show actuals, a day with no plan is a plain past day, today and later can be planned")
    func week() {
        let monday = XPForecastActualDayPayload(day: "2026-10-05", titles: ["Push A"], xp: 10_120,
            skills: [.init(skill: "shoulders", xp: 6_000)], levelUps: [.init(skill: "chest", from: 41, to: 42),
            .init(skill: "shoulders", from: 34, to: 36)], powerBefore: 35, powerAfter: 35, topSkill: "shoulders", kineticsForged: 2)
        let thursday = session("p4", day: "2026-10-08", at: "2026-10-08T17:00:00Z", title: "Legs A", top: "quads",
                               xp: 9_976, levels: 3, power: (35, 36), kinetics: 7)
        let model = XPForecastWeekModel(payload: payload(sessions: [thursday], actualDays: [monday], now: 498),
                                        weekOffset: 0, today: today, calendar: calendar)
        #expect(model.label == "This week · 5–11 Oct")
        #expect(model.tiles.map(\.state) == [.done, .past, .free, .planned, .free, .free, .free])
        #expect(model.tiles.map(\.weekday) == ["MON", "TUE", "WED", "THU", "FRI", "SAT", "SUN"])
        #expect(model.tiles[0].levels == 3)
        #expect(model.tiles[0].topSkill == .shoulders)
        #expect(model.tiles[0].kinetics == 2)
        #expect(model.tiles[2].isToday && model.tiles[2].canPlan)
        #expect(!model.tiles[1].canPlan)
        #expect(model.tiles[3].raisesPower)
        #expect(model.tiles[3].topSkill == .quads)
        #expect(model.levels == "3 › 11")
        #expect(model.kinetics == "2 › 9")
        #expect(model.totalLevel == "495 › 506")
        #expect(model.againstRest == "+11 levels")
        #expect(model.hasPlan)
    }

    @Test("A week ahead shows totals without a so-far figure")
    func nextWeek() {
        let model = XPForecastWeekModel(payload: payload(sessions: []), weekOffset: 1, today: today, calendar: calendar)
        #expect(model.label == "Next week · 12–18 Oct")
        #expect(model.levels == "+11")
        #expect(!model.hasPlan)
        #expect(model.tiles.allSatisfy { $0.state == .free })
    }

    @Test("A week not read yet has its name and its days, with nothing to plan on them and no figures")
    func unreadWeek() {
        let model = XPForecastWeekModel(payload: nil, weekOffset: 1, today: today, calendar: calendar)
        #expect(model.label == "Next week · 12–18 Oct")
        #expect(model.tiles.map(\.day.day) == Array(12...18))
        #expect(model.tiles.allSatisfy { $0.state == .past && $0.icon == .blank && !$0.canPlan })
        #expect([model.totalLevel, model.levels, model.kinetics, model.againstRest] == ["", "", "", ""])
        #expect(!model.hasPlan)
    }

    /// The plan runs from now, so by the end of a later week it has also done
    /// this week's sessions: here seven Kinetics, three of them next week's.
    @Test("A week ahead counts its own sessions, not the ones before it")
    func aWeekAheadCountsItsOwnSessions() {
        let wednesday = session("n1", day: "2026-10-14", at: "2026-10-14T17:00:00Z", title: "Pull A", top: "back",
                                xp: 5_000, levels: 1, kinetics: 3)
        let ahead = payload(sessions: [wednesday], monday: "2026-10-11T23:00:00Z", startPower: 34, planXP: 14_976)
        #expect(XPForecastWeekModel(payload: ahead, weekOffset: 1, today: today, calendar: calendar).kinetics == "+3")
        #expect(ahead.plannedXP == 5_000 && ahead.plannedKinetics == 3 && ahead.powerBeforePlan == 34)
        // Beside a rest from today, the whole plan counts.
        #expect(ahead.planXP == 14_976)
    }

    @Test("Saving a plan for next week reveals next week")
    func theRevealShowsTheWeekThatWasPlanned() {
        let wednesday = session("n1", day: "2026-10-14", at: "2026-10-14T17:00:00Z", title: "Pull A", top: "back", xp: 5_000, levels: 1)
        let model = XPForecastWeekModel(payload: payload(sessions: [wednesday], monday: "2026-10-11T23:00:00Z"), calendar: calendar)
        #expect(model.label == "Next week · 12–18 Oct")
        #expect(model.tiles.map(\.sessions.count) == [0, 0, 1, 0, 0, 0, 0])
        #expect(XPForecastWeekModel(payload: payload(sessions: []), calendar: calendar).label == "This week · 5–11 Oct")
    }

    @Test("Sessions nothing could be estimated for have no figure: zero would read as worth nothing")
    func aWeekNothingCouldBeEstimatedFor() {
        let flow = session("m1", day: "2026-10-08", at: "2026-10-08T17:00:00Z", title: "Mobility", top: "chest", xp: 0, levels: 0,
                           kinetics: 0, estimated: 0)
        let push = session("p1", day: "2026-10-09", at: "2026-10-09T17:00:00Z", title: "Push A", top: "chest", xp: 900, levels: 0)
        #expect(payload(sessions: [flow]).plannedXP == nil)
        #expect(payload(sessions: [flow, push], planXP: 900).plannedXP == 900)
        // Nothing planned really is worth nothing.
        #expect(payload(sessions: []).plannedXP == 0)
        // The plan beside a rest runs from today, so it may hold sessions that
        // are not in this week.
        #expect(payload(sessions: [flow]).planXP == nil)
        #expect(payload(sessions: [flow], planXP: 9_976).planXP == 9_976)
    }

    @Test("The picker's week forges what the ticked sessions would, or says nothing when the server is too old to tell",
          arguments: [(0.0, 1_200.0 as Double?, 2 as Int64?), (2_799, 1_200, 2), (2_800, 1_200, 3), (6_800, 1_200, 4), (0, nil, 2), (6_800, nil, nil),
                      (-1_200, 1_200, 2), (-1_201, 1_200, 1), (-5_200, 1_200, 1), (-5_201, 1_200, 0), (-90_000, 1_200, 0), (-1, nil, nil)])
    func pickerKinetics(added: Double, remainder: Double?, expected: Int64?) {
        let library = XPForecastRoutineLibraryPayload(fetchedAt: nil, problem: nil, folders: [], weekXP: 9_200, weekKinetics: 2,
                                                      weekKineticsRemainderXP: remainder)
        #expect(library.weekKinetics(adding: added) == expected)
    }

    @Test("This week's plan starts from now")
    func thisWeeksPlan() {
        let push = session("p1", day: "2026-10-09", at: "2026-10-09T17:00:00Z", title: "Push A", top: "chest", xp: 900, levels: 0, kinetics: 7)
        let monday = XPForecastActualDayPayload(day: "2026-10-05", titles: ["Push A"], xp: 10_120, skills: [], levelUps: [],
                                                powerBefore: 34, powerAfter: 35, topSkill: "chest", kineticsForged: 2)
        let week = payload(sessions: [push], actualDays: [monday], startPower: 34, planXP: 900)
        #expect(week.powerBeforePlan == 35 && week.plannedXP == 900 && week.plannedKinetics == 7 && week.kineticsByEnd == 9)
        #expect(!week.isOver)
    }

    @Test("Home: when Power next levels and the next session that levels skills")
    func home() {
        let monday = session("p1", day: "2026-10-12", at: "2026-10-12T17:00:00Z", title: "Push A", top: "shoulders",
                             xp: 9_738, levels: 4, kinetics: 7)
        let saturday = iso.date(from: "2026-10-10T17:00:00Z")!
        let model = XPForecastHomeModel(
            payload: payload(sessions: [monday], nextPower: .init(power: 36, reachedAt: saturday, planID: "p4"), nextLevelling: "p1"),
            today: today, calendar: calendar)
        #expect(model.nextPower == "36 on Saturday")
        #expect(model.nextSessionWhen == "Next · Monday")
        #expect(model.nextSessionTitle == "Push A")
        #expect(model.nextSessionLevels == "+4 levels")
        #expect(model.summaryLevels == "+11 levels")
        #expect(model.summaryKinetics == "+7")
        #expect(model.summaryTotal == "495 › 506")
    }

    @Test("Only an empty day draws a plus: with no top skill a done day is ticked and a planned one left plain")
    func tileIcons() {
        func done(_ day: String) -> XPForecastActualDayPayload {
            .init(day: day, titles: ["My Own Flow"], xp: 0, skills: [], levelUps: [], powerBefore: 35, powerAfter: 35, topSkill: nil)
        }
        let thursday = session("p4", day: "2026-10-08", at: "2026-10-08T17:00:00Z", title: "Legs A", top: "quads", xp: 900, levels: 3)
        let friday = session("p5", day: "2026-10-09", at: "2026-10-09T17:00:00Z", title: "Mobility", top: "chest", xp: 0, levels: 0)
        let model = XPForecastWeekModel(
            payload: payload(sessions: [thursday, friday], actualDays: [done("2026-10-05"), done("2026-10-07")]),
            weekOffset: 0, today: today, calendar: calendar)
        // Monday and today are done, Tuesday passed with nothing on it, and
        // Friday's session has no estimate yet.
        #expect(model.tiles.map(\.icon) == [.done, .blank, .done, .skill(.quads), .blank, .add, .add])
    }

    // A swim today, and this evening's session. Endurance leads the swim and
    // quads the session, but together they gain most in triceps.
    private let swim = XPForecastActualDayPayload(
        day: "2026-10-07", titles: ["Swimming"], xp: 1_900,
        skills: [.init(skill: "endurance", xp: 1_000), .init(skill: "triceps", xp: 900)],
        levelUps: [.init(skill: "endurance", from: 20, to: 22)], powerBefore: 35, powerAfter: 35, topSkill: "endurance",
        kineticsForged: 1)
    private let legs = session("p3", day: "2026-10-07", at: "2026-10-07T17:00:00Z", title: "Legs A", top: "quads", xp: 1_000,
                               levels: 3, power: (35, 36))

    /// Wednesday 7 October on the strip and in the month.
    private func wednesday(_ answer: XPForecastPayload, seenOn date: Date = today) throws
        -> (tile: XPForecastWeekModel.Tile, cell: XPForecastMonthModel.Cell) {
        let week = XPForecastWeekModel(payload: answer, weekOffset: 0, today: date, calendar: calendar)
        let month = XPForecastMonthModel(payload: answer, monthOffset: 0, today: date, calendar: calendar)
        return (week.tiles[2], try #require(month.cells.first { $0.inMonth && $0.day.day == 7 }))
    }

    @Test("A day with something earned and a session still ahead is not done, and its figures cover both")
    func mixedDay() throws {
        let (tile, cell) = try wednesday(payload(sessions: [legs], actualDays: [swim]))
        #expect(tile.state == .planned)
        #expect(tile.actual == swim)
        #expect(tile.sessions == [legs])
        #expect(tile.icon == .skill(.triceps))
        #expect(tile.levels == 5)
        #expect(tile.raisesPower)
        #expect(tile.xp == 2_900)
        #expect(tile.kinetics == 3)
        #expect(cell.state == .planned)
        #expect(cell.topSkill == .triceps)
        #expect(cell.levels == 5)
        #expect(cell.raisesPower)
    }

    @Test("Power rises on a day with both when what was earned raised it")
    func mixedDayPowerAlreadyRaised() throws {
        let raised = XPForecastActualDayPayload(day: "2026-10-07", titles: ["Swimming"], xp: 1_900, skills: [], levelUps: [],
                                                powerBefore: 34, powerAfter: 35, topSkill: nil)
        let steady = session("p3", day: "2026-10-07", at: "2026-10-07T17:00:00Z", title: "Legs A", top: "quads", xp: 1_000, levels: 3)
        let (tile, cell) = try wednesday(payload(sessions: [steady], actualDays: [raised]))
        #expect(tile.raisesPower)
        #expect(cell.raisesPower)
    }

    @Test("The tick is for done days: with a session still ahead and no top skill, today keeps a planned day's icon")
    func mixedDayIsNotTicked() throws {
        let unpaid = XPForecastActualDayPayload(day: "2026-10-07", titles: ["My Own Flow"], xp: 0, skills: [], levelUps: [],
                                                powerBefore: 35, powerAfter: 35, topSkill: nil)
        let unweighed = session("p3", day: "2026-10-07", at: "2026-10-07T17:00:00Z", title: "Mobility", top: "chest", xp: 0, levels: 0)
        let planned = try wednesday(payload(sessions: [unweighed])).tile
        let both = try wednesday(payload(sessions: [unweighed], actualDays: [unpaid])).tile
        #expect(both.icon == planned.icon)
    }

    @Test("A day with only what was earned, or only sessions ahead, reads from that alone")
    func unmixedDays() throws {
        let earned = try wednesday(payload(sessions: [], actualDays: [swim]))
        #expect(earned.tile.state == .done && earned.cell.state == .done)
        #expect(earned.tile.icon == .skill(.endurance) && earned.cell.topSkill == .endurance)
        #expect(earned.tile.levels == 2 && earned.cell.levels == 2)
        #expect(!earned.tile.raisesPower && !earned.cell.raisesPower)
        #expect(earned.tile.xp == 1_900 && earned.tile.kinetics == 1)

        let push = session("p4", day: "2026-10-07", at: "2026-10-07T18:00:00Z", title: "Push A", top: "chest", xp: 2_000, levels: 4)
        let planned = try wednesday(payload(sessions: [legs, push]))
        #expect(planned.tile.state == .planned && planned.cell.state == .planned)
        // The strip draws the day's top skill, the month its first session's.
        #expect(planned.tile.icon == .skill(.chest) && planned.cell.topSkill == .quads)
        #expect(planned.tile.levels == 7 && planned.cell.levels == 7)
        #expect(planned.tile.raisesPower && planned.cell.raisesPower)
        #expect(planned.tile.xp == 3_000 && planned.tile.kinetics == 4)
    }

    @Test("Once midnight has passed, a day that had both is done and shows only what was earned")
    func passedMixedDay() throws {
        // The answer read on Wednesday is on show until Thursday's is in.
        let (tile, cell) = try wednesday(payload(sessions: [legs], actualDays: [swim]),
                                         seenOn: iso.date(from: "2026-10-07T23:30:00Z")!)
        #expect(tile.state == .done && cell.state == .done)
        #expect(tile.sessions.isEmpty && cell.sessions.isEmpty)
        #expect(tile.icon == .skill(.endurance) && cell.topSkill == .endurance)
        #expect(tile.levels == 2 && cell.levels == 2)
        #expect(!tile.raisesPower && !cell.raisesPower)
        #expect(tile.xp == 1_900 && tile.kinetics == 1)
    }

    @Test("The folded row keeps its figures when only done days are left in the week")
    func foldedRowWithOnlyDoneDays() {
        let monday = XPForecastActualDayPayload(day: "2026-10-05", titles: ["Push A"], xp: 900, skills: [], levelUps: [],
                                                powerBefore: 35, powerAfter: 35, topSkill: nil)
        let trained = XPForecastHomeModel(payload: payload(sessions: [], actualDays: [monday]), today: today, calendar: calendar)
        #expect(trained.hasPlan)
        let empty = XPForecastHomeModel(payload: payload(sessions: []), today: today, calendar: calendar)
        #expect(!empty.hasPlan)
    }

    @Test("Power progress fills exactly as Power ticks over")
    func powerProgress() {
        func standing(all level: Int, chest: Int? = nil) -> XPForecastStandingPayload {
            .init(power: 0, totalLevel: 0, skills: Skill.allCases.map {
                .init(skill: $0.rawValue, level: $0 == .chest ? (chest ?? level) : level, xp: 0, xpToNextLevel: nil, progress: 0)
            })
        }
        // Every skill at 35: exactly Power 35, half way through.
        #expect(abs(XPForecastPower.progress(standing(all: 35)) - 0.5) < 1e-9)
        // Chest (weight 8 of 80) one level up: a tenth further.
        #expect(abs(XPForecastPower.progress(standing(all: 35, chest: 36)) - 0.6) < 1e-9)
    }

    @Test("The what-if editor opens under every version this app knows, and otherwise asks for an update")
    func whatIfNeedsAVersionTheAppKnows() throws {
        func planned(under version: Int?) -> XPForecastSessionPayload {
            session("p1", day: "2026-10-12", at: "2026-10-12T17:00:00Z", title: "Push A", top: "chest", xp: 9_738, levels: 4,
                    context: version.map { id in
                        .init(session: .init(
                            id: "p1", title: "Push A", plannedAt: today, scoringVersion: id,
                            exercises: [.init(id: "bench", sets: [.init(weightKilograms: 80, repetitions: 8, kind: .normal)],
                                              attribution: [.init(skill: .chest, share: 1)])],
                            bodyMassKilograms: 80, energyMultiplier: 1,
                            coverage: .init(exerciseCount: 1, estimatedExerciseCount: 1, notEstimated: [])
                        ), totalsBefore: [:], rollingBests: [:])
                    })
        }
        for id in ScoringVersion.registry.keys {
            let known = planned(under: id)
            #expect(known.whatIfContext == known.scoringContext)
            #expect(try #require(known.whatIfContext).creditedXP().total > 0)
            #expect(known.whatIfEmptyMessage == "This exercise has no sets that can be estimated.")
        }
        // The server is ahead of this app: scoring it here fails, so the editor
        // has nothing to show and says what would help.
        let unknown = planned(under: 9_999)
        #expect(throws: Projection.Error.unsupportedScoringVersion(9_999)) { try unknown.scoringContext?.creditedXP() }
        #expect(unknown.whatIfContext == nil)
        #expect(unknown.whatIfEmptyMessage == "Update the app to try changes here.")
        // Nothing to edit at all is still the older message.
        #expect(planned(under: nil).whatIfContext == nil)
        #expect(planned(under: nil).whatIfEmptyMessage == "This exercise has no sets that can be estimated.")
    }

    @Test("Relative day words")
    func when() {
        #expect(XPForecastText.when(today, today: today, calendar: calendar) == "today")
        #expect(XPForecastText.when(iso.date(from: "2026-10-08T17:00:00Z")!, today: today, calendar: calendar) == "tomorrow")
        #expect(XPForecastText.when(iso.date(from: "2026-10-10T17:00:00Z")!, today: today, calendar: calendar) == "on Saturday")
        #expect(XPForecastText.when(iso.date(from: "2026-10-12T17:00:00Z")!, today: today, calendar: calendar) == "next Monday")
        #expect(XPForecastText.when(iso.date(from: "2026-11-03T17:00:00Z")!, today: today, calendar: calendar) == "on 3 Nov")
        #expect(XPForecastText.dayName(iso.date(from: "2026-10-19T17:00:00Z")!, today: today, calendar: calendar) == "Mon 19 Oct")
        #expect(XPForecastText.dayName(today, today: today, calendar: calendar) == "Today")
    }

    @Test("Numbers, sets and the next level read as the design shows them")
    func text() {
        #expect(XPForecastText.estimate(9_738.4) == "≈ 9,738")
        #expect(XPForecastText.earned(9_214) == "+9,214")
        #expect(XPForecastText.nextLevel(.init(skill: "chest", level: 43, xpRemaining: 900, repeats: 2)) == "43 in 2 workouts")
        #expect(XPForecastText.nextLevel(.init(skill: "chest", level: 37, xpRemaining: 90, repeats: 1)) == "37 in 1 workout")
        #expect(XPForecastText.nextLevel(.init(skill: "chest", level: 37, xpRemaining: 90, repeats: nil)) == nil)
        #expect(XPForecastText.levels(1) == "+1 level")
        #expect(XPForecastText.rest(150) == "Rest 2:30")
        #expect(XPForecastText.set(.init(index: 0, kind: "warmup", weightKilograms: 60, repetitions: 8, repRangeStart: nil,
                                         repRangeEnd: nil, distanceMetres: nil, durationSeconds: nil)) == "W 60×8")
        #expect(XPForecastText.set(.init(index: 1, kind: "normal", weightKilograms: 90, repetitions: 8, repRangeStart: 8,
                                         repRangeEnd: 10, distanceMetres: nil, durationSeconds: nil)) == "90×8–10")
        #expect(XPForecastText.set(.init(index: 1, kind: "normal", weightKilograms: nil, repetitions: 12, repRangeStart: nil,
                                         repRangeEnd: nil, distanceMetres: nil, durationSeconds: nil)) == "×12")
        #expect(XPForecastText.set(.init(index: 1, kind: "normal", weightKilograms: 82.5, repetitions: 6, repRangeStart: nil,
                                         repRangeEnd: nil, distanceMetres: nil, durationSeconds: nil)) == "82.5×6")
        let sets = (0..<4).map { XPForecastPlannedSetPayload(exerciseIndex: 0, setIndex: $0, weightKilograms: 80, repetitions: 8,
                                                             kind: "normal", xp: 700, isScored: true, message: nil) }
        #expect(XPForecastText.summary(sets) == "4 × 8 · 80 kg")
        #expect(XPForecastText.milestone(.init(power: 40, reachedAt: iso.date(from: "2026-12-02T17:00:00Z")!, planID: nil),
                                         calendar: calendar) == "≈ Power 40 · Dec")
    }

    @Test("Warm-ups are not counted as sets, unless there is nothing else")
    func setCount() {
        func sets(_ kinds: String?...) -> [XPForecastRoutineSetPayload] {
            kinds.enumerated().map { index, kind in
                .init(index: index, kind: kind, weightKilograms: 60, repetitions: 8, repRangeStart: nil, repRangeEnd: nil,
                      distanceMetres: nil, durationSeconds: nil)
            }
        }
        #expect(XPForecastText.setCount(sets("warmup", "warmup", "normal", "dropset", nil)) == 3)
        #expect(XPForecastText.setCount(sets("warmup", "warmup")) == 2)
    }

    @Test("The month grid starts on a Monday, greys neighbouring days and marks free days")
    func month() {
        let saturday = session("p6", day: "2026-10-10", at: "2026-10-10T09:00:00Z", title: "5 km run", top: "endurance",
                               xp: 1_200, levels: 1)
        let model = XPForecastMonthModel(payload: payload(sessions: [saturday]), monthOffset: 0, today: today, calendar: calendar)
        #expect(model.label == "This month · October 2026")
        #expect(model.cells.count % 7 == 0)
        #expect(model.cells.first?.day.day == 28)
        #expect(model.cells.first?.inMonth == false)
        #expect(model.cells.last?.day.day == 1)
        let october = model.cells.filter(\.inMonth)
        #expect(october.count == 31)
        #expect(october[9].state == .planned)
        #expect(october[9].levels == 1)
        #expect(october[5].state == .past)
        #expect(october[8].isFree)
        #expect(model.showsEndFigures)
        #expect(model.endPower == 36)
        let far = XPForecastMonthModel(payload: payload(sessions: []), monthOffset: 5, today: today, calendar: calendar)
        #expect(!far.showsEndFigures)
    }

    @Test("A month not read yet has its name and its days, none of them free, and no end figures")
    func unreadMonth() {
        let model = XPForecastMonthModel(payload: nil, monthOffset: 1, today: today, calendar: calendar)
        #expect(model.label == "November 2026")
        #expect(model.cells.filter(\.inMonth).count == 30)
        #expect(model.cells.allSatisfy { $0.state == .past && !$0.isFree })
        #expect(!model.showsEndFigures && model.milestone == nil)
    }
}

@Suite("XP forecast past sessions copy")
struct XPForecastPastSessionCopyTests {
    private func session(_ source: XPForecastPastSessionSource, exercises: Int? = nil, seconds: Double? = nil,
                         metres: Double? = nil) -> XPForecastPastSessionPayload {
        .init(id: "x", source: source, title: "Swimming", occurredAt: iso.date(from: "2026-10-03T08:30:00Z")!,
              exerciseCount: exercises, activeSeconds: seconds, distanceMetres: metres, estimate: nil)
    }

    @Test("A past session's line says when it was done and a short measure")
    func meta() {
        #expect(XPForecastText.pastSessionMeta(session(.workout, exercises: 5), calendar: calendar) == "Sat 3 Oct · 5 exercises")
        #expect(XPForecastText.pastSessionMeta(session(.workout, exercises: 1), calendar: calendar) == "Sat 3 Oct · 1 exercise")
        #expect(XPForecastText.pastSessionMeta(session(.activity, seconds: 2_100, metres: 1_500), calendar: calendar)
                == "Sat 3 Oct · 1.5 km · 35 min")
        #expect(XPForecastText.pastSessionMeta(session(.activity, seconds: 3_900, metres: 800), calendar: calendar)
                == "Sat 3 Oct · 800 m · 1 h 5 min")
        #expect(XPForecastText.pastSessionMeta(session(.activity, seconds: 1_800), calendar: calendar) == "Sat 3 Oct · 30 min")
        #expect(XPForecastText.pastSessionMeta(session(.activity, seconds: 1_800, metres: 5_000), calendar: calendar)
                == "Sat 3 Oct · 5 km · 30 min")
    }

    @Test("A plan that repeats a past session names the day it was done")
    func repeats() {
        #expect(XPForecastText.repeatsSession(from: iso.date(from: "2026-10-03T08:30:00Z")!, calendar: calendar)
                == "Repeats your session from Sat 3 Oct.")
    }
}
