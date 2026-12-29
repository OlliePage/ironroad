import Foundation
import Testing
@testable import IronroadCore

private let now = Date(timeIntervalSince1970: 1_800_000_000)
private func day(_ days: Double) -> Date { now.addingTimeInterval(days * 86_400) }
private let current = ScoringVersion.current

private let bench = LiftingXP.Exercise(
    id: "bench", sets: Array(repeating: .init(weightKilograms: 80, repetitions: 8, kind: .normal), count: 4),
    attribution: [.init(skill: .chest, share: 1), .init(skill: .triceps, share: 0.33)])

private func workout(_ id: String, at date: Date = now, energy: Double? = 1, weekend: Double = 1, comeback: Double = 1,
                     frozen: FrozenWorkoutRecord? = nil) -> ProjectionEntry {
    .workout(WorkoutEntry(id: id, occurredAt: date, scoringVersion: current.id, exercises: [bench], energyMultiplier: energy,
                          bodyMassKilograms: 80, deleted: false, frozen: frozen, trainingMultiplier: weekend, comebackMultiplier: comeback))
}

private func activity(_ id: String, at date: Date = now, xp: [Skill: Double] = [.endurance: 100], energy: Double? = 1,
                      weekend: Double = 1, comeback: Double = 1) -> ProjectionEntry {
    .derivedAward(DerivedAwardEntry(id: id, occurredAt: date, scoringVersion: current.id, xpBySkill: xp, source: "activity",
                                    energyMultiplier: energy, trainingMultiplier: weekend, comebackMultiplier: comeback))
}

private func replay(_ stream: [ProjectionEntry], through date: Date = now) throws -> ProjectionState {
    try Projection.replay(stream: stream, versions: ScoringVersion.registry, evaluateDecayThrough: date)
}

@Suite struct ComebackTests {

    // MARK: The rule

    @Test func aGapOfExactlySevenDaysIsAReturnAndOneSecondLessIsNot() {
        #expect(Comeback.minimumGap == 604_800)
        let end = now, start = now.addingTimeInterval(604_800)
        #expect(Comeback.earned(start: start, previousEnd: end) == Comeback(gapStartedAt: end, multiplier: 2))
        #expect(Comeback.earned(start: start.addingTimeInterval(-1), previousEnd: end) == nil)
        #expect(Comeback.earned(start: day(400), previousEnd: end)?.multiplier == 2)
    }

    @Test func theFirstSessionEverIsNotAReturn() {
        #expect(Comeback.earned(start: now, previousEnd: nil) == nil)
    }

    @Test func aSessionThatTouchesOrOverlapsAnEarlierOneHasNoGap() {
        #expect(Comeback.earned(start: now, previousEnd: now) == nil)
        #expect(Comeback.earned(start: now, previousEnd: day(30)) == nil)
    }

    @Test func noStretchOfRestPaysTwice() {
        let paid = Comeback.PaidGap(startedAt: day(-20), endedAt: day(-5))
        // Another session after the same last session.
        #expect(Comeback.earned(start: day(-6), previousEnd: day(-20), paidGaps: [paid]) == nil)
        #expect(Comeback.earned(start: day(-5), previousEnd: day(-20), paidGaps: [paid]) == nil)
        // One inside the paid gap, even when the session before it has since
        // changed: a late arrival, an edit or a removal moved the last end.
        #expect(Comeback.earned(start: day(-6), previousEnd: day(-14), paidGaps: [paid]) == nil)
        #expect(Comeback.earned(start: day(-6), previousEnd: day(-40), paidGaps: [paid]) == nil)
        // An edit has since moved the session it doubled to an earlier date.
        // Only the rest after the paid gap counts.
        #expect(Comeback.earned(start: day(-4), previousEnd: day(-19), paidGaps: [paid]) == nil)
        #expect(Comeback.earned(start: day(23), previousEnd: day(-19), paidGaps: [paid]) == Comeback(gapStartedAt: day(-5)))
        // A long paid gap still covers a late arrival from its first weeks.
        let long = Comeback.PaidGap(startedAt: day(-90), endedAt: day(-5))
        #expect(Comeback.earned(start: day(-60), previousEnd: day(-90), paidGaps: [long]) == nil)
        // A later gap is its own gap, even straight after a session with no
        // length, and so is an earlier one.
        #expect(Comeback.earned(start: day(24), previousEnd: day(-4.9), paidGaps: [paid]) != nil)
        #expect(Comeback.earned(start: day(24), previousEnd: day(-5), paidGaps: [paid]) != nil)
        #expect(Comeback.earned(start: day(-33), previousEnd: day(-45), paidGaps: [paid]) != nil)
    }

    /// Without it, someone who trains every eighth day is paid double every time.
    @Test func itPaysAtMostOnceEveryFourWeeks() {
        #expect(Comeback.minimumWait == 2_419_200)
        let paid = Comeback.PaidGap(startedAt: day(-8), endedAt: now)
        #expect(Comeback.earned(start: day(8), previousEnd: day(0.1), paidGaps: [paid]) == nil)
        #expect(Comeback.earned(start: day(28).addingTimeInterval(-1), previousEnd: day(20), paidGaps: [paid]) == nil)
        #expect(Comeback.earned(start: day(28), previousEnd: day(20), paidGaps: [paid]) == Comeback(gapStartedAt: day(20)))
        // A session from before it that arrives late has to keep its distance too.
        #expect(Comeback.earned(start: day(-28).addingTimeInterval(1), previousEnd: day(-40), paidGaps: [paid]) == nil)
        #expect(Comeback.earned(start: day(-28), previousEnd: day(-40), paidGaps: [paid]) == Comeback(gapStartedAt: day(-40)))

        // Every eighth day for a year: the second session, then every fourth.
        var paidGaps: [Comeback.PaidGap] = [], doubled: [Int] = []
        for session in 0..<46 {
            let start = day(Double(session) * 8), previous = session == 0 ? nil : start.addingTimeInterval(-8 * 86_400 + 3_600)
            guard let comeback = Comeback.earned(start: start, previousEnd: previous, paidGaps: paidGaps) else { continue }
            doubled.append(session)
            paidGaps.append(.init(startedAt: comeback.gapStartedAt, endedAt: start))
        }
        #expect(doubled == Array(stride(from: 1, to: 46, by: 4)))
    }

    /// Naming the sources makes a new one fail here until someone decides.
    @Test func everythingButMindfulMinutesCountsAsTraining() {
        // A gym workout or a recorded activity.
        #expect(Comeback.countsAsSession(derivedAwardSource: nil))
        #expect(DerivedAwardSources.all.map(\.id).filter { Comeback.countsAsSession(derivedAwardSource: $0) }
                == ["healthkit.workout.endurance", "healthkit.workout.conditioning", "healthkit.flexibility"])
    }

    // MARK: The projection

    @Test func aWorkoutDoublesBeforeEnergyAndMovePointsIgnoreIt() throws {
        // An old peak, long since decayed, so muscle memory pays as well.
        let peak = activity("peak", at: day(-300), xp: [.chest: Double(LevelCurve.xp(forLevel: 70))])
        let normal = try replay([peak, workout("back", energy: 0.75)])
        let doubled = try replay([peak, workout("back", energy: 0.75, comeback: 2)])
        func rows(_ state: ProjectionState) -> (earned: [Double], memory: [Double], sets: [Double]) {
            (state.xpEvents.filter { $0.workoutID == "back" }.map(\.xp),
             state.muscleMemoryEvents.filter { $0.workoutID == "back" }.map(\.xpBonus), state.setXP.map(\.xp))
        }
        let before = rows(normal), after = rows(doubled)
        #expect(before.earned.count == 2 && !before.memory.isEmpty && before.sets.count == 8)
        #expect(after.earned == before.earned.map { $0 * 2 })
        #expect(after.memory == before.memory.map { $0 * 2 })
        #expect(after.sets == before.sets.map { $0 * 2 })
        #expect(doubled.movePointAwards == normal.movePointAwards)
        #expect(doubled.baseAwards == normal.baseAwards)
        // Energy still applies once, on top.
        let start = try replay([peak]).totals[.triceps]!.earned
        #expect(abs((doubled.totals[.triceps]!.earned - start) - (normal.totals[.triceps]!.earned - start) * 2) < 1e-8)
    }

    @Test func anActivityTakesTheSameFactorAndStacksWithAWeekend() throws {
        let normal = try replay([activity("run", energy: 1.1)])
        let doubled = try replay([activity("run", energy: 1.1, comeback: 2)])
        let both = try replay([activity("run", energy: 1.1, weekend: 1.5, comeback: 2)])
        let plain = try #require(normal.xpEvents.first).xp
        #expect(try #require(doubled.xpEvents.first).xp == plain * 2)
        #expect(try #require(both.xpEvents.first).xp == plain * 3)
        #expect(both.movePointAwards == normal.movePointAwards)
        #expect(try replay([workout("back", weekend: 1.5, comeback: 2)]).xpEvents.map(\.xp)
                == (try replay([workout("back")])).xpEvents.map { $0.xp * 3 })
    }

    @Test(arguments: [0, 0.5, 1.5, 3, -2, .infinity, .nan])
    func nothingButOneOrTwoIsAccepted(_ factor: Double) {
        #expect(throws: Projection.Error.invalidEntry) { try replay([workout("back", comeback: factor)]) }
        #expect(throws: Projection.Error.invalidEntry) { try replay([activity("run", comeback: factor)]) }
    }

    @Test func aFrozenWorkoutStaysAsItWasRecorded() throws {
        let record = FrozenWorkoutRecord(setXP: [.init(exerciseIndex: 0, setIndex: 0, skill: .chest, xp: 120)])
        #expect(try replay([workout("old", comeback: 2, frozen: record)]) == (try replay([workout("old", frozen: record)])))
    }

    // MARK: Payloads

    @Test func payloadsWithoutAComebackReadAndWriteAsTheyDidBefore() throws {
        let summary = WorkoutSummaryPayload(id: "w", title: "Workout", startedAt: nil, endedAt: now, exerciseCount: 0,
                                            attributions: [], detailsAvailable: false)
        let data = try APIJSONCoding.encode(summary)
        #expect(!String(decoding: data, as: UTF8.self).contains("comeback"))
        #expect(try APIJSONCoding.decode(WorkoutSummaryPayload.self, from: data).comeback == nil)
        let comeback = Comeback(gapStartedAt: day(-9))
        let detail = WorkoutDetailPayload(id: "w", title: "Workout", startedAt: nil, endedAt: now, attributions: [], exercises: [],
                                          detailsAvailable: false, detailMessage: nil, comeback: comeback)
        #expect(try APIJSONCoding.decode(WorkoutDetailPayload.self, from: APIJSONCoding.encode(detail)).comeback == comeback)
    }

    // MARK: The forecast

    private static let history = (0..<6).map { workout("h\($0)", at: day(-40 + Double($0) * 4)) }

    private func state(lastSessionEnded: Date? = nil, paidGaps: [Comeback.PaidGap] = [],
                       history: [ProjectionEntry] = ComebackTests.history) throws -> XPForecast.State {
        var state = try XPForecast.fold(stream: history, versions: ScoringVersion.registry, asOf: now,
                                        kineticsWallet: .init(balance: 0, remainderUnits: 0)).state
        state.comebackGapStartedAt = lastSessionEnded
        state.paidComebackGaps = paidGaps
        return state
    }

    private func plan(_ days: Double, hours: Double = 0, startsAt: Date? = nil) -> XPForecast.PlannedSession {
        .init(id: "day-\(days)", title: "Push", plannedAt: day(days + hours / 24), scoringVersion: current.id, exercises: [bench],
              bodyMassKilograms: 80, activities: [.init(key: "row", title: "Row", baseXPBySkill: [.endurance: 100])], energyMultiplier: 0.75,
              coverage: .init(exerciseCount: 2, estimatedExerciseCount: 2, notEstimated: []), startsAt: startsAt)
    }

    private func factors(_ plans: [XPForecast.PlannedSession], lastSessionEnded: Date?, paidGaps: [Comeback.PaidGap] = []) throws -> [Double] {
        try XPForecast.forecast(state: try state(lastSessionEnded: lastSessionEnded, paidGaps: paidGaps), sessions: plans, horizon: day(90))
            .sessions.map(\.comebackMultiplier)
    }

    @Test func theFirstPlannedSessionBackIsForecastAtDoubleAndTheNextIsNot() throws {
        let plans = [plan(3), plan(1)]
        let normal = try XPForecast.forecast(state: try state(), sessions: plans, horizon: day(5))
        let back = try XPForecast.forecast(state: try state(lastSessionEnded: day(-10)), sessions: plans, horizon: day(5))
        #expect(normal.sessions.map(\.comebackMultiplier) == [1, 1])
        #expect(back.sessions.map(\.comebackMultiplier) == [2, 1])
        for skill in [Skill.chest, .triceps, .endurance] {
            #expect(abs(back.sessions[0].xpBySkill[skill]! - normal.sessions[0].xpBySkill[skill]! * 2) < 1e-6, "\(skill)")
        }
        #expect(abs(back.sessions[0].exercises[0].xp - normal.sessions[0].exercises[0].xp * 2) < 1e-6)
        // The plan ends exactly where the same two real sessions would.
        let real = try replay(Self.history + [
            workout("plan:day-1.0", at: day(1), energy: 0.75, comeback: 2), activity("plan:day-1.0\u{1}row", at: day(1), energy: 0.75, comeback: 2),
            workout("plan:day-3.0", at: day(3), energy: 0.75), activity("plan:day-3.0\u{1}row", at: day(3), energy: 0.75)
        ], through: day(5))
        for skill in Skill.allCases {
            #expect(abs(back.plan.end.xpBySkill[skill]! - real.totals[skill]!.total) < 1e-6, "\(skill)")
        }
    }

    /// "43 in 2 workouts" counts repeats of a session, and a repeat is not a
    /// return: the bonus saves only the one session it was worth.
    @Test func repeatsToTheNextLevelAreCountedAtTheNormalRate() throws {
        // High enough that the next level is many sessions away.
        let past = activity("past", at: day(-10), xp: [.endurance: Double(LevelCurve.xp(forLevel: 60))])
        func next(lastSessionEnded: Date?) throws -> XPForecast.NextLevel {
            try #require(try XPForecast.forecast(state: try state(lastSessionEnded: lastSessionEnded, history: [past]), sessions: [plan(1)], horizon: day(1))
                .sessions[0].nextLevels[.endurance])
        }
        let normal = try next(lastSessionEnded: nil), back = try next(lastSessionEnded: day(-10))
        #expect(back.level == normal.level && back.xpRemaining < normal.xpRemaining)
        let repeats = try #require(normal.repeats)
        #expect(repeats > 3)
        #expect(back.repeats == repeats - 1)
    }

    @Test func theForecastUsesTheSameSevenDays() throws {
        let start = day(1)
        #expect(try factors([plan(1)], lastSessionEnded: start.addingTimeInterval(-604_800)) == [2])
        #expect(try factors([plan(1)], lastSessionEnded: start.addingTimeInterval(-604_799)) == [1])
        #expect(try factors([plan(1)], lastSessionEnded: nil) == [1])
    }

    @Test func planningOnFromARecentSessionIsNeverAReturn() throws {
        #expect(try factors([plan(1), plan(4), plan(7), plan(10)], lastSessionEnded: day(-1)) == [1, 1, 1, 1])
        // Once a week at the same time: the session itself takes some of the
        // seven days, and the clocks going back does not add a return.
        #expect(try factors([plan(1), plan(8), plan(15), plan(22, hours: 1)], lastSessionEnded: day(-1)) == [1, 1, 1, 1])
    }

    /// Left undone from this morning, a session can begin now. It waits until
    /// the day's end, but it is not the last thing done before next week's.
    @Test func aLateSessionBesideOneStillAheadMakesNoReturnOfNextWeeks() throws {
        #expect(try factors([plan(0.2), plan(0.4, startsAt: now), plan(7.2)], lastSessionEnded: day(-2)) == [1, 1, 1])
    }

    /// The late session can begin now, so it is the one that ends a gap, though
    /// it is listed after this evening's.
    @Test func aLateSessionIsTheReturnBeforeOneStillAheadToday() throws {
        let today = [plan(0.2), plan(0.4, startsAt: now)]
        #expect(try factors(today, lastSessionEnded: day(-10)) == [1, 2])
        // Begun now it is an hour short of a return, and this evening's is no
        // return after it.
        #expect(try factors(today, lastSessionEnded: day(-7).addingTimeInterval(3_600)) == [1, 1])
        // This evening's own page prices it up to its own time, where the late
        // one, listed after it, is not reached.
        let alone = try XPForecast.forecast(state: try state(lastSessionEnded: day(-10)), sessions: today, horizon: day(0.2))
        #expect(alone.sessions.map(\.comebackMultiplier) == [1])
    }

    /// The app saves every session ticked together at one time of day, and an id says nothing to a player.
    @Test func ofTwoPlannedForOneMomentTheOneMadeFirstIsTheReturn() throws {
        func session(_ id: String, at days: Double, due: Double, made: Double, startsAt: Date? = nil) -> XPForecast.PlannedSession {
            .init(id: id, title: "Push", plannedAt: day(days), scoringVersion: current.id, exercises: [bench], bodyMassKilograms: 80,
                  energyMultiplier: 1, coverage: .init(exerciseCount: 1, estimatedExerciseCount: 1, notEstimated: []), startsAt: startsAt,
                  turn: .init(dueAt: day(due), madeAt: day(made)))
        }
        func doubled(_ sessions: [XPForecast.PlannedSession]) throws -> [String: Double] {
            let forecast = try XPForecast.forecast(state: try state(lastSessionEnded: day(-10)), sessions: sessions, horizon: day(5))
            return Dictionary(uniqueKeysWithValues: forecast.sessions.map { ($0.id, $0.comebackMultiplier) })
        }
        for (first, second) in [("a", "b"), ("b", "a")] {
            let together = [session(second, at: 1, due: 1, made: -1), session(first, at: 1, due: 1, made: -2)]
            #expect(try doubled(together) == [first: 2, second: 1])
            #expect(XPForecast.ordered(together).map(\.id) == [first, second])
            // Both of today's have passed their time, so either could begin now. The one due first is the return, whenever it was made.
            let late = [session(second, at: 0.5, due: -0.1, made: -5, startsAt: now), session(first, at: 0.5, due: -0.2, made: -1, startsAt: now)]
            #expect(try doubled(late) == [first: 2, second: 1])
            // One that is only being looked at comes after those that are planned.
            let looked = XPForecast.PlannedSession(id: second, title: "Push", plannedAt: day(1), scoringVersion: current.id, exercises: [bench],
                bodyMassKilograms: 80, energyMultiplier: 1, coverage: .init(exerciseCount: 1, estimatedExerciseCount: 1, notEstimated: []))
            #expect(try doubled([looked, session(first, at: 1, due: 1, made: -1)]) == [first: 2, second: 1])
        }
    }

    /// The figure alone would look like a mistake beside the next one.
    @Test func onlyTheDoubledSessionSaysItIncludesAComebackBonus() throws {
        let push = XPForecast.PlannedSession(id: "push", title: "Push", plannedAt: day(1), scoringVersion: current.id, exercises: [bench],
            bodyMassKilograms: 80, energyMultiplier: 1, coverage: .init(exerciseCount: 1, estimatedExerciseCount: 1, notEstimated: []),
            assumptions: [.repRangeFromBottom, .latestBodyMass])
        func assumptions(lastSessionEnded: Date?) throws -> [[XPForecast.Assumption]] {
            try XPForecast.forecast(state: try state(lastSessionEnded: lastSessionEnded), sessions: [push, push.moved(to: day(3), id: "next")],
                                    horizon: day(5)).sessions.map(\.assumptions)
        }
        #expect(try assumptions(lastSessionEnded: day(-10)) == [push.assumptions + [.comebackBonus], push.assumptions])
        // A recent session, and the bonus switched off.
        #expect(try assumptions(lastSessionEnded: day(-1)) == [push.assumptions, push.assumptions])
        #expect(try assumptions(lastSessionEnded: nil) == [push.assumptions, push.assumptions])
        #expect(XPForecast.Assumption.comebackBonus.copy == "Includes a comeback bonus, 2× XP.")
    }

    @Test func onlyTheFirstReturnInAPlanIsDoubled() throws {
        #expect(try factors([plan(1), plan(12), plan(30)], lastSessionEnded: day(-1)) == [1, 2, 1])
        #expect(try factors([plan(1), plan(30)], lastSessionEnded: day(-10)) == [2, 1])
        // A return paid two days ago, so the next to pay is four weeks after it.
        let paid = Comeback.PaidGap(startedAt: day(-20), endedAt: day(-2))
        #expect(try factors([plan(1), plan(12), plan(25), plan(40)], lastSessionEnded: day(-10), paidGaps: [paid]) == [1, 1, 1, 2])
    }

    @Test func theWhatIfScorerAgreesWithADoubledForecast() throws {
        let session = XPForecast.PlannedSession(id: "push", title: "Push", plannedAt: day(1), scoringVersion: current.id, exercises: [bench],
            bodyMassKilograms: 80, energyMultiplier: 0.75, coverage: .init(exerciseCount: 1, estimatedExerciseCount: 1, notEstimated: []))
        let forecast = try XPForecast.forecast(state: try state(lastSessionEnded: day(-10)), sessions: [session], horizon: day(2)).sessions[0]
        let context = XPForecastScoringContextPayload(session: session, comebackMultiplier: forecast.comebackMultiplier,
                                                      totalsBefore: forecast.totalsBefore, rollingBests: forecast.rollingBestsBefore)
        #expect(context.comebackMultiplier == 2)
        let credited = try context.creditedXP()
        #expect(abs(credited.total - forecast.xp) < 1e-6)
        #expect(abs(credited.bySet["bench"]!.reduce(0, +) - forecast.exercises[0].xp) < 1e-6)
        let normal = XPForecastScoringContextPayload(session: session, totalsBefore: forecast.totalsBefore, rollingBests: forecast.rollingBestsBefore)
        #expect(abs(try normal.creditedXP().total * 2 - credited.total) < 1e-6)
        #expect(!String(decoding: try APIJSONCoding.encode(normal), as: UTF8.self).contains("comeback"))
    }

    @Test func theMilestoneDateCountsTheReturnOnce() throws {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let empty = try state(history: []), back = try state(lastSessionEnded: day(-10), history: [])
        let session = plan(1)
        let power = try XPForecast.forecast(state: back, sessions: [session], horizon: day(1)).plan.end.power
        try #require(power > (try XPForecast.forecast(state: empty, sessions: [session], horizon: day(1)).plan.end.power))
        func date(_ power: Int, _ state: XPForecast.State) throws -> Date? {
            try XPForecast.dateReaching(power: power, state: state, cycle: [session], cycleDays: 7, calendar: utc, maximumCycles: 40)
        }
        #expect(try date(power, back) == session.plannedAt)
        #expect(try #require(try date(power, empty)) > session.plannedAt)
        // A gap that has already paid brings nothing forward.
        let paid = Comeback.PaidGap(startedAt: day(-20), endedAt: day(-2))
        #expect(try date(power, try state(lastSessionEnded: day(-10), paidGaps: [paid], history: [])) == date(power, empty))
        // Three weeks on, the doubled week is still the only difference.
        let weeks = [session] + (1...3).map { session.moved(to: day(1 + Double($0) * 7), id: "week-\($0)") }
        let after = try XPForecast.forecast(state: back, sessions: weeks, horizon: day(22)).plan.end.power
        #expect(try date(after, back) == (try XPForecast.forecast(state: back, sessions: weeks, horizon: day(22)).sessions
            .first { $0.after.power >= after }?.plannedAt))
    }

    @Test func aSessionStillWaitingOnEnergyKeepsItsComeback() throws {
        let stream = [workout("gym", energy: nil, comeback: 2), activity("run", energy: nil, comeback: 2)]
        let folded = try XPForecast.fold(stream: stream, versions: ScoringVersion.registry, asOf: now,
                                         kineticsWallet: .init(balance: 0, remainderUnits: 0), pendingEnergyMultiplier: 1)
        let settled = try replay([workout("gym", comeback: 2), activity("run", comeback: 2)])
        let totals = try folded.state.accumulator.totals(evaluateDecayThrough: now)
        #expect(settled.totals[.chest]!.earned > 0)
        for skill in Skill.allCases { #expect(totals[skill]!.earned == settled.totals[skill]!.earned, "\(skill)") }
    }
}
