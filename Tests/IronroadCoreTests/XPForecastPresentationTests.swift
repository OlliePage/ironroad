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

private func scenario(power: Int, total: Int, kinetics: Int64 = 0) -> XPForecastScenarioPayload {
    .init(end: standing(power: power, total: total), xpEarned: 0, xpEarnedBySkill: [], atrophy: 0, atrophyBySkill: [],
          kineticsForged: kinetics)
}

private func session(_ id: String, day: String, at: String, title: String, top: String, xp: Double, levels: Int,
                     power: (Int, Int) = (35, 35), kinetics: Int64 = 2,
                     context: XPForecastScoringContextPayload? = nil) -> XPForecastSessionPayload {
    .init(planID: id, routineID: "r-\(id)", title: title, plannedAt: iso.date(from: at)!, day: day, xp: xp,
          skills: [.init(skill: top, xp: xp * 0.6), .init(skill: "triceps", xp: xp * 0.2)], muscleMemoryXP: 0,
          powerBefore: power.0, powerAfter: power.1, totalLevelBefore: 500, totalLevelAfter: 500 + levels,
          levelUps: [], nextLevels: [.init(skill: top, level: 43, xpRemaining: 1_000, repeats: 2)], kineticsForged: kinetics,
          topSkill: top, coverage: .init(exerciseCount: 5, estimatedExerciseCount: 5, isComplete: true, notEstimated: []),
          assumptions: [], exercises: [], activities: [], scoringContext: context)
}

private func payload(sessions: [XPForecastSessionPayload], actualDays: [XPForecastActualDayPayload] = [],
                     nextPower: XPForecastPowerDatePayload? = nil, nextLevelling: String? = nil,
                     milestone: XPForecastPowerDatePayload? = nil, start: Int = 495, now: Int = 495, end: Int = 506,
                     rest: Int = 495) -> XPForecastPayload {
    .init(asOf: today, from: iso.date(from: "2026-10-04T23:00:00Z")!, to: iso.date(from: "2026-10-11T23:00:00Z")!,
          timeZone: "Europe/London", periodStart: standing(power: 35, total: start), now: standing(power: 35, total: now),
          rest: scenario(power: 35, total: rest), plan: scenario(power: 36, total: end, kinetics: 7),
          sessions: sessions, actualDays: actualDays, nextPower: nextPower, nextLevellingPlanID: nextLevelling,
          milestone: milestone, assumptions: [], kineticsBalance: 3, kineticsRemainderXP: 1_200)
}

@Suite("XP forecast presentation")
struct XPForecastPresentationTests {

    @Test("Week tiles: done days show actuals, past plans are plain past days, today and later can be planned")
    func week() {
        let monday = XPForecastActualDayPayload(day: "2026-10-05", titles: ["Push A"], xp: 10_120,
            skills: [.init(skill: "shoulders", xp: 6_000)], levelUps: [.init(skill: "chest", from: 41, to: 42),
            .init(skill: "shoulders", from: 34, to: 36)], powerBefore: 35, powerAfter: 35, topSkill: "shoulders", kineticsForged: 2)
        let thursday = session("p4", day: "2026-10-08", at: "2026-10-08T17:00:00Z", title: "Legs A", top: "quads",
                               xp: 9_976, levels: 3, power: (35, 36))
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

    @Test("Home: when Power next levels and the next session that levels skills")
    func home() {
        let monday = session("p1", day: "2026-10-12", at: "2026-10-12T17:00:00Z", title: "Push A", top: "shoulders",
                             xp: 9_738, levels: 4)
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
