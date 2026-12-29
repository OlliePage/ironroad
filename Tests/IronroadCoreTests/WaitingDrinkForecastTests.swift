import Foundation
import Testing
@testable import IronroadCore

private let now = Date(timeIntervalSince1970: 1_800_000_000)
private func day(_ days: Double) -> Date { now.addingTimeInterval(days * 86_400) }
private let current = ScoringVersion.current
private let shake = WorkoutDrinkPayload(itemID: "creatine_shake", multiplier: 1.1)
private let potion = WorkoutDrinkPayload(itemID: "bonus_xp_potion", multiplier: 2)

/// Some Prayer in it, which a shake must not touch.
private let bench = LiftingXP.Exercise(
    id: "bench", sets: Array(repeating: .init(weightKilograms: 80, repetitions: 8, kind: .normal), count: 4),
    attribution: [.init(skill: .chest, share: 1), .init(skill: .triceps, share: 0.33), .init(skill: .prayer, share: 0.2)])

/// A row pays Back as well as Endurance, and a shake raises neither.
private let row: [Skill: Double] = [.endurance: 100, .back: 40]

private func workout(_ id: String, at date: Date, energy: Double = 1, drink: Double = 1, comeback: Double = 1) -> ProjectionEntry {
    .workout(WorkoutEntry(id: id, occurredAt: date, scoringVersion: current.id, exercises: [bench], energyMultiplier: energy,
                          bodyMassKilograms: 80, deleted: false, comebackMultiplier: comeback, drinkMultiplier: drink))
}

private func activity(_ id: String, at date: Date, energy: Double = 1) -> ProjectionEntry {
    .derivedAward(DerivedAwardEntry(id: id, occurredAt: date, scoringVersion: current.id, xpBySkill: row, source: "activity",
                                    energyMultiplier: energy))
}

@Suite("XP forecast: a creatine shake or potion already drunk")
struct WaitingDrinkForecastTests {
    private static let history = (0..<6).map { workout("h\($0)", at: day(-40 + Double($0) * 4)) }

    private func state(_ drink: WorkoutDrinkPayload?, lastSessionEnded: Date? = nil,
                       history: [ProjectionEntry] = WaitingDrinkForecastTests.history) throws -> XPForecast.State {
        var state = try XPForecast.fold(stream: history, versions: ScoringVersion.registry, asOf: now,
                                        kineticsWallet: .init(balance: 0, remainderUnits: 0)).state
        state.waitingDrink = drink
        state.comebackGapStartedAt = lastSessionEnded
        return state
    }

    /// Bench with a row after it, or the row alone.
    private func plan(_ days: Double, lifting: Bool = true, startsAt: Date? = nil) -> XPForecast.PlannedSession {
        .init(id: "day-\(days)", title: "Push", plannedAt: day(days), scoringVersion: current.id, exercises: lifting ? [bench] : [],
              bodyMassKilograms: 80, activities: [.init(key: "row", title: "Row", baseXPBySkill: row)], energyMultiplier: 0.75,
              coverage: .init(exerciseCount: 2, estimatedExerciseCount: 2, notEstimated: []), startsAt: startsAt)
    }

    private func forecast(_ drink: WorkoutDrinkPayload?, _ sessions: [XPForecast.PlannedSession], lastSessionEnded: Date? = nil,
                          horizon: Date = day(90)) throws -> XPForecast.Forecast {
        try XPForecast.forecast(state: try state(drink, lastSessionEnded: lastSessionEnded), sessions: sessions, horizon: horizon)
    }

    @Test("Of two planned for one moment, the one made first uses it, whatever their ids")
    func theOneMadeFirstUsesIt() throws {
        for (first, second) in [("a", "b"), ("b", "a")] {
            let sessions = [(second, -1.0), (first, -2)].map { id, made in
                XPForecast.PlannedSession(
                    id: id, title: "Push", plannedAt: day(1), scoringVersion: current.id, exercises: [bench], bodyMassKilograms: 80,
                    energyMultiplier: 1, coverage: .init(exerciseCount: 1, estimatedExerciseCount: 1, notEstimated: []),
                    turn: .init(dueAt: day(1), madeAt: day(made)))
            }
            let boosted = try forecast(shake, sessions, horizon: day(2)).sessions
            #expect(boosted.map(\.id) == [first, second])
            #expect(boosted.map(\.drinkMultiplier) == [1.1, 1])
        }
    }

    @Test("The first planned session with lifting in it is worth a tenth more lifting XP, and nothing else is")
    func theFirstLiftingSessionUsesIt() throws {
        let sessions = [plan(3), plan(1, lifting: false), plan(2)]
        let plain = try forecast(nil, sessions, horizon: day(5)), boosted = try forecast(shake, sessions, horizon: day(5))
        #expect(plain.sessions.map(\.drinkMultiplier) == [1, 1, 1])
        // The shake waits through a row on its own, as it does in a real week.
        #expect(boosted.sessions.map(\.drinkMultiplier) == [1, 1.1, 1])
        #expect(boosted.sessions[0].xpBySkill == plain.sessions[0].xpBySkill)
        let (with, without) = (boosted.sessions[1], plain.sessions[1])
        for skill in [Skill.chest, .triceps] {
            #expect(abs(with.xpBySkill[skill]! - without.xpBySkill[skill]! * 1.1) < 1e-6, "\(skill)")
        }
        for skill in [Skill.prayer, .endurance, .back] {
            #expect(abs(with.xpBySkill[skill]! - without.xpBySkill[skill]!) < 1e-6, "\(skill)")
        }
        // Its exercise and its sets say the same.
        for (exercise, plainExercise) in zip(with.exercises, without.exercises) {
            #expect(abs(exercise.xpBySkill[.chest]! - plainExercise.xpBySkill[.chest]! * 1.1) < 1e-6)
            #expect(abs(exercise.xpBySkill[.prayer]! - plainExercise.xpBySkill[.prayer]!) < 1e-6)
            #expect(abs(exercise.xp - exercise.sets.flatMap(\.xpBySkill.values).reduce(0, +)) < 1e-6)
        }

        // The plan ends exactly where the same three real sessions would.
        let real = try Projection.replay(stream: Self.history + [
            activity("plan:day-1.0\u{1}row", at: day(1), energy: 0.75),
            workout("plan:day-2.0", at: day(2), energy: 0.75, drink: 1.1), activity("plan:day-2.0\u{1}row", at: day(2), energy: 0.75),
            workout("plan:day-3.0", at: day(3), energy: 0.75), activity("plan:day-3.0\u{1}row", at: day(3), energy: 0.75)
        ], versions: ScoringVersion.registry, evaluateDecayThrough: day(5))
        for skill in Skill.allCases {
            #expect(abs(boosted.plan.end.xpBySkill[skill]! - real.totals[skill]!.total) < 1e-6, "\(skill)")
        }
    }

    @Test("The shake multiplies with a comeback bonus on the same session")
    func itStacksWithAComeback() throws {
        let plain = try forecast(nil, [plan(1), plan(2)]), both = try forecast(shake, [plan(1), plan(2)], lastSessionEnded: day(-10))
        #expect(both.sessions.map(\.comebackMultiplier) == [2, 1])
        #expect(both.sessions.map(\.drinkMultiplier) == [1.1, 1])
        #expect(abs(both.sessions[0].xpBySkill[.chest]! - plain.sessions[0].xpBySkill[.chest]! * 2.2) < 1e-6)
        #expect(abs(both.sessions[0].xpBySkill[.endurance]! - plain.sessions[0].xpBySkill[.endurance]! * 2) < 1e-6)
    }

    @Test("No session is doubled twice, so a potion waits for the one after a comeback")
    func aPotionWaitsOutAComeback() throws {
        let sessions = [plan(1), plan(2, lifting: false), plan(3), plan(4)]
        let back = try forecast(potion, sessions, lastSessionEnded: day(-10)).sessions
        #expect(back.map(\.comebackMultiplier) == [2, 1, 1, 1])
        #expect(back.map(\.drinkMultiplier) == [1, 1, 2, 1])
        #expect(try forecast(potion, sessions).sessions.map(\.drinkMultiplier) == [2, 1, 1, 1])
    }

    /// As with the comeback bonus: left undone from this morning, a session can
    /// begin now, although it waits at the end of the day.
    @Test("A session left from this morning is the next workout, ahead of this evening's")
    func aLateSessionComesFirst() throws {
        let today = [plan(0.2), plan(0.4, startsAt: now)]
        #expect(try forecast(shake, today).sessions.map(\.drinkMultiplier) == [1, 1.1])
        // This evening's own page reaches only its own time, and still leaves the shake to the late one.
        #expect(try forecast(shake, today, horizon: day(0.2)).sessions.map(\.drinkMultiplier) == [1])
    }

    /// The figure alone would look like a mistake beside the next one.
    @Test("Only the session that uses the drink says so, and names it")
    func onlyThatSessionSaysSo() throws {
        for (drink, copy) in [(shake, "Includes your shake, 1.1× lifting XP."), (potion, "Includes your potion, 2× lifting XP.")] {
            let lines = try forecast(drink, [plan(1, lifting: false), plan(2), plan(3)]).sessions.map { $0.assumptions.map(\.copy) }
            #expect(lines == [[], [copy], []])
            #expect(DisplayCopyRegistry.allDisplayStrings().contains { $0.text == copy })
        }
        #expect(try forecast(nil, [plan(1), plan(2)]).sessions.map(\.assumptions) == [[], []])
    }

    /// "43 in 2 workouts" counts repeats of a session, and a repeat has no shake.
    @Test("Repeats to the next level are counted without the shake")
    func repeatsAreCountedWithoutIt() throws {
        // High enough that the next level is many sessions away.
        let past = ProjectionEntry.derivedAward(DerivedAwardEntry(
            id: "past", occurredAt: day(-10), scoringVersion: current.id,
            xpBySkill: [.chest: Double(LevelCurve.xp(forLevel: 80)), .back: Double(LevelCurve.xp(forLevel: 40))], source: "activity",
            energyMultiplier: 1))
        func session(_ drink: WorkoutDrinkPayload?) throws -> XPForecast.SessionForecast {
            try XPForecast.forecast(state: try state(drink, history: [past]), sessions: [plan(1)], horizon: day(1)).sessions[0]
        }
        let plain = try session(nil), boosted = try session(shake)
        for skill in [Skill.chest, .back] {
            let next = try #require(boosted.nextLevels[skill]), rate = try #require(plain.xpBySkill[skill])
            #expect(try #require(next.repeats) > 3)
            #expect(next.repeats == Int((next.xpRemaining / rate).rounded(.up)), "\(skill)")
        }
    }

    @Test("The what-if on the phone agrees with a forecast that includes the shake")
    func theWhatIfAgrees() throws {
        let session = XPForecast.PlannedSession(id: "push", title: "Push", plannedAt: day(1), scoringVersion: current.id, exercises: [bench],
            bodyMassKilograms: 80, energyMultiplier: 0.75, coverage: .init(exerciseCount: 1, estimatedExerciseCount: 1, notEstimated: []))
        let result = try forecast(shake, [session]).sessions[0]
        let context = XPForecastScoringContextPayload(session: session, drinkMultiplier: result.drinkMultiplier,
                                                      totalsBefore: result.totalsBefore, rollingBests: result.rollingBestsBefore)
        let credited = try context.creditedXP()
        #expect(abs(credited.total - result.xp) < 1e-6)
        #expect(abs(credited.bySet["bench"]!.reduce(0, +) - result.exercises[0].xp) < 1e-6)
        // Sent to the phone and read back, and not mentioned when there is none.
        let sent = try APIJSONCoding.encode(context)
        #expect(try APIJSONCoding.decode(XPForecastScoringContextPayload.self, from: sent) == context)
        let plain = XPForecastScoringContextPayload(session: session, totalsBefore: result.totalsBefore, rollingBests: result.rollingBestsBefore)
        #expect(plain.drinkMultiplier == nil && context.drinkMultiplier == 1.1)
        #expect(!String(decoding: try APIJSONCoding.encode(plain), as: UTF8.self).contains("drink"))
    }

    @Test("The date of the next Power milestone counts the shake once")
    func theMilestoneCountsItOnce() throws {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        // Endurance alone would hide a tenth, so this week is lifting only.
        let push = XPForecast.PlannedSession(id: "push", title: "Push", plannedAt: day(1), scoringVersion: current.id, exercises: [bench],
            bodyMassKilograms: 80, energyMultiplier: 1, coverage: .init(exerciseCount: 1, estimatedExerciseCount: 1, notEstimated: []))
        let weeks = (0..<40).map { push.moved(to: day(1 + Double($0) * 7), id: "push#\($0)") }
        func reached(_ drink: WorkoutDrinkPayload?, lastSessionEnded: Date? = nil) throws -> [Date] {
            let start = try state(drink, lastSessionEnded: lastSessionEnded, history: [])
            let planned = try XPForecast.forecast(state: start, sessions: weeks, horizon: day(300)).sessions
            let powers = Set(planned.map(\.after.power)).sorted().dropFirst()
            return try powers.map { power in
                let date = try #require(try XPForecast.dateReaching(power: power, state: start, cycle: [push], cycleDays: 7,
                                                                   calendar: utc, maximumCycles: 40))
                // The search and the plan it stands for never disagree.
                #expect(date == planned.first { $0.after.power >= power }?.plannedAt, "Power \(power)")
                return date
            }
        }
        _ = try reached(nil)
        // Large enough to bring a level forward, which a tenth of one session rarely does.
        let strong = WorkoutDrinkPayload(itemID: "creatine_shake", multiplier: 6)
        #expect(try reached(strong) != reached(nil))
        // Kept for the week after a comeback here too.
        #expect(try reached(strong, lastSessionEnded: day(-10)) != reached(nil, lastSessionEnded: day(-10)))
    }
}
