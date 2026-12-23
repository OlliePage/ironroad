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
            #expect(after.neglect == .init(liftingAverage: 90, baseXPAtAverage: [.quads: 1_000]))
            // Nobody else moved, and the credited XP is the base times the figure above.
            for skill in Skill.allCases where skill != .quads {
                #expect(after.multiplierBySkill[skill] == before.multiplierBySkill[skill], "\(skill)")
            }
            close(after.progressionBeforeEnergy[.quads], 8_438.016529)
        }
    }

    @Test("Version 9 lends the average's own smaller bonus, on a quarter of the XP")
    func gearLedCatchUp() throws {
        let result = try graded(standing(quads: 40, others: ten(at: 95)), .v9)
        #expect(result.neglect == .init(liftingAverage: 90, baseXPAtAverage: [.quads: 250]))
        close(result.multiplierBySkill[.quads], 4.305785) // 1 + 4 × (90/99)²
        close(result.progressionBeforeEnergy[.quads], 1_076.446281)
    }

    @Test("Exactly ten levels below the average is not neglect; a fraction of a level more is")
    func boundary() throws {
        // (10 × 50 + 39) / 11 = 49.0, so quads are exactly 10 below.
        let atTheLine = try graded(standing(quads: 39, others: ten(at: 50)))
        #expect(atTheLine.neglect == .init(liftingAverage: 49, baseXPAtAverage: [:]))
        close(atTheLine.multiplierBySkill[.quads], 2.396694)

        // One more level among the other ten: 540 / 11 = 49.0909…, so quads are
        // 10.0909… below. Rounded to a whole level the average would still be
        // 49 and the gap still 10.
        let overTheLine = try graded(standing(quads: 39, others: Array(repeating: 50, count: 9) + [51]))
        #expect(overTheLine.neglect == .init(liftingAverage: 540.0 / 11, baseXPAtAverage: [.quads: 1_000]))
        close(overTheLine.multiplierBySkill[.quads], 3.212964) // 1 + 9 × (540/11/99)²

        // One fewer: 538 / 11 = 48.909…, 9.909… below.
        let insideTheLine = try graded(standing(quads: 39, others: Array(repeating: 50, count: 9) + [49]))
        #expect(insideTheLine.neglect?.baseXPAtAverage == [:])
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
            #expect(try graded(onTheOthers(atTheLine)).neglect == .init(liftingAverage: 49, baseXPAtAverage: [:]), "\(name)")
            let owed = try graded(onTheOthers(overTheLine))
            #expect(owed.neglect == .init(liftingAverage: 540.0 / 11, baseXPAtAverage: [.quads: 1_000]), "\(name)")
            close(owed.multiplierBySkill[.quads], 3.212964)

            // On quads: 5,000 XP moves level 39 by a level or two.
            func onQuads(_ totals: [Skill: SkillTotals]) -> [Skill: SkillTotals] {
                totals.mapValues { $0.skill == .quads ? change($0, 5_000) : $0 }
            }
            let quads = onQuads(atTheLine)[.quads]!
            #expect(quads.level != 39, "\(name)")
            let notOwed = try graded(onQuads(atTheLine))
            #expect(notOwed.neglect == .init(liftingAverage: 49, baseXPAtAverage: [:]), "\(name)")
            // Its own `P` still follows the displayed level, as it always has.
            close(notOwed.multiplierBySkill[.quads], p(Double(quads.level)))
            let stillOwed = try graded(onQuads(overTheLine))
            #expect(stillOwed.neglect == .init(liftingAverage: 540.0 / 11, baseXPAtAverage: [.quads: 1_000]), "\(name)")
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
        #expect(award.neglect == .init(liftingAverage: 520.0 / 11, baseXPAtAverage: [:]))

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
        #expect(award.neglect == .init(liftingAverage: 590.0 / 11, baseXPAtAverage: [.quads: 1_000, .calves: 1_000]))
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
            #expect(after.neglect == .init(liftingAverage: 1, baseXPAtAverage: [:]))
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
            #expect(after.neglect == .init(liftingAverage: 50, baseXPAtAverage: [:]))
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

    // MARK: - What the skill page says

    @Test("The skill page says how much more a neglected muscle earns and when it stops")
    func skillPageRow() {
        #expect(NeglectBonus.activeEffect(for: .quads, totals: standing(quads: 40, others: ten(at: 95)), version: .v8) == .init(
            id: "neglect:quads", title: "Neglect bonus",
            detail: "+242% Quads XP from lifting until it is within 10 levels of your lifting average",
            sourceKind: "bonus", effectKind: "neglect_xp_multiplier", expiresAt: nil
        ))
        // `workedTable`'s other two rows, 1.96× and 5.36×.
        for (quads, others, percentage) in [
            (60, ten(at: 93), "+96%"), (25, Array(repeating: 96, count: 5) + Array(repeating: 97, count: 5), "+436%")
        ] {
            let row = NeglectBonus.activeEffect(for: .quads, totals: standing(quads: quads, others: others), version: .v8)
            #expect(row?.detail.hasPrefix("\(percentage) Quads XP") == true, "\(String(describing: row?.detail))")
        }
        // Quads earned level 39 against an average of 540 / 11 = 49.09, and a
        // lamp has carried them to level 49, so the bonus is worth 0.3%.
        var nearly = standing(quads: 39, others: Array(repeating: 50, count: 9) + [51])
        nearly[.quads] = nearly[.quads]!.adding(granted: Double(LevelCurve.xp(forLevel: 49) - LevelCurve.xp(forLevel: 39)))
        #expect(nearly[.quads]!.level == 49)
        #expect(NeglectBonus.activeEffect(for: .quads, totals: nearly, version: .v8)?.detail.hasPrefix("+1% Quads XP") == true)
    }

    /// Version 9's level bonus is smaller, `1 + 4 × (L / 99)²`, so the extra is
    /// too: 42201 over 16201 is 2.604839. It also grades activities from Apple
    /// Health, so its line is not only about lifting.
    @Test("Under version 9 the skill page gives that version's figure, for activities as well")
    func skillPageRowUnderVersionNine() {
        #expect(NeglectBonus.activeEffect(for: .quads, totals: standing(quads: 40, others: ten(at: 95)), version: .v9)?.detail
            == "+160% Quads XP until it is within 10 levels of your lifting average")
    }

    @Test("There is no row under v7, at exactly ten levels behind, once a lamp pays better, or for cardio")
    func noSkillPageRow() {
        let behind = standing(quads: 40, others: ten(at: 95))
        for version in [ScoringVersion.v1, .v2, .v3, .v4, .v5, .v6, .v7] {
            for skill in Skill.allCases {
                #expect(NeglectBonus.activeEffect(for: skill, totals: behind, version: version) == nil, "v\(version.id) \(skill)")
            }
        }
        // Everything but quads is where it should be, cardio at level 1 included.
        for skill in Skill.allCases where skill != .quads {
            #expect(NeglectBonus.activeEffect(for: skill, totals: behind, version: .v8) == nil, "\(skill)")
        }
        // The average is exactly 49 (`boundary`), and then 47.27 with quads
        // earned at 20 but standing at 70 (`ownMultiplierIsAFloor`).
        #expect(NeglectBonus.activeEffect(for: .quads, totals: standing(quads: 39, others: ten(at: 50)), version: .v8) == nil)
        var lifted = standing(quads: 20, others: ten(at: 50))
        lifted[.quads] = lifted[.quads]!.adding(granted: Double(LevelCurve.xp(forLevel: 70) - LevelCurve.xp(forLevel: 20)))
        #expect(NeglectBonus.activeEffect(for: .quads, totals: lifted, version: .v8) == nil)
        #expect(NeglectBonus.activeEffect(for: .quads, totals: [:], version: .v8) == nil)
    }

    @Test("The row is there exactly when the next session would be paid the bonus", arguments: [8, 9])
    func skillPageRowMatchesTheGrade(versionID: Int) throws {
        let version = try #require(ScoringVersion.supported(id: versionID))
        var paid = 0
        for quads in stride(from: 1, through: 99, by: 7) {
            for others in stride(from: 1, through: 99, by: 7) {
                for lamp in [0.0, 30_000, 3_000_000] {
                    var totals = standing(quads: quads, others: ten(at: others))
                    totals[.quads] = totals[.quads]!.adding(granted: lamp)
                    let atAverage = try #require(try graded(totals, version).neglect).baseXPAtAverage
                    for skill in Skill.allCases {
                        let row = NeglectBonus.activeEffect(for: skill, totals: totals, version: version)
                        #expect((row != nil) == (atAverage[skill] != nil), "\(skill) at \(quads) against \(others) with \(lamp)")
                    }
                    paid += atAverage.count
                }
            }
        }
        #expect(paid > 50, "The bonus must be exercised")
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

    @Test("A session that closes the gap earns the average's P up to the line and its own past it; the next pays its own")
    func closingTheGapMidSession() throws {
        // (10 × 30 + 18) / 11 = 28.909…, ten below which is 18.909…: the first
        // level back inside is 19, 450 XP on from 18 (3,523 to 3,973).
        #expect(LevelCurve.xp(forLevel: 19) - LevelCurve.xp(forLevel: 18) == 450)
        let state = try replay([history(quads: 18, others: 30), session("over", day: 1, sets: 4), session("next", day: 2, sets: 4)])

        func paid(_ id: String) throws -> (xp: Double, base: Double) {
            (try #require(state.xpEvents.first { $0.workoutID == id && $0.skill == .quads }).xp,
             try #require(state.baseAwards.first { $0.workoutID == id }?.baseXPBeforeP))
        }
        let over = try paid("over")
        #expect(over.base * p(318.0 / 11) > 450, "The session must cross the line")
        close(over.xp, 450 + (over.base - 450 / p(318.0 / 11)) * p(18))
        // The four sets are alike and share one rate, so they still add up.
        let sets = state.setXP.filter { $0.workoutID == "over" }.map(\.xp)
        #expect(sets.count == 4)
        for set in sets { close(set, over.xp / 4) }

        let next = try paid("next")
        let levelAfter = SkillTotals.level(forTotal: Double(LevelCurve.xp(forLevel: 18)) + over.xp)
        close(next.xp / next.base, p(Double(levelAfter)))
    }

    @Test("A creatine shake's boost counts towards the line, so quads' own P starts sooner")
    func aShakeReachesTheLineSooner() throws {
        let shake = ItemDrinking.boostMultiplier
        let state = try replay([history(quads: 18, others: 30), .workout(WorkoutEntry(
            id: "over", occurredAt: sessionDate.addingTimeInterval(86_400), scoringVersion: ScoringVersion.v8.id,
            exercises: [squats(4)], energyMultiplier: 1, bodyMassKilograms: 80, deleted: false, drinkMultiplier: shake))])
        let xp = try #require(state.xpEvents.first { $0.workoutID == "over" && $0.skill == .quads }).xp
        let base = try #require(state.baseAwards.first { $0.workoutID == "over" }?.baseXPBeforeP)
        #expect(base * p(318.0 / 11) * shake > 450, "The session must cross the line")
        close(xp, 450 + (base - 450 / (p(318.0 / 11) * shake)) * p(18) * shake)
    }

    @Test("One XP short of the line, on it and past it")
    func atTheLine() throws {
        // The same line, level 19 at 3,973 XP. Its last XP earns at P(28.909…)
        // and the rest of the 1,000 base at P(18); from the line on, all of it
        // earns at P(19), since (10 × 30 + 19) / 11 = 29 is exactly ten above.
        for (offset, expected) in [
            (-1.0, 1 + (1_000 - 1 / p(318.0 / 11)) * p(18)), (0, 1_000 * p(19)), (1, 1_000 * p(19))
        ] {
            var totals = standing(quads: 19, others: ten(at: 30))
            totals[.quads] = SkillTotals(skill: .quads, earned: 3_973 + offset, granted: 0)
            close(try graded(totals).progressionBeforeEnergy[.quads], expected)
        }
        // A session worth exactly the XP the line needs earns all of it at the
        // average's P, and one base XP more earns that one at quads' own.
        for extra in [0.0, 1] {
            let award = try WorkoutScoring.grade(baseXPBySkill: [.quads: 450 / p(318.0 / 11) + extra], version: .v8,
                                                 totalsBefore: standing(quads: 18, others: ten(at: 30)))
            close(award.progressionBeforeEnergy[.quads], 450 + extra * p(18))
        }
    }

    @Test("The line is reached in credited XP, so a session that credits nothing never reaches it")
    func theLineIsCreditedXP() throws {
        func quads(_ credited: Double) throws -> WorkoutScoring.GradedAward {
            try WorkoutScoring.grade(baseXPBySkill: [.quads: 2_000], version: .v8, totalsBefore: standing(quads: 18, others: ten(at: 30)),
                                     creditedMultiplier: credited)
        }
        // At a quarter's Energy 1,800 graded XP is what credits the 450. At
        // three times (a bonus weekend and a comeback), 150 is.
        for (credited, graded) in [(1.0, 450.0), (0.25, 1_800), (3, 150)] {
            let closing = graded / p(318.0 / 11)
            let award = try quads(credited)
            close(award.neglect?.baseXPAtAverage[.quads], closing)
            close(award.progressionBeforeEnergy[.quads], graded + (2_000 - closing) * p(18))
        }
        #expect(try quads(0).neglect?.baseXPAtAverage == [.quads: 2_000])
        for refused in [-1, .nan, .infinity] {
            #expect(throws: WorkoutScoring.Error.invalidProgression) { try quads(refused) }
        }
    }

    /// Quads 2,000 XP short of level 50 with the other ten at 61. The average is
    /// 659 / 11 = 59.909…, so the line is level 50 itself. Ten sets are
    /// 10,267.66 base XP: 465.57 of it closes the gap at 4.2958× and the rest
    /// earns quads' own 3.2048×. Were the whole session paid at the average's
    /// `P`, it would earn 44,107.56, and one set the day before would lose 5,858.
    @Test("Ten sets pay less than one the day before and then the same ten")
    func anExtraSessionTheDayBefore() throws {
        let short = Double(LevelCurve.xp(forLevel: 50)) - 2_000
        #expect(SkillTotals.level(forTotal: short) == 49)
        var totals = standing(quads: 49, others: ten(at: 61))
        totals[.quads] = SkillTotals(skill: .quads, earned: short, granted: 0)
        let past = ProjectionEntry.derivedAward(DerivedAwardEntry(
            id: "history", occurredAt: sessionDate, scoringVersion: ScoringVersion.v1.id,
            xpBySkill: totals.mapValues(\.earned), source: "test"))
        let worked: [(version: ScoringVersion, alone: Double, both: Double)] = [
            (.v7, 32_905.54, 37_129.51), (.v8, 33_413.48, 37_637.46)
        ]
        for (version, expectedAlone, expectedBoth) in worked {
            func quads(_ sessions: [ProjectionEntry]) throws -> Double {
                try #require(try replay([past] + sessions).totals[.quads]).earned - short
            }
            let alone = try quads([session("ten", day: 2, sets: 10, version)])
            let both = try quads([session("one", day: 1, sets: 1, version), session("ten", day: 2, sets: 10, version)])
            #expect(both > alone, "v\(version.id)")
            close(alone, expectedAlone, tolerance: 0.01)
            close(both, expectedBoth, tolerance: 0.01)
        }
    }

    // MARK: - From many random starting points

    /// `SplitMix64` behind Swift's own drawing functions, so every run draws
    /// the same cases.
    private struct Draws: RandomNumberGenerator {
        private var stream: SplitMix64
        init(seed: UInt64) { stream = SplitMix64(state: seed) }
        mutating func next() -> UInt64 { stream.next() }
    }

    /// Eleven lifting skills drawn around one level, a third of them behind it
    /// by anything up to all of it. Half stand a hair either side of a level's
    /// first XP, and half the time a lamp has lifted one.
    private func randomPast(_ draws: inout Draws, day: Double) -> (entries: [ProjectionEntry], earned: [Skill: Double]) {
        let centre = Int.random(in: 5...95, using: &draws)
        var earned: [Skill: Double] = [:]
        for skill in Skill.lifting {
            let behind = Int.random(in: 0..<3, using: &draws) == 0
                ? Int.random(in: 8...95, using: &draws) : Int.random(in: -4...4, using: &draws)
            let level = min(98, max(1, centre - behind))
            let first = Double(LevelCurve.xp(forLevel: level)), next = Double(LevelCurve.xp(forLevel: level + 1))
            earned[skill] = max(0, Bool.random(using: &draws)
                ? first + [-1, -0.5, 0, 0.5, 1].randomElement(using: &draws)! : Double.random(in: first..<next, using: &draws))
        }
        let at = sessionDate.addingTimeInterval(-day * 86_400)
        var past = [ProjectionEntry.derivedAward(DerivedAwardEntry(
            id: "history", occurredAt: at, scoringVersion: ScoringVersion.v1.id, xpBySkill: earned, source: "test"))]
        if Bool.random(using: &draws) {
            past.append(.grant(GrantedXPEntry(id: "lamp", occurredAt: at, xpBySkill: [
                Skill.lifting.randomElement(using: &draws)!: Double.random(in: 1...200_000, using: &draws)
            ])))
        }
        return (past, earned)
    }

    /// One session for these skills, some of them left out of it. One that has a
    /// gap gets up to half as much again as closes it, so that many sessions
    /// close theirs part-way.
    private func randomBase(
        _ draws: inout Draws, _ skills: [Skill], earned: [Skill: Double], credited: Double, version: ScoringVersion
    ) -> [Skill: Double] {
        let average = Double(earned.values.map { SkillTotals.level(forTotal: $0) }.reduce(0, +)) / 11
        let line = Double(LevelCurve.xp(forLevel: Int((average - 10).rounded(.up))))
        return Dictionary(uniqueKeysWithValues: skills.map { skill in
            // Version 9 pays a quarter of the base, with a bonus of 1 + 4 × (level / 99)².
            let rate = version.gearLed == nil ? p(average) : 0.25 * (9_801 + 4 * average * average) / 9_801
            let closes = (line - earned[skill]!) / (rate * credited)
            return (skill, (closes > 0 ? closes : 1_000) * max(0, Double.random(in: -0.5...1.5, using: &draws)))
        })
    }

    @Test("From any start, more work never pays less, two sessions never less than one of the same work, and the bonus never less than none",
          arguments: [1.0, 90], [ScoringVersion.v8, .v9])
    func moreWorkNeverPaysLess(daysOfRest: Double, version: ScoringVersion) throws {
        let without = ScoringVersion(
            id: 1_000, lifting: version.lifting, levelMultiplierCoefficient: version.levelMultiplierCoefficient,
            strengthExponent: version.strengthExponent, skillsTakingLevelMultiplier: version.skillsTakingLevelMultiplier,
            muscleMemory: version.muscleMemory, decay: version.decay, cardio: version.cardio, activity: version.activity,
            gearLed: version.gearLed)
        let versions = ScoringVersion.registry.merging([without.id: without]) { $1 }
        var draws = Draws(seed: UInt64(daysOfRest)), neglected = 0, regaining = 0
        var broken: [String: Int] = [:]
        for index in 0..<500 {
            let (past, earned) = randomPast(&draws, day: daysOfRest)
            let weekend = [1, BonusWeekend.multiplier].randomElement(using: &draws)!
            // A comeback's double XP goes in with Energy: grading reads only
            // the product of whatever the session is credited by.
            let energy = [0.25, 0.75, 1, 1.1].randomElement(using: &draws)! * [1, 2].randomElement(using: &draws)!
            let skills = Array(Skill.lifting.shuffled(using: &draws).prefix(Int.random(in: 1...4, using: &draws)))
            let first = randomBase(&draws, skills, earned: earned, credited: weekend * energy, version: version)
            let second = randomBase(&draws, skills, earned: earned, credited: weekend * energy, version: version)
            let together = first.merging(second, uniquingKeysWith: +)
            // Same instant, so the ids alone order them and nothing decays between.
            func after(_ awards: [(String, [Skill: Double])], _ graded: ScoringVersion? = nil) throws -> ProjectionState {
                try Projection.replay(stream: past + awards.map { id, base in
                    .derivedAward(DerivedAwardEntry(id: id, occurredAt: sessionDate, scoringVersion: (graded ?? version).id, xpBySkill: base,
                                                    source: "test", energyMultiplier: energy, trainingMultiplier: weekend))
                }, versions: versions, evaluateDecayThrough: sessionDate)
            }
            let once = try after([("b", together)]), less = try after([("b", second)]), older = try after([("b", together)], without)
            let split = try after([("a", first), ("b", second)]), extra = try after([("a", first), ("b", together)])
            for skill in together.keys {
                func least(_ name: String, _ more: Double, _ than: Double) {
                    if more < than - 1e-9 * max(1, than) {
                        broken[name, default: 0] += 1
                        if broken[name]! <= 3 { Issue.record("\(name): case \(index) \(skill) \(more) is less than \(than)") }
                    }
                }
                let paid = once.totals[skill]!
                least("an extra set, earned", paid.earned, less.totals[skill]!.earned)
                least("an extra set, total", paid.total, less.totals[skill]!.total)
                least("an extra session, earned", extra.totals[skill]!.earned, paid.earned)
                least("split in two, earned", split.totals[skill]!.earned, paid.earned)
                // Muscle memory pays a skill that Atrophy has taken levels
                // from, and under every version one session's worth of it can
                // be more than two halves'. Without it the totals agree too.
                if paid.muscleMemory == 0 {
                    least("an extra session, total", extra.totals[skill]!.total, paid.total)
                    least("split in two, total", split.totals[skill]!.total, paid.total)
                } else { regaining += 1 }
                least("than without the bonus, earned", paid.earned, older.totals[skill]!.earned)
                least("than without the bonus, total", paid.total, older.totals[skill]!.total)
                if paid.earned > older.totals[skill]!.earned { neglected += 1 }
            }
        }
        #expect(broken.isEmpty, "\(broken)")
        #expect(neglected > 200, "The bonus must be exercised")
        #expect((regaining > 0) == (daysOfRest > 1))
    }

    @Test("A workout's calculation reports the average it was graded at")
    func calculationCarriesTheReason() throws {
        let totals = standing(quads: 40, others: ten(at: 95))
        let v8 = try WorkoutScoring.calculate(exercises: [squats(2)], at: sessionDate, version: .v8,
                                              totalsBefore: totals, bodyMassKilograms: 80)
        let v7 = try WorkoutScoring.calculate(exercises: [squats(2)], at: sessionDate, version: .v7,
                                              totalsBefore: totals, bodyMassKilograms: 80)
        #expect(v8.neglect == .init(liftingAverage: 90, baseXPAtAverage: [.quads: v8.baseBeforeP.xpBySkill[.quads]!]))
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

    @Test("They still agree when a bonus weekend, a comeback or a tired day's Energy closes the gap sooner or later",
          arguments: [0.25, 0.75, 1, 1.1], [1, Comeback.multiplier])
    func forecastClosesTheSameGap(_ energy: Double, _ comeback: Double) throws {
        let past = [history(quads: 18, others: 30)]
        let plannedAt = sessionDate.addingTimeInterval(86_400)
        let planned = XPForecast.PlannedSession(
            id: "legs", title: "Legs", plannedAt: plannedAt, scoringVersion: ScoringVersion.v8.id,
            exercises: [squats(4)], bodyMassKilograms: 80, energyMultiplier: energy,
            coverage: .init(exerciseCount: 1, estimatedExerciseCount: 1, notEstimated: []),
            bonusWeekend: BonusWeekend(startsAt: plannedAt)
        )
        var state = try XPForecast.fold(stream: past, versions: ScoringVersion.registry, asOf: sessionDate,
                                        kineticsWallet: .init(balance: 0, remainderUnits: 0)).state
        if comeback > 1 { state.comebackGapStartedAt = plannedAt.addingTimeInterval(-8 * 86_400) }
        let forecast = try XPForecast.forecast(state: state, sessions: [planned], horizon: plannedAt)
        #expect(forecast.sessions[0].comebackMultiplier == comeback)
        let whatIf = XPForecastScoringContextPayload(
            session: planned, comebackMultiplier: comeback, totalsBefore: try state.accumulator.totals(evaluateDecayThrough: plannedAt), rollingBests: [:])
        let paid = try replay(past + [.workout(WorkoutEntry(
            id: "legs", occurredAt: plannedAt, scoringVersion: ScoringVersion.v8.id, exercises: [squats(4)], energyMultiplier: energy,
            bodyMassKilograms: 80, deleted: false, trainingMultiplier: BonusWeekend.multiplier, comebackMultiplier: comeback))])
        let award = try #require(paid.totals[.quads]).earned - Double(LevelCurve.xp(forLevel: 18))

        // 450 XP credited at P(28.909…), every bonus and Energy included, and
        // the rest of the base at P(18).
        let base = try #require(paid.baseAwards.first { $0.workoutID == "legs" }?.baseXPBeforeP)
        let credited = BonusWeekend.multiplier * comeback * energy
        #expect(base * p(318.0 / 11) * credited > 450, "The session must cross the line")
        close(award, 450 + (base - 450 / (p(318.0 / 11) * credited)) * p(18) * credited)
        close(forecast.sessions[0].xp, award)
        close(try whatIf.creditedXP().total, award)
    }
}
