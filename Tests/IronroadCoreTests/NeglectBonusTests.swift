import Foundation
import Testing

@testable import IronroadCore

/// The neglect bonus, carried by `ScoringVersion.v8` (registered, not yet
/// current). `ironroad-app-spec.md`, *Bonus XP events*: "Any muscle group more
/// than 10 levels below your lifting average earns at the `P` of that average
/// rather than its own, until it closes the gap." The average and the gap read
/// earned XP only (*The earned / granted ledger*).
///
/// `P` here is coefficient 9, so `P(L) = 1 + 9 × (L / 99)² = (1089 + L²) / 1089`:
/// every expected figure below is worked by hand from that fraction.

private let sessionDate = Date(timeIntervalSince1970: 2_000_000_000)

private func earned(_ level: Int, _ skill: Skill) -> SkillTotals {
    SkillTotals(skill: skill, earned: Double(LevelCurve.xp(forLevel: level)), granted: 0)
}

/// Quads at one earned level and the other ten lifting skills at `others`, in
/// `Skill.lifting` order.
private func standing(quads: Int, others: [Int]) -> [Skill: SkillTotals] {
    let ten = Skill.lifting.filter { $0 != .quads }
    precondition(others.count == ten.count)
    var totals: [Skill: SkillTotals] = [.quads: earned(quads, .quads)]
    for (skill, level) in zip(ten, others) { totals[skill] = earned(level, skill) }
    return totals
}

private func ten(at level: Int) -> [Int] { Array(repeating: level, count: 10) }

private extension SkillTotals {
    /// The same earned XP with XP from anywhere else on top.
    func adding(granted: Double = 0, decayed: Double = 0, muscleMemory: Double = 0) -> SkillTotals {
        SkillTotals(skill: skill, earned: earned, granted: self.granted + granted,
                    decayed: self.decayed + decayed, muscleMemory: self.muscleMemory + muscleMemory)
    }
}

/// 1,000 base XP into every skill, so a skill's XP is 1,000 × its multiplier.
private func graded(_ totals: [Skill: SkillTotals], _ version: ScoringVersion = .v8) throws -> WorkoutScoring.GradedAward {
    try WorkoutScoring.grade(
        baseXPBySkill: Dictionary(uniqueKeysWithValues: Skill.allCases.map { ($0, 1_000) }),
        version: version, totalsBefore: totals
    )
}

private func close(_ actual: Double?, _ expected: Double, tolerance: Double = 1e-6,
                   sourceLocation: SourceLocation = #_sourceLocation) {
    #expect(actual.map { abs($0 - expected) <= tolerance } == true,
            "Expected \(expected), got \(String(describing: actual))", sourceLocation: sourceLocation)
}

/// `P` at a level (or a mean of levels) as a fraction, independent of the code
/// under test.
private func p(_ level: Double) -> Double { (1_089 + level * level) / 1_089 }

@Suite("Neglect bonus (v8)")
struct NeglectBonusTests {

    @Test("Against an average of 90 the catch-up is 3.42× from 40, 1.96× from 60 and 5.36× from 25")
    func workedTable() throws {
        // Each row's eleven levels sum to 990, the skill left behind included.
        let rows: [(quads: Int, others: [Int], own: Double, catchUp: Double)] = [
            (40, ten(at: 95), 2.469238, 3.417255),                                                    // 2689 and 9189 over 1089
            (60, ten(at: 93), 4.305785, 1.959693),                                                    // 4689 and 9189 over 1089
            (25, Array(repeating: 96, count: 5) + Array(repeating: 97, count: 5), 1.573921, 5.361144) // 1714 and 9189 over 1089
        ]
        for row in rows {
            let totals = standing(quads: row.quads, others: row.others)
            let before = try graded(totals, .v7)
            let after = try graded(totals)
            close(before.multiplierBySkill[.quads], row.own)
            close(after.multiplierBySkill[.quads], 8.438017)
            close(after.progressionBeforeEnergy[.quads]! / before.progressionBeforeEnergy[.quads]!, row.catchUp)
            #expect(after.neglect == .init(liftingAverage: 90, skillsAtAverage: [.quads]))
            // Nobody else moved, and the credited XP is the base times the figure above.
            for skill in Skill.allCases where skill != .quads {
                #expect(after.multiplierBySkill[skill] == before.multiplierBySkill[skill], "\(skill)")
            }
            close(after.progressionBeforeEnergy[.quads], 8_438.016529)
        }
    }

    @Test("Exactly ten levels below the average is not neglect; a fraction of a level more is")
    func boundary() throws {
        // (10 × 50 + 39) / 11 = 49.0, so quads are exactly 10 below.
        let atTheLine = try graded(standing(quads: 39, others: ten(at: 50)))
        #expect(atTheLine.neglect == .init(liftingAverage: 49, skillsAtAverage: []))
        close(atTheLine.multiplierBySkill[.quads], 2.396694)

        // One more level among the other ten: 540 / 11 = 49.0909…, so quads are
        // 10.0909… below. Rounded to a whole level the average would still be
        // 49 and the gap still 10.
        let overTheLine = try graded(standing(quads: 39, others: Array(repeating: 50, count: 9) + [51]))
        #expect(overTheLine.neglect == .init(liftingAverage: 540.0 / 11, skillsAtAverage: [.quads]))
        close(overTheLine.multiplierBySkill[.quads], 3.212964) // 1 + 9 × (540/11/99)²

        // One fewer: 538 / 11 = 48.909…, 9.909… below.
        let insideTheLine = try graded(standing(quads: 39, others: Array(repeating: 50, count: 9) + [49]))
        #expect(insideTheLine.neglect?.skillsAtAverage == [])
        close(insideTheLine.multiplierBySkill[.quads], 2.396694)
    }

    @Test("Lamps, Atrophy and muscle memory move neither the average nor the gap")
    func readsEarnedXPOnly() throws {
        let atTheLine = standing(quads: 39, others: ten(at: 50))
        let overTheLine = standing(quads: 39, others: Array(repeating: 50, count: 9) + [51])
        // Enough to change the displayed level of whichever side it lands on.
        let changes: [(String, (SkillTotals, Double) -> SkillTotals)] = [
            ("lamps", { $0.adding(granted: $1) }),
            ("Atrophy", { $0.adding(decayed: $1) }),
            ("muscle memory", { $0.adding(muscleMemory: $1) })
        ]
        for (name, change) in changes {
            // On the other ten: 60,000 XP moves level 50 by four levels or more.
            func onTheOthers(_ totals: [Skill: SkillTotals]) -> [Skill: SkillTotals] {
                totals.mapValues { $0.skill == .quads ? $0 : change($0, 60_000) }
            }
            #expect(onTheOthers(atTheLine)[.chest]!.level != 50, "\(name)")
            #expect(try graded(onTheOthers(atTheLine)).neglect == .init(liftingAverage: 49, skillsAtAverage: []), "\(name)")
            let owed = try graded(onTheOthers(overTheLine))
            #expect(owed.neglect == .init(liftingAverage: 540.0 / 11, skillsAtAverage: [.quads]), "\(name)")
            close(owed.multiplierBySkill[.quads], 3.212964)

            // On quads: 5,000 XP moves level 39 by a level or two.
            func onQuads(_ totals: [Skill: SkillTotals]) -> [Skill: SkillTotals] {
                totals.mapValues { $0.skill == .quads ? change($0, 5_000) : $0 }
            }
            let quads = onQuads(atTheLine)[.quads]!
            #expect(quads.level != 39, "\(name)")
            let notOwed = try graded(onQuads(atTheLine))
            #expect(notOwed.neglect == .init(liftingAverage: 49, skillsAtAverage: []), "\(name)")
            // Its own `P` still follows the displayed level, as it always has.
            close(notOwed.multiplierBySkill[.quads], p(Double(quads.level)))
            let stillOwed = try graded(onQuads(overTheLine))
            #expect(stillOwed.neglect == .init(liftingAverage: 540.0 / 11, skillsAtAverage: [.quads]), "\(name)")
            close(stillOwed.multiplierBySkill[.quads], 3.212964)
        }
    }

    @Test("A skill's own P is never reduced to the average's")
    func ownMultiplierIsAFloor() throws {
        // Quads earned level 20 and then a lamp carried them to 70, past an
        // earned average of 520 / 11 = 47.27: neglected on earned XP, but
        // already paid better than the average would pay.
        let lamp = Double(LevelCurve.xp(forLevel: 70) - LevelCurve.xp(forLevel: 20))
        var totals = standing(quads: 20, others: ten(at: 50))
        totals[.quads] = totals[.quads]!.adding(granted: lamp)
        #expect(totals[.quads]!.level == 70)
        let award = try graded(totals)
        close(award.multiplierBySkill[.quads], 5.499541) // (1089 + 4900) / 1089
        #expect(award.neglect == .init(liftingAverage: 520.0 / 11, skillsAtAverage: []))

        for quads in stride(from: 1, through: 99, by: 7) {
            for others in stride(from: 1, through: 99, by: 14) {
                for lamp in [0.0, 30_000, 3_000_000] {
                    var totals = standing(quads: quads, others: ten(at: others))
                    totals[.quads] = totals[.quads]!.adding(granted: lamp)
                    let before = try graded(totals, .v7), after = try graded(totals)
                    for skill in Skill.allCases {
                        #expect(after.multiplierBySkill[skill]! >= before.multiplierBySkill[skill]!,
                                "\(skill) at \(quads) against \(others) with \(lamp)")
                    }
                }
            }
        }
    }

    @Test("Every neglected skill earns at the same average, not only the furthest behind")
    func severalAtOnce() throws {
        // (9 × 60 + 20 + 30) / 11 = 590 / 11 = 53.636…
        var totals = standing(quads: 20, others: ten(at: 60))
        totals[.calves] = earned(30, .calves)
        let award = try graded(totals)
        #expect(award.neglect == .init(liftingAverage: 590.0 / 11, skillsAtAverage: [.quads, .calves]))
        close(award.multiplierBySkill[.quads], 3.641744) // 1 + 9 × (590/11/99)²
        close(award.multiplierBySkill[.calves], 3.641744)
        close(award.multiplierBySkill[.chest], 4.305785)
    }

    @Test("A brand-new account is graded exactly as it was")
    func brandNewAccount() throws {
        let noRows: [Skill: SkillTotals] = [:]
        let emptyRows = Dictionary(uniqueKeysWithValues: Skill.allCases.map { ($0, earned(1, $0)) })
        for totals in [noRows, emptyRows] {
            let before = try graded(totals, .v7), after = try graded(totals)
            #expect(after.multiplierBySkill == before.multiplierBySkill)
            #expect(after.progressionBeforeEnergy == before.progressionBeforeEnergy)
            #expect(after.rawMuscleMemoryBonus == before.rawMuscleMemoryBonus)
            #expect(after.neglect == .init(liftingAverage: 1, skillsAtAverage: []))
        }
    }

    @Test("Cardio, Flexibility and Prayer neither shape the average nor borrow it")
    func liftingSkillsOnly() throws {
        let others: [Skill] = [.endurance, .conditioning, .flexibility, .prayer]
        // Level 1 against a lifting average of 50, and level 99 beside it.
        for level in [1, 99] {
            var totals = standing(quads: 50, others: ten(at: 50))
            for skill in others { totals[skill] = earned(level, skill) }
            let before = try graded(totals, .v7), after = try graded(totals)
            #expect(after.multiplierBySkill == before.multiplierBySkill)
            #expect(after.progressionBeforeEnergy == before.progressionBeforeEnergy)
            #expect(after.neglect == .init(liftingAverage: 50, skillsAtAverage: []))
        }
    }

    @Test("v1 to v7 grade a neglected skill at its own P, and name no average",
          arguments: [ScoringVersion.v1, .v2, .v3, .v4, .v5, .v6, .v7])
    func earlierVersionsAreFrozen(_ version: ScoringVersion) throws {
        let totals = standing(quads: 40, others: ten(at: 95))
        let award = try graded(totals, version)
        for skill in Skill.allCases {
            let level = totals[skill]?.level ?? 1
            // The formula as it was before v8 existed, to the bit.
            let own = version.skillsTakingLevelMultiplier.contains(skill)
                ? 1 + version.levelMultiplierCoefficient * pow(Double(level) / 99, 2) : 1
            #expect(award.multiplierBySkill[skill] == own, "v\(version.id) \(skill)")
            #expect(award.progressionBeforeEnergy[skill] == 1_000 * own, "v\(version.id) \(skill)")
        }
        #expect(award.neglect == nil)
        #expect(version.neglect == nil)
    }

    // MARK: - Through a real session

    /// The other ten lifting skills at `others` and quads at `quads`, set by an
    /// award under v1, whose multiplier is always 1.
    private func history(quads: Int, others: Int) -> ProjectionEntry {
        .derivedAward(DerivedAwardEntry(
            id: "history", occurredAt: sessionDate, scoringVersion: ScoringVersion.v1.id,
            xpBySkill: standing(quads: quads, others: ten(at: others)).mapValues(\.earned), source: "test"
        ))
    }

    private func squats(_ count: Int) -> LiftingXP.Exercise {
        .init(id: "squat", sets: Array(repeating: .init(weightKilograms: 100, repetitions: 5, kind: .normal), count: count),
              attribution: [.init(skill: .quads, share: 1)])
    }

    private func session(_ id: String, day: Double, sets: Int, _ version: ScoringVersion = .v8) -> ProjectionEntry {
        .workout(WorkoutEntry(id: id, occurredAt: sessionDate.addingTimeInterval(day * 86_400), scoringVersion: version.id,
                              exercises: [squats(sets)], energyMultiplier: 1, bodyMassKilograms: 80, deleted: false))
    }

    private func replay(_ stream: [ProjectionEntry]) throws -> ProjectionState {
        try Projection.replay(stream: stream, versions: ScoringVersion.registry,
                              evaluateDecayThrough: sessionDate.addingTimeInterval(5 * 86_400))
    }

    @Test("A session that carries a muscle over the line keeps one rate to its last set; the next pays its own")
    func crossingTheLineMidSession() throws {
        // (10 × 30 + 18) / 11 = 28.909…, 10.909… above quads. The first set
        // alone lifts quads past level 20, inside ten of the average.
        let stream = [history(quads: 18, others: 30)]
        let state = try replay(stream + [session("over", day: 1, sets: 4), session("next", day: 2, sets: 4)])
        let plain = try replay(stream + [session("over", day: 1, sets: 4, .v7)])

        let sets = state.setXP.filter { $0.workoutID == "over" }.map(\.xp)
        let plainSets = plain.setXP.filter { $0.workoutID == "over" }.map(\.xp)
        #expect(sets.count == 4 && plainSets.count == 4)
        #expect(LevelCurve.level(forXP: LevelCurve.xp(forLevel: 18) + Int(sets[0])) >= 20)
        for (set, own) in zip(sets, plainSets) { close(set / own, p(318.0 / 11) / p(18)) }

        // One skill, so XP over base is the session's multiplier.
        func multiplier(_ id: String) throws -> Double {
            let xp = try #require(state.xpEvents.first { $0.workoutID == id && $0.skill == .quads }).xp
            return xp / (try #require(state.baseAwards.first { $0.workoutID == id }?.baseXPBeforeP))
        }
        close(try multiplier("over"), p(318.0 / 11))
        let levelAfter = SkillTotals.level(forTotal: Double(LevelCurve.xp(forLevel: 18)) + sets.reduce(0, +))
        close(try multiplier("next"), p(Double(levelAfter)))
    }

    @Test("A workout's calculation reports the average it was graded at")
    func calculationCarriesTheReason() throws {
        let totals = standing(quads: 40, others: ten(at: 95))
        let v8 = try WorkoutScoring.calculate(exercises: [squats(2)], at: sessionDate, version: .v8,
                                              totalsBefore: totals, bodyMassKilograms: 80)
        let v7 = try WorkoutScoring.calculate(exercises: [squats(2)], at: sessionDate, version: .v7,
                                              totalsBefore: totals, bodyMassKilograms: 80)
        #expect(v8.neglect == .init(liftingAverage: 90, skillsAtAverage: [.quads]))
        #expect(v7.neglect == nil)
        // The session itself, its base and its records are the same.
        #expect(v8.unmodified == v7.unmodified)
        #expect(v8.baseBeforeP == v7.baseBeforeP)
        close(v8.progressionBeforeEnergy.xpBySkill[.quads]! / v7.progressionBeforeEnergy.xpBySkill[.quads]!, 3.417255)
    }

    @Test("An activity that feeds a neglected leg skill takes the average's P for it, and only for it")
    func activityAward() throws {
        let state = try replay([history(quads: 40, others: 95), .derivedAward(DerivedAwardEntry(
            id: "ride", occurredAt: sessionDate.addingTimeInterval(86_400), scoringVersion: ScoringVersion.v8.id,
            xpBySkill: [.quads: 500, .hamstrings: 500, .endurance: 500], source: "activity"
        ))])
        let xp = Dictionary(uniqueKeysWithValues: state.xpEvents.filter { $0.workoutID == "ride" }.map { ($0.skill, $0.xp) })
        close(xp[.quads], 500 * 9_189 / 1_089)       // P(90)
        close(xp[.hamstrings], 500 * 10_114 / 1_089) // P(95), its own
        close(xp[.endurance], 500 * 1_090 / 1_089)   // P(1), its own
    }

    @Test("A forecast, and the phone's own what-if, promise what the award then pays")
    func forecastMatchesTheAward() throws {
        let past = [history(quads: 40, others: 95)]
        let plannedAt = sessionDate.addingTimeInterval(86_400)
        let planned = XPForecast.PlannedSession(
            id: "legs", title: "Legs", plannedAt: plannedAt, scoringVersion: ScoringVersion.v8.id,
            exercises: [squats(4)], bodyMassKilograms: 80, energyMultiplier: 1,
            coverage: .init(exerciseCount: 1, estimatedExerciseCount: 1, notEstimated: [])
        )
        let state = try XPForecast.fold(stream: past, versions: ScoringVersion.registry, asOf: sessionDate,
                                        kineticsWallet: .init(balance: 0, remainderUnits: 0)).state
        let forecast = try XPForecast.forecast(state: state, sessions: [planned], horizon: plannedAt)
        let award = try #require(try replay(past + [session("legs", day: 1, sets: 4)])
            .xpEvents.first { $0.workoutID == "legs" }).xp

        close(forecast.sessions[0].xp, award)
        close(forecast.sessions[0].exercises.reduce(0) { $0 + $1.xp }, award)
        let whatIf = XPForecastScoringContextPayload(
            session: planned, totalsBefore: try state.accumulator.totals(evaluateDecayThrough: plannedAt), rollingBests: [:])
        close(try whatIf.creditedXP().total, award)
        // Not the same promise v7 would make.
        let plain = try #require(try replay(past + [session("legs", day: 1, sets: 4, .v7)])
            .xpEvents.first { $0.workoutID == "legs" }).xp
        close(award / plain, 3.417255)
    }
}
