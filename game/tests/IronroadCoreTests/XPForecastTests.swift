import Foundation
import Testing

@testable import IronroadCore

private let epoch = Date(timeIntervalSince1970: 1_790_000_000) // Sep 2026
private func day(_ days: Double) -> Date { epoch.addingTimeInterval(days * 86_400) }
private let version = ScoringVersion.current
private let versions = ScoringVersion.registry

private func bench(_ weight: Double, sets: Int = 4, reps: Double = 8, kind: LiftingXP.SetKind = .normal) -> LiftingXP.Exercise {
    .init(id: "bench", sets: Array(repeating: .init(weightKilograms: weight, repetitions: reps, kind: kind), count: sets),
          attribution: [.init(skill: .chest, share: 1), .init(skill: .triceps, share: 0.33), .init(skill: .shoulders, share: 0.33)])
}

private func squat(_ weight: Double) -> LiftingXP.Exercise {
    .init(id: "squat", sets: Array(repeating: .init(weightKilograms: weight, repetitions: 5, kind: .normal), count: 5),
          attribution: [.init(skill: .quads, share: 1), .init(skill: .glutes, share: 0.33)])
}

private func real(_ id: String, _ days: Double, _ exercises: [LiftingXP.Exercise], energy: Double = 1) -> ProjectionEntry {
    .workout(WorkoutEntry(id: id, occurredAt: day(days), scoringVersion: version.id, exercises: exercises,
                          energyMultiplier: energy, bodyMassKilograms: 80, deleted: false))
}

/// Six weeks of push and leg sessions, then a gap before "now" (day 50).
private let history: [ProjectionEntry] = (0..<12).flatMap { week -> [ProjectionEntry] in
    let base = Double(week) * 3.5
    return [real("b\(week)", base, [bench(70 + Double(week))]),
            real("s\(week)", base + 1, [squat(90 + Double(week) * 2)])]
}

private let now = day(50)

private func state(wallet: KineticsWallet = .init(balance: 2, remainderUnits: 0), stream: [ProjectionEntry] = history) throws -> XPForecast.State {
    try XPForecast.fold(stream: stream, versions: versions, asOf: now, kineticsWallet: wallet).state
}

private func plan(_ id: String, _ days: Double, _ exercises: [LiftingXP.Exercise], energy: Double = 1,
                  activities: [XPForecast.PlannedActivity] = []) -> XPForecast.PlannedSession {
    .init(id: id, title: id, plannedAt: day(days), scoringVersion: version.id, exercises: exercises,
          bodyMassKilograms: 80, activities: activities, energyMultiplier: energy,
          coverage: .init(exerciseCount: exercises.count, estimatedExerciseCount: exercises.count, notEstimated: []),
          exerciseTitles: ["bench": "Bench Press (Barbell)", "squat": "Squat (Barbell)"])
}

private func replayTotals(_ extra: [ProjectionEntry], through date: Date) throws -> [Skill: SkillTotals] {
    try Projection.replay(stream: history + extra, versions: versions, evaluateDecayThrough: date).totals
}

/// A planned stretch, priced as the first of its day, as the adapter prices it.
private func stretch(_ id: String, at date: Date, minutes: Double, startsAt: Date? = nil,
                     turn: XPForecast.PlannedSession.Turn? = nil) throws -> XPForecast.PlannedSession {
    let evidence = ActivityEvidence(activity: .stretching, source: .health, activeSeconds: minutes * 60)
    let priced = XPForecast.PlannedActivity(
        key: "a0", title: "Stretching", baseXPBySkill: try ActivityScoring.score(evidence, version: version).skillShares,
        activity: .stretching, evidence: evidence)
    return .init(id: id, title: id, plannedAt: date, scoringVersion: version.id, exercises: [], bodyMassKilograms: 80,
                 activities: [priced], energyMultiplier: 1,
                 coverage: .init(exerciseCount: 1, estimatedExerciseCount: 1, notEstimated: []), startsAt: startsAt, turn: turn)
}

/// The minutes each planned stretch is paid for in full, with `earlier` already done today.
private func paidMinutes(_ sessions: [XPForecast.PlannedSession], earlier: Double = 0) throws -> [String: Double] {
    var before = try state()
    before.flexibilityMinutesEarlierToday = earlier
    let rate = try #require(version.activity).flexibilityXPPerMinute
    let forecast = try XPForecast.forecast(state: before, sessions: sessions, horizon: day(60))
    return Dictionary(uniqueKeysWithValues: forecast.sessions.map { session in
        (session.id, (session.activities[0].baseXPBySkill.total / rate * 1_000).rounded() / 1_000)
    })
}

@Suite("XP forecast")
struct XPForecastTests {

    @Test("A planned session ends where a real one would: same scoring, Energy and Atrophy")
    func parityWithReplay() throws {
        let session = plan("push", 52, [bench(80)], energy: 0.5)
        let forecast = try XPForecast.forecast(state: try state(), sessions: [session], horizon: day(57))
        let replayed = try replayTotals([real("plan:push", 52, [bench(80)], energy: 0.5)], through: day(57))
        for skill in Skill.allCases {
            #expect(abs(forecast.plan.end.xpBySkill[skill]! - replayed[skill]!.total) < 1e-6, "\(skill)")
        }
        #expect(forecast.sessions.count == 1)
        #expect(forecast.sessions[0].xp > 0)
    }

    @Test("Doing nothing matches the replay to the same instant, and Atrophy is counted")
    func restScenario() throws {
        let forecast = try XPForecast.forecast(state: try state(), sessions: [], horizon: day(90))
        let replayed = try replayTotals([], through: day(90))
        for skill in Skill.allCases {
            #expect(abs(forecast.rest.end.xpBySkill[skill]! - replayed[skill]!.total) < 1e-6)
        }
        #expect(forecast.rest.xpEarned == 0)
        #expect(forecast.rest.atrophy > 0)
        #expect(forecast.rest.end.totalLevel <= forecast.start.totalLevel)
    }

    @Test("Both scenarios share the horizon, and the difference is not called workout XP")
    func comparison() throws {
        let forecast = try XPForecast.forecast(state: try state(), sessions: [plan("push", 51, [bench(80)]), plan("legs", 53, [squat(115)])],
                                               horizon: day(80))
        #expect(forecast.plan.end.totalLevel >= forecast.rest.end.totalLevel)
        #expect(forecast.levelDifference == forecast.plan.end.totalLevel - forecast.rest.end.totalLevel)
        // The plan stops Atrophy on the skills it feeds, so the end-XP
        // difference exceeds the XP the sessions themselves earn.
        let chestDifference = forecast.xpDifferenceBySkill[.chest]!
        #expect(chestDifference > forecast.plan.xpEarnedBySkill[.chest]!)
        #expect(forecast.plan.atrophyBySkill[.chest, default: 0] < forecast.rest.atrophyBySkill[.chest, default: 0])
    }

    @Test("Planning leaves the authoritative state untouched")
    func noMutation() throws {
        let original = try state()
        let before = try original.accumulator.totals(evaluateDecayThrough: now)
        let bests = original.accumulator.rollingBests
        _ = try XPForecast.forecast(state: original, sessions: [plan("push", 51, [bench(85)])], horizon: day(60))
        #expect(try original.accumulator.totals(evaluateDecayThrough: now) == before)
        #expect(original.accumulator.rollingBests == bests)
        #expect(original.kineticsWallet == .init(balance: 2, remainderUnits: 0))
    }

    @Test("Sessions carry projected state forward rather than each starting from today")
    func sequential() throws {
        let first = plan("push1", 51, [bench(85)])
        let second = plan("push2", 54, [bench(85)])
        let both = try XPForecast.forecast(state: try state(), sessions: [second, first], horizon: day(60))
        let alone = try XPForecast.forecast(state: try state(), sessions: [second], horizon: day(60))
        #expect(both.sessions.map(\.id) == ["push1", "push2"])
        #expect(both.sessions[1].before.xpBySkill[.chest]! > alone.sessions[0].before.xpBySkill[.chest]!)
        let replayed = try replayTotals([real("plan:push1", 51, [bench(85)]), real("plan:push2", 54, [bench(85)])], through: day(60))
        #expect(abs(both.plan.end.xpBySkill[.chest]! - replayed[.chest]!.total) < 1e-6)
    }

    @Test("Moving a session recalculates its timing-dependent outcome")
    func reschedule() throws {
        let early = try XPForecast.forecast(state: try state(), sessions: [plan("legs", 51, [squat(115)])], horizon: day(120))
        let late = try XPForecast.forecast(state: try state(), sessions: [plan("legs", 51, [squat(115)]).moved(to: day(110))], horizon: day(120))
        #expect(early.plan.end.xpBySkill[.quads]! != late.plan.end.xpBySkill[.quads]!)
        #expect(late.sessions[0].plannedAt == day(110))
    }

    @Test("Low Energy reduces what a session earns; it never subtracts")
    func energy() throws {
        let full = try XPForecast.forecast(state: try state(), sessions: [plan("push", 51, [bench(80)], energy: 1)], horizon: day(51))
        let low = try XPForecast.forecast(state: try state(), sessions: [plan("push", 51, [bench(80)], energy: 0.5)], horizon: day(51))
        #expect(abs(low.sessions[0].xp - full.sessions[0].xp / 2) < 1e-6)
        #expect(low.plan.end.xpBySkill[.chest]! >= low.rest.end.xpBySkill[.chest]!)
        let exercise = try #require(low.sessions[0].exercises.first)
        #expect(abs(exercise.xp * 2 - full.sessions[0].exercises[0].xp) < 1e-6)
    }

    @Test("Kinetics forge at 1 per 4,000 XP with the remainder carried, once per award")
    func kinetics() throws {
        let wallet = KineticsWallet(balance: 3, remainderUnits: 3_000_000)
        let run = XPForecast.PlannedActivity(key: "a0", title: "Running", baseXPBySkill: [.endurance: 900])
        let forecast = try XPForecast.forecast(state: try state(wallet: wallet),
                                               sessions: [plan("push", 51, [bench(80)], activities: [run]), plan("legs", 52, [squat(115)])],
                                               horizon: day(60))
        #expect(forecast.plan.kineticsForged > 0)
        // 3,000 XP already banked: the first 1,000 XP earned forges a coin.
        #expect(forecast.sessions[0].kineticsForged >= 1)
        var units: Int64 = 3 * Kinetics.unitsPerCoin + 3_000_000
        var forged: Int64 = 0
        // Production forges the workout and each activity separately, each
        // from its own credited XP (progression and muscle memory after Energy).
        let awards: [[Double]] = forecast.sessions.map { session in
            let activityXP = session.xpBySkill[.endurance] ?? 0
            return activityXP > 0 ? [session.xp - activityXP, activityXP] : [session.xp]
        }
        for (session, amounts) in zip(forecast.sessions, awards) {
            var sessionForged: Int64 = 0
            for amount in amounts {
                let receipt = try Kinetics.forge(xp: amount, bankedUnits: units)
                units += receipt.eligibleUnits
                sessionForged += receipt.forged
            }
            forged += sessionForged
            #expect(session.kineticsForged == sessionForged)
        }
        #expect(forecast.plan.kineticsForged == forged)
        #expect(forecast.plan.kineticsWallet.balance == units / Kinetics.unitsPerCoin)
        #expect(forecast.plan.kineticsWallet.remainderUnits == units % Kinetics.unitsPerCoin)
        #expect(forecast.rest.kineticsForged == 0)
    }

    @Test("Warm-ups past the cap and the failure multiplier follow the engine")
    func setRules() throws {
        let warmups = LiftingXP.Exercise(id: "bench", sets: Array(repeating: .init(weightKilograms: 40, repetitions: 10, kind: .warmup), count: 4)
            + [.init(weightKilograms: 80, repetitions: 8, kind: .failure)],
            attribution: [.init(skill: .chest, share: 1)])
        let forecast = try XPForecast.forecast(state: try state(), sessions: [plan("push", 51, [warmups])], horizon: day(51))
        let rows = forecast.sessions[0].exercises[0].sets
        #expect(rows.map(\.isScored) == [true, true, true, false, true])
        let replayed = try replayTotals([real("plan:push", 51, [warmups])], through: day(51))
        #expect(abs(forecast.plan.end.xpBySkill[.chest]! - replayed[.chest]!.total) < 1e-6)
    }

    @Test("Activity XP is graded and Energy-scaled like a Hevy-founded activity")
    func activity() throws {
        let run = XPForecast.PlannedActivity(key: "a0", title: "Running", baseXPBySkill: [.endurance: 600])
        let session = plan("run", 51, [], energy: 0.5, activities: [run])
        let forecast = try XPForecast.forecast(state: try state(), sessions: [session], horizon: day(52))
        let replayed = try replayTotals([.derivedAward(DerivedAwardEntry(id: "plan:run:a0", occurredAt: day(51), scoringVersion: version.id,
                                                                           xpBySkill: [.endurance: 600], source: "plan", energyMultiplier: 0.5))],
                                        through: day(52))
        #expect(abs(forecast.plan.end.xpBySkill[.endurance]! - replayed[.endurance]!.total) < 1e-6)
        #expect(forecast.sessions[0].topSkill == .endurance)
    }

    @Test("A planned run is paid for the Endurance gear on now, as the run itself will be")
    func wornGear() throws {
        let nine = [version.id: version, 9: ScoringVersion.v9]
        let outfit = try #require(SkillGearRules.live.outfits.first { $0.setID == "fellrunner" })
        let worn = Dictionary(uniqueKeysWithValues: zip(OutfitLadder.slots, outfit.itemIDs))
        // Every level the outfit asks for, reached the day before.
        let levels = ProjectionEntry.derivedAward(DerivedAwardEntry(
            id: "levels", occurredAt: day(49), scoringVersion: version.id,
            xpBySkill: [.endurance: 30_000, .flexibility: 30_000], source: "test", energyMultiplier: 1))
        let stream = history + [levels]
        let base = try XPForecast.fold(stream: stream, versions: nine, asOf: now, kineticsWallet: .init(balance: 0, remainderUnits: 0)).state
        let run = XPForecast.PlannedActivity(key: "a0", title: "Running", baseXPBySkill: [.endurance: 600, .quads: 50], activity: .running)
        func forecast(_ worn: [WornSlot: ItemID]) throws -> XPForecast.Forecast {
            let session = XPForecast.PlannedSession(
                id: "run", title: "Run", plannedAt: day(51), scoringVersion: 9, exercises: [], bodyMassKilograms: 80, activities: [run],
                energyMultiplier: 1, coverage: .init(exerciseCount: 0, estimatedExerciseCount: 0, notEstimated: []), worn: worn)
            return try XPForecast.forecast(state: base, sessions: [session], horizon: day(52))
        }
        let dressed = try forecast(worn), bare = try forecast([:])
        let replayed = try Projection.replay(
            stream: stream + [.derivedAward(DerivedAwardEntry(
                id: "plan:run:a0", occurredAt: day(51), scoringVersion: 9, xpBySkill: [.endurance: 600, .quads: 50], source: "plan",
                energyMultiplier: 1, worn: worn, activity: .running))],
            versions: nine, evaluateDecayThrough: day(52)).totals
        for skill in [Skill.endurance, .quads] {
            #expect(abs(dressed.plan.end.xpBySkill[skill]! - replayed[skill]!.total) < 1e-6, "\(skill)")
        }
        #expect(dressed.plan.end.xpBySkill[.endurance]! > bare.plan.end.xpBySkill[.endurance]! + 100)
        #expect(abs(dressed.plan.end.xpBySkill[.quads]! - bare.plan.end.xpBySkill[.quads]!) < 1e-6)
    }

    @Test("A day pays its planned stretches as it pays real ones: an hour in full, half an hour at half, then nothing")
    func stretchesOfOneDay() throws {
        let sessions = [
            try stretch("third", at: day(50.12), minutes: 30), try stretch("first", at: day(50.04), minutes: 50),
            try stretch("fourth", at: day(50.16), minutes: 10), try stretch("tomorrow", at: day(51), minutes: 50),
            try stretch("second", at: day(50.08), minutes: 30),
        ]
        #expect(try paidMinutes(sessions) == ["first": 50, "second": 20, "third": 5, "fourth": 0, "tomorrow": 50])
        let forecast = try XPForecast.forecast(state: try state(), sessions: sessions, horizon: day(60)).sessions
        #expect(forecast.map(\.id) == ["first", "second", "third", "fourth", "tomorrow"])
        // Each that pays less says why, and the one that pays nothing is no gap in the estimate.
        #expect(forecast.map { $0.assumptions.contains(.flexibilityEarlierThatDay) } == [false, true, true, true, false])
        #expect(forecast[3].xp == 0 && forecast[3].coverage.isComplete)
        // One horizon or another, a session is worth the same.
        let alone = try XPForecast.forecast(state: try state(), sessions: sessions, horizon: day(50.08)).sessions
        #expect(alone.map(\.xp) == forecast.prefix(2).map(\.xp))
    }

    @Test("What was stretched today counts before what is planned today, and for no other day")
    func stretchedToday() throws {
        let sessions = [try stretch("evening", at: day(50.12), minutes: 30), try stretch("tomorrow", at: day(51), minutes: 30)]
        #expect(try paidMinutes(sessions) == ["evening": 30, "tomorrow": 30])
        #expect(try paidMinutes(sessions, earlier: 50) == ["evening": 20, "tomorrow": 30])
        #expect(try paidMinutes(sessions, earlier: 90) == ["evening": 0, "tomorrow": 30])
    }

    @Test("Of two stretches for one time the one added first counts first, one not yet in the plan last, and one that is overdue before all")
    func stretchesInTheirOrder() throws {
        let time = day(50.12), midnight = day(50).addingTimeInterval(9 * 3_600)
        func turn(_ dueAt: Date, _ madeAt: Double) -> XPForecast.PlannedSession.Turn { .init(dueAt: dueAt, madeAt: day(madeAt)) }
        // Their ids say the opposite.
        let planned = [
            try stretch("a new one", at: time, minutes: 30), try stretch("b second", at: time, minutes: 30, turn: turn(time, 49)),
            try stretch("c first", at: time, minutes: 50, turn: turn(time, 48)),
        ]
        #expect(try paidMinutes(planned) == ["c first": 50, "b second": 20, "a new one": 5])
        // Due this morning: it waits at the day's end and would begin now.
        let overdue = try stretch("d overdue", at: midnight, minutes: 60, startsAt: now, turn: turn(day(49.9), 49.5))
        #expect(try paidMinutes(planned + [overdue]) == ["d overdue": 60, "c first": 15, "b second": 0, "a new one": 0])
    }

    @Test("A past day cannot be planned, ids are unique, and sessions past the horizon wait")
    func validation() throws {
        let s = try state()
        #expect(throws: XPForecast.Error.sessionBeforeState(sessionID: "old")) {
            try XPForecast.forecast(state: s, sessions: [plan("old", 49, [bench(80)])], horizon: day(60))
        }
        #expect(throws: XPForecast.Error.duplicateSessionID("a")) {
            try XPForecast.forecast(state: s, sessions: [plan("a", 51, [bench(80)]), plan("a", 52, [bench(80)])], horizon: day(60))
        }
        #expect(throws: XPForecast.Error.horizonBeforeState) {
            try XPForecast.forecast(state: s, sessions: [], horizon: day(40))
        }
        let later = try XPForecast.forecast(state: s, sessions: [plan("later", 70, [bench(80)])], horizon: day(60))
        #expect(later.sessions.isEmpty)
        #expect(later.plan.end == later.rest.end)
    }

    @Test("A missed day drops out and the Power date moves with it")
    func missedDay() throws {
        let sessions = (0..<8).map { plan("p\($0)", 51 + Double($0), [$0 % 2 == 0 ? bench(85) : squat(120)]) }
        let full = try XPForecast.forecast(state: try state(), sessions: sessions, horizon: day(60))
        // The day after the first session, that session is in the past and
        // was never done: the planner forecasts from the rest.
        let afterMiss = try XPForecast.fold(stream: history, versions: versions, asOf: day(51.5),
                                            kineticsWallet: .init(balance: 2, remainderUnits: 0)).state
        let missed = try XPForecast.forecast(state: afterMiss, sessions: Array(sessions.dropFirst()), horizon: day(60))
        #expect(missed.sessions.count == full.sessions.count - 1)
        #expect(missed.plan.end.totalLevel <= full.plan.end.totalLevel)
        let a = try #require(full.nextPowerLevel)
        let b = try #require(missed.nextPowerLevel)
        #expect(b.session.plannedAt > a.session.plannedAt || b.power < a.power || missed.plan.end.power < full.plan.end.power)
    }

    @Test("Repeats to the next level count this session's rate")
    func nextLevel() throws {
        let forecast = try XPForecast.forecast(state: try state(), sessions: [plan("push", 51, [bench(80)])], horizon: day(51))
        let session = forecast.sessions[0]
        let chest = try #require(session.nextLevels[.chest])
        #expect(chest.level == session.after.levelsBySkill[.chest]! + 1)
        let rate = session.xpBySkill[.chest]!
        #expect(chest.repeats == max(1, Int((chest.xpRemaining / rate).rounded(.up))))
        #expect(session.nextLevels[.prayer]?.repeats == nil)
    }

    @Test("The plan repeated week after week finds the next Power milestone")
    func milestone() throws {
        #expect(XPForecast.nextPowerMilestone(above: 35) == 40)
        #expect(XPForecast.nextPowerMilestone(above: 36) == 40)
        #expect(XPForecast.nextPowerMilestone(above: 40) == 45)
        let s = try state()
        let startPower = try XPForecast.forecast(state: s, sessions: [], horizon: now).start.power
        let week = [plan("push", 51, [bench(85)]), plan("legs", 53, [squat(120)])]
        let utc = Calendar(identifier: .gregorian)
        let date = try XPForecast.dateReaching(power: startPower + 1, state: s, cycle: week, cycleDays: 7, calendar: utc, maximumCycles: 52)
        let reached = try #require(date)
        #expect(reached > now)
        // Power already at the target: today, before any repeat is scored.
        #expect(try XPForecast.dateReaching(power: startPower, state: s, cycle: week, cycleDays: 7, calendar: utc, maximumCycles: 1) == now)
        #expect(try XPForecast.dateReaching(power: 99, state: s, cycle: [], cycleDays: 7, calendar: utc, maximumCycles: 4) == nil)
        #expect(try XPForecast.dateReaching(power: 99, state: s, cycle: week, cycleDays: 7, calendar: utc, maximumCycles: 2) == nil)
    }

    @Test("Repeats keep the session's local time across a clock change")
    func milestoneAcrossDaylightSaving() throws {
        var london = Calendar(identifier: .gregorian)
        london.timeZone = TimeZone(identifier: "Europe/London")!
        let iso = ISO8601DateFormatter()
        // Saturday 24 October 2026, 23:30 BST; the clocks go back that night.
        let saturday = iso.date(from: "2026-10-24T22:30:00Z")!
        let start = try XPForecast.fold(stream: [], versions: versions, asOf: saturday.addingTimeInterval(-3600),
                                        kineticsWallet: .init(balance: 0, remainderUnits: 0)).state
        let session = XPForecast.PlannedSession(
            id: "late", title: "Late push", plannedAt: saturday, scoringVersion: version.id, exercises: [bench(60)],
            bodyMassKilograms: 80, energyMultiplier: 1,
            coverage: .init(exerciseCount: 1, estimatedExerciseCount: 1, notEstimated: []))
        let firstPower = try XPForecast.forecast(state: start, sessions: [session], horizon: saturday).plan.end.power
        let date = try #require(try XPForecast.dateReaching(power: firstPower + 1, state: start, cycle: [session],
                                                            cycleDays: 7, calendar: london, maximumCycles: 104))
        let parts = london.dateComponents([.weekday, .hour, .minute], from: date)
        #expect(parts.weekday == 7)
        #expect(parts.hour == 23 && parts.minute == 30)
    }

    @Test("Session ids that prefix one another still order safely at one instant")
    func prefixIDs() throws {
        let run = XPForecast.PlannedActivity(key: "a0", title: "Running", baseXPBySkill: [.endurance: 300])
        let forecast = try XPForecast.forecast(state: try state(),
                                               sessions: [plan("s1", 51, [bench(80)], activities: [run]), plan("s10", 51, [squat(110)])],
                                               horizon: day(52))
        #expect(forecast.sessions.map(\.id) == ["s1", "s10"])
        #expect(throws: XPForecast.Error.invalidSessionID("bad\u{1}id")) {
            try XPForecast.forecast(state: try state(), sessions: [plan("bad\u{1}id", 51, [bench(80)])], horizon: day(52))
        }
    }

    @Test("Two exercises with one id throw instead of crashing")
    func duplicateExercise() throws {
        #expect(throws: XPForecast.Error.duplicateExerciseID(sessionID: "d", exerciseID: "bench")) {
            try XPForecast.forecast(state: try state(), sessions: [plan("d", 51, [bench(80), bench(70)])], horizon: day(52))
        }
    }

    @Test("A real session still waiting on Energy counts at the assumed tier, and says so")
    func pendingEnergy() throws {
        let pending = ProjectionEntry.workout(WorkoutEntry(id: "recent", occurredAt: day(49.5), scoringVersion: version.id,
                                                           exercises: [bench(90)], energyMultiplier: nil, bodyMassKilograms: 80, deleted: false))
        let strict = try XPForecast.fold(stream: history + [pending], versions: versions, asOf: now,
                                         kineticsWallet: .init(balance: 0, remainderUnits: 0)).state
        let assumed = try XPForecast.fold(stream: history + [pending], versions: versions, asOf: now,
                                          kineticsWallet: .init(balance: 0, remainderUnits: 0), pendingEnergyMultiplier: 1).state
        #expect(!strict.assumedPendingEnergy)
        #expect(assumed.assumedPendingEnergy)
        let a = try strict.accumulator.totals(evaluateDecayThrough: now)[.chest]!.total
        let b = try assumed.accumulator.totals(evaluateDecayThrough: now)[.chest]!.total
        #expect(b > a)
    }

    @Test("An Atrophy pause that is on holds in both scenarios to the horizon")
    func pause() throws {
        let horizon = day(120)
        let raw = [SkillDecay.PauseInterval(start: day(49), end: nil)]
        let pauses = XPForecast.decayPauses(raw: raw, rules: .default, through: horizon)
        let paused = try XPForecast.fold(stream: history, versions: versions, decayPauses: pauses, asOf: now,
                                         kineticsWallet: .init(balance: 0, remainderUnits: 0)).state
        let cutAtNow = try XPForecast.fold(stream: history, versions: versions,
                                           decayPauses: XPForecast.decayPauses(raw: raw, rules: .default, through: now),
                                           asOf: now, kineticsWallet: .init(balance: 0, remainderUnits: 0)).state
        let held = try XPForecast.forecast(state: paused, sessions: [], horizon: horizon)
        let lapsed = try XPForecast.forecast(state: cutAtNow, sessions: [], horizon: horizon)
        #expect(held.rest.atrophy < lapsed.rest.atrophy)
        #expect(held.start == lapsed.start)
        let replayed = try Projection.replay(stream: history, versions: versions, evaluateDecayThrough: horizon, decayPauses: pauses).totals
        #expect(abs(held.rest.end.xpBySkill[.chest]! - replayed[.chest]!.total) < 1e-6)
    }

    @Test("Inside the grace period nothing decays; past it, Atrophy starts")
    func grace() throws {
        // Chest was last fed on day 38.5; lifting grace is 21 days.
        let inside = try XPForecast.forecast(state: try state(), sessions: [], horizon: day(59))
        let past = try XPForecast.forecast(state: try state(), sessions: [], horizon: day(62))
        #expect(inside.rest.atrophyBySkill[.chest] == nil)
        #expect((past.rest.atrophyBySkill[.chest] ?? 0) > 0)
    }

    @Test("Folding reads the standing at past checkpoints for \"so far\"")
    func checkpoints() throws {
        let (folded, standings) = try XPForecast.fold(stream: history, versions: versions, asOf: now,
                                                      kineticsWallet: .init(balance: 0, remainderUnits: 0), checkpoints: [day(10), day(30)])
        let early = try Projection.replay(stream: history.filter { if case .workout(let w) = $0 { return w.occurredAt <= day(10) }; return false },
                                          versions: versions, evaluateDecayThrough: day(10)).totals
        #expect(standings[day(10)]!.xpBySkill[.chest]! == early[.chest]!.total)
        #expect(standings[day(30)]!.totalLevel >= standings[day(10)]!.totalLevel)
        #expect(folded.asOf == now)
    }

    @Test("A partly estimated session never reads as complete")
    func coverage() {
        let partial = XPForecast.Coverage(exerciseCount: 6, estimatedExerciseCount: 5,
                                          notEstimated: [.init(exerciseTitle: "Plank", reason: "Timed work is not estimated.")])
        #expect(!partial.isComplete)
        #expect(partial.isEstimatedAtAll)
        #expect(partial.notEstimatedExerciseCount == 1)
        let oneSet = XPForecast.Coverage(exerciseCount: 2, estimatedExerciseCount: 2,
                                         notEstimated: [.init(exerciseTitle: "Bench", reason: "No weight planned.", sourceExerciseIndex: 0, sourceSetIndex: 2)])
        #expect(!oneSet.isComplete)
        #expect(XPForecastText.exercises(6, coverage: .init(partial)) == "5 of 6 estimated")
        #expect(XPForecastText.exercises(2, coverage: .init(oneSet)) == "2 exercises · partly estimated", "never \"2 of 2\"")
        #expect(!XPForecast.Coverage(exerciseCount: 0, estimatedExerciseCount: 0, notEstimated: []).isComplete)
    }

    @Test("A not-estimated payload from before kinds existed still decodes, and a new one carries its kind")
    func notEstimatedPayloadCompatibility() throws {
        let old = Data(#"{"exerciseTitle":"Bench","reason":"No positive weight was logged for a weighted exercise.","exerciseIndex":0,"setIndex":2}"#.utf8)
        let decoded = try JSONDecoder().decode(XPForecastNotEstimatedPayload.self, from: old)
        #expect(decoded.kind == nil)
        #expect(decoded.setIndices == nil)
        #expect(decoded.notEstimatedKind == nil)
        let coverage = XPForecast.Coverage(
            exerciseCount: 1, estimatedExerciseCount: 0,
            notEstimated: [.init(exerciseTitle: "Bench", reason: "No weight yet", sourceExerciseIndex: 0, kind: .noWeight, setIndices: [0, 1])])
        let roundTrip = try JSONDecoder().decode(
            XPForecastCoveragePayload.self, from: JSONEncoder().encode(XPForecastCoveragePayload(coverage)))
        #expect(roundTrip.notEstimated.first?.notEstimatedKind == .noWeight)
        #expect(roundTrip.notEstimated.first?.setIndices == [0, 1])
        #expect(XPForecast.NotEstimated.Kind.noWeight.shortLine == "No weight yet")
    }

    @Test("The notice names each unweighed exercise once, links it to its editor, and keeps other gaps on their own line")
    func gapNotice() {
        func set(_ exercise: Int, _ index: Int) -> XPForecastPlannedSetPayload {
            .init(exerciseIndex: exercise, setIndex: index, weightKilograms: 0, repetitions: 8, kind: "normal", xp: 0, isScored: false, message: nil)
        }
        let exercises = [
            XPForecastExercisePayload(exerciseID: "BENCH", title: "Bench", xp: 0, skills: [], sets: [set(0, 0), set(0, 1)], previous: nil),
            XPForecastExercisePayload(exerciseID: "OHP", title: "Press", xp: 0, skills: [], sets: [set(1, 0)], previous: nil)
        ]
        let coverage = XPForecastCoveragePayload(exerciseCount: 4, estimatedExerciseCount: 0, isComplete: false, notEstimated: [
            .init(exerciseTitle: "Bench", reason: "No weight yet", exerciseIndex: 0, setIndex: nil, kind: "noWeight", setIndices: [0, 1]),
            .init(exerciseTitle: "Press", reason: "No weight yet", exerciseIndex: 1, setIndex: nil, kind: "noWeight", setIndices: [0]),
            .init(exerciseTitle: "Cable Thing", reason: "x", exerciseIndex: 2, setIndex: nil, kind: "customExercise"),
            .init(exerciseTitle: "Plank", reason: "Timed work is not estimated.", exerciseIndex: 3, setIndex: nil)
        ])
        let notice = XPForecastGapNotice(coverage: coverage, exercises: exercises)
        #expect(notice.heading == "UNWEIGHED")
        #expect(notice.unweighed.map(\.title) == ["Bench", "Press"])
        #expect(notice.unweighed.map(\.exerciseID) == ["BENCH", "OHP"])
        #expect(notice.others.map(\.line) == ["Not yet known to the road", "Timed work is not estimated."])

        // The page behind a row stays open while its change is saved, so the
        // row after it must not take its place.
        let benchWeighed = XPForecastCoveragePayload(exerciseCount: 4, estimatedExerciseCount: 1, isComplete: false,
                                                     notEstimated: Array(coverage.notEstimated.dropFirst()))
        let left = XPForecastGapNotice(coverage: benchWeighed, exercises: exercises)
        #expect(left.unweighed.map(\.title) == ["Press"])
        #expect(left.unweighed.map(\.id) == notice.unweighed.dropFirst().map(\.id))
        #expect(Set((notice.unweighed + notice.others).map(\.id)).count == 4)

        // An older server sends one entry per set and no kind: one line, never one per set.
        let legacy = XPForecastCoveragePayload(exerciseCount: 1, estimatedExerciseCount: 0, isComplete: false, notEstimated: (0..<4).map {
            .init(exerciseTitle: "Bench", reason: "No positive weight was logged for a weighted exercise.", exerciseIndex: 0, setIndex: $0)
        })
        let old = XPForecastGapNotice(coverage: legacy, exercises: [])
        #expect(old.others.count == 1)
        #expect(old.heading == "NOT ESTIMATED")
    }
}

@Suite("XP forecast calendar")
struct XPForecastCalendarTests {
    let calendar = XPForecastCalendar(timeZone: TimeZone(identifier: "Europe/London")!)
    // Wednesday 7 October 2026, 09:00 London.
    let today = ISO8601DateFormatter().date(from: "2026-10-07T08:00:00Z")!

    @Test("Weeks run Monday to Sunday and page by whole weeks")
    func weeks() {
        let week = calendar.week(containing: today)
        #expect(week.map(\.day) == [5, 6, 7, 8, 9, 10, 11])
        #expect(calendar.weekLabel(week, today: today) == "This week · 5–11 Oct")
        #expect(calendar.weekLabel(calendar.week(containing: today, offset: 1), today: today) == "Next week · 12–18 Oct")
        #expect(calendar.weekLabel(calendar.week(containing: today, offset: -1), today: today) == "Last week · 28 Sep – 4 Oct")
        #expect(calendar.weekLabel(calendar.week(containing: today, offset: 3), today: today) == "26 Oct – 1 Nov")
        #expect(calendar.weekOffset(of: week[6].start, from: today) == 0)
        #expect(calendar.shortWeekday(week[0]) == "Mon")
        #expect(calendar.dayTitle(week[2]) == "Wednesday 7")
    }

    @Test("The clocks going back leave a seven-day week with whole local days")
    func daylightSaving() {
        // British Summer Time ends on Sunday 25 October 2026.
        let week = calendar.week(containing: today, offset: 2)
        #expect(week.map(\.day) == [19, 20, 21, 22, 23, 24, 25])
        #expect(calendar.end(of: week[6]).timeIntervalSince(week[6].start) == 25 * 3600)
        #expect(calendar.week(containing: today, offset: 3).first?.day == 26)
    }

    @Test("A day ends as the next one starts, also where the clocks go forward at midnight")
    func clocksForwardAtMidnight() throws {
        // In Santiago, Sunday 6 September 2026 starts at 01:00.
        let santiago = XPForecastCalendar(timeZone: try #require(TimeZone(identifier: "America/Santiago")))
        let noon = try #require(ISO8601DateFormatter().date(from: "2026-09-06T15:00:00Z"))
        let days = [-1.0, 0, 1].map { santiago.day(containing: noon.addingTimeInterval($0 * 86_400)) }
        try #require(days[2].start.timeIntervalSince(days[1].start) == 23 * 3_600)
        #expect(santiago.end(of: days[0]) == days[1].start)
        #expect(santiago.end(of: days[1]) == days[2].start)
    }

    @Test("Months page by calendar month")
    func months() {
        #expect(calendar.month(containing: today).count == 31)
        #expect(calendar.month(containing: today, offset: 1).count == 30)
        #expect(calendar.monthLabel(calendar.month(containing: today), today: today) == "This month · October 2026")
        #expect(calendar.monthLabel(calendar.month(containing: today, offset: 2), today: today) == "December 2026")
    }

    @Test("Only today and later can be planned; done days show actuals")
    func states() {
        let week = calendar.week(containing: today)
        #expect(!calendar.canPlan(week[1], today: today))
        #expect(calendar.canPlan(week[2], today: today))
        #expect(calendar.state(of: week[0], today: today, hasActual: true, plannedCount: 1) == .done)
        #expect(calendar.state(of: week[1], today: today, hasActual: false, plannedCount: 1) == .past)
        #expect(calendar.state(of: week[1], today: today, hasActual: false, plannedCount: 0, missedCount: 1) == .missed)
        #expect(calendar.state(of: week[0], today: today, hasActual: true, plannedCount: 0, missedCount: 1) == .done)
        #expect(calendar.state(of: week[2], today: today, hasActual: false, plannedCount: 0) == .free)
        #expect(calendar.state(of: week[3], today: today, hasActual: false, plannedCount: 2) == .planned)
        #expect(calendar.isToday(week[2], today: today))
    }

    @Test("Today is done once something finished on it and nothing is still ahead")
    func doneNeedsNothingAhead() {
        let day = calendar.week(containing: today)[2]
        func state(hasActual: Bool, plannedCount: Int) -> XPForecastCalendar.DayState {
            calendar.state(of: day, today: today, hasActual: hasActual, plannedCount: plannedCount)
        }
        #expect(state(hasActual: true, plannedCount: 0) == .done)
        #expect(state(hasActual: true, plannedCount: 1) == .planned)
        #expect(state(hasActual: false, plannedCount: 1) == .planned)
        #expect(state(hasActual: false, plannedCount: 0) == .free)
    }
}
