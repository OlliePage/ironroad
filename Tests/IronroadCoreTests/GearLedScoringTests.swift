import Foundation
import Testing

@testable import IronroadCore

/// Version 9 is option B's scoring (decision 40, EP15): a lifting set pays a
/// quarter of version 7's XP with a smaller level bonus, and outfits carry the
/// rest. A run, row or ride pays the lifting skills it trains at that same rate
/// and keeps version 7's numbers for its own.
@Suite("Gear-led lifting (v9)")
struct GearLedScoringTests {
    private let date = Date(timeIntervalSince1970: 1_700_000_000)
    private let press = LiftingXP.Exercise(
        id: "press",
        sets: Array(repeating: .init(weightKilograms: 80, repetitions: 8, kind: .normal), count: 4),
        attribution: [.init(skill: .chest, share: 1), .init(skill: .triceps, share: 0.5)]
    )

    private func totals(level: Int, peak: Int? = nil) -> [Skill: SkillTotals] {
        Dictionary(uniqueKeysWithValues: Skill.allCases.map { skill in
            let earned = Double(LevelCurve.xp(forLevel: peak ?? level))
            return (skill, SkillTotals(skill: skill, earned: earned, granted: 0,
                                       decayed: earned - Double(LevelCurve.xp(forLevel: level))))
        })
    }

    private func score(_ version: ScoringVersion, level: Int = 1, peak: Int? = nil,
                       gear: Double? = nil) throws -> WorkoutScoring.Result {
        try WorkoutScoring.calculate(
            exercises: [press], at: date, version: version, totalsBefore: totals(level: level, peak: peak),
            bodyMassKilograms: 80, modifiersByExerciseID: gear.map { ["press": [.chest: $0, .triceps: $0]] } ?? [:]
        )
    }

    private func sum(_ result: LiftingXP.Result) -> Double {
        Skill.allCases.reduce(0) { $0 + (result.xpBySkill[$1] ?? 0) }
    }

    @Test("It is registered for replays, but new workouts do not use it by default")
    func registeredNotCurrent() {
        #expect(ScoringVersion.v9.id == 9)
        #expect(ScoringVersion.supported(id: 9) == .v9)
        #expect(ScoringVersion.current.gearLed == nil)
    }

    /// Switching the engine on must not undo anything else, so it is built on
    /// the version before it, not on the one phones still score under.
    @Test("Only what lifting skills are paid, and the Prayer and Endurance gear, differ from version 8")
    func everythingElseIsVersionEight() {
        let today = ScoringVersion.v8, v9 = ScoringVersion.v9
        #expect(v9.neglect == today.neglect)
        #expect(v9.gearLed == .init(liftingShare: 0.25, levelMultiplierCoefficient: 4))
        #expect(v9.skillGear == .v1 && today.skillGear == nil)
        #expect(v9.lifting == today.lifting)
        #expect(v9.levelMultiplierCoefficient == today.levelMultiplierCoefficient)
        #expect(v9.strengthExponent == today.strengthExponent)
        #expect(v9.skillsTakingLevelMultiplier == today.skillsTakingLevelMultiplier)
        #expect(v9.muscleMemory == today.muscleMemory)
        #expect(v9.decay == today.decay)
        #expect(v9.cardio == today.cardio)
        #expect(v9.activity == today.activity)
        for version in [ScoringVersion.v1, .v2, .v3, .v4, .v5, .v6, .v7, .v8] {
            #expect(version.gearLed == nil, "v\(version.id) must stay frozen")
        }
    }

    @Test("A set pays a quarter of today's XP")
    func setsPayAQuarter() throws {
        let today = try score(.v7), gearLed = try score(.v9)
        for skill in [Skill.chest, .triceps] {
            let pay = try #require(today.baseBeforeP.xpBySkill[skill])
            #expect(gearLed.baseBeforeP.xpBySkill[skill] == pay * 0.25)
        }
    }

    @Test("Their level bonus grows to five times at 99, not ten", arguments: [1, 50, 99])
    func smallerLevelBonus(level: Int) throws {
        let result = try score(.v9, level: level)
        let base = try #require(result.baseBeforeP.xpBySkill[.chest])
        let paid = try #require(result.progressionBeforeEnergy.xpBySkill[.chest])
        #expect(abs(paid / base - (1 + 4 * pow(Double(level) / 99, 2))) < 1e-12)
        if level == 99 { #expect(abs(paid / base - 5) < 1e-12) }
    }

    @Test("Gear multiplies every set, before the bonus")
    func gearMultiplies() throws {
        let bare = try score(.v9, level: 80), geared = try score(.v9, level: 80, gear: 7)
        #expect(abs(sum(geared.baseBeforeP) / sum(bare.baseBeforeP) - 7) < 1e-12)
        #expect(abs(sum(geared.progressionBeforeEnergy) / sum(bare.progressionBeforeEnergy) - 7) < 1e-12)
    }

    @Test("Lost levels come back at the same speed relative to the new pay")
    func muscleMemoryFollowsThePay() throws {
        let today = try score(.v7, level: 30, peak: 50), gearLed = try score(.v9, level: 30, peak: 50)
        let bonus = try #require(today.rawMuscleMemoryBonus[.chest])
        #expect(bonus > 0)
        #expect(gearLed.rawMuscleMemoryBonus[.chest] == bonus * 0.25)
    }

    @Test("Energy, chests, weapons and clues read the same work as today")
    func effortIsUnchanged() throws {
        #expect(try score(.v9, gear: 7).unmodified == score(.v7).unmodified)
    }

    @Test("A find's odds read today's rate with worn gear, before the bonus")
    func gearedXP() throws {
        let effort = sum(try score(.v7).unmodified)
        #expect(abs(try score(.v9, level: 80, gear: 7).gearedXP - effort * 7) < 1e-9)
        #expect(abs(try score(.v9, level: 80).gearedXP - effort) < 1e-9)
    }

    @Test("A workout walks as far as today, whatever is worn")
    func walkingIsUnchanged() throws {
        let today = try score(.v7).journeyBaseXP
        #expect(today > 0)
        #expect(try abs(score(.v9).journeyBaseXP - today) < 1e-9)
        #expect(try abs(score(.v9, gear: 7).journeyBaseXP - today) < 1e-9)
    }

    @Test("Workouts already walked under v7 keep the Barbell's extra steps")
    func versionSevenWalksOnGear() throws {
        let geared = try score(.v7, gear: 1.05)
        #expect(abs(geared.journeyBaseXP - sum(geared.baseBeforeP)) < 1e-9)
        #expect(abs(geared.journeyBaseXP - sum(geared.unmodified) * 1.05) < 1e-9)
    }

    @Test("A run pays leg skills at the rate of a set, and its own skills as today", arguments: [1, 50, 90])
    func activitiesFollowSets(level: Int) throws {
        let run: [Skill: Double] = [.endurance: 100, .conditioning: 33, .calves: 33, .quads: 33]
        let lapsed = totals(level: level, peak: level + 9)
        let today = try WorkoutScoring.grade(baseXPBySkill: run, version: .v7, totalsBefore: lapsed)
        let gearLed = try WorkoutScoring.grade(baseXPBySkill: run, version: .v9, totalsBefore: lapsed)
        for skill in [Skill.endurance, .conditioning] {
            #expect(gearLed.progressionBeforeEnergy[skill] == today.progressionBeforeEnergy[skill])
            #expect(gearLed.rawMuscleMemoryBonus[skill] == today.rawMuscleMemoryBonus[skill])
        }
        for skill in [Skill.calves, .quads] {
            let paid = try #require(gearLed.progressionBeforeEnergy[skill])
            #expect(abs(paid - 33 * 0.25 * (1 + 4 * pow(Double(level) / 99, 2))) < 1e-9)
            let bonus = try #require(today.rawMuscleMemoryBonus[skill])
            #expect(abs(try #require(gearLed.rawMuscleMemoryBonus[skill]) - bonus * 0.25) < 1e-9)
        }
    }

    // MARK: Replays

    private func replay(version: ScoringVersion, energy: Double? = 1, gear: Double? = nil,
                        grants: [Skill: Double] = [:]) throws -> ProjectionState {
        try Projection.replay(stream: [
            .grant(.init(id: "grant", occurredAt: date.addingTimeInterval(-60), xpBySkill: grants)),
            .workout(.init(id: "workout", occurredAt: date, scoringVersion: version.id, exercises: [press],
                           energyMultiplier: energy, bodyMassKilograms: 80, deleted: false,
                           modifiersByExerciseID: gear.map { ["press": [.chest: $0, .triceps: $0]] } ?? [:]))
        ], versions: ScoringVersion.registry, evaluateDecayThrough: date)
    }

    private func bestLevel(_ state: ProjectionState) -> Int? {
        state.baseAwards.first { $0.workoutID == "workout" }?.outfitFindBasis?.bestLiftingLevel
    }

    @Test("A replay pays the quarter but the same Move Points")
    func replayKeepsTheWalk() throws {
        let today = try replay(version: .v7), gearLed = try replay(version: .v9, gear: 7)
        let points = try #require(today.movePointAwards.first?.movePoints)
        #expect(points > 0)
        #expect(gearLed.movePointAwards.first?.movePoints == points)
        let base = try #require(today.baseAwards.first { $0.workoutID == "workout" })
        let gearLedBase = try #require(gearLed.baseAwards.first { $0.workoutID == "workout" })
        #expect(abs(try #require(gearLedBase.baseXPBeforeP) - #require(base.baseXPBeforeP)) < 1e-9)
        #expect(gearLedBase.unmodifiedBaseXP == base.unmodifiedBaseXP)
        #expect(abs(try #require(gearLedBase.outfitFindBasis).gearedXP - #require(base.unmodifiedBaseXP) * 7) < 1e-6)
        #expect(base.outfitFindBasis == nil, "only gear-led workouts are judged for finds")
    }

    @Test("A run walks as far as today")
    func runsKeepTheWalk() throws {
        func points(_ version: ScoringVersion) throws -> Int? {
            try Projection.replay(stream: [.derivedAward(.init(
                id: "run", occurredAt: date, scoringVersion: version.id,
                xpBySkill: [.endurance: 12_600, .calves: 4_158, .quads: 4_158], source: "health"
            ))], versions: ScoringVersion.registry, evaluateDecayThrough: date).movePointAwards.first?.movePoints
        }
        let today = try points(.v7), gearLed = try points(.v9)
        #expect(try #require(today) > 0)
        #expect(gearLed == today)
    }

    @Test("A find is judged on the best lifting level after the workout, never a cardio one")
    func bestLiftingLevelAfter() throws {
        let state = try replay(version: .v9, grants: [.endurance: Double(LevelCurve.xp(forLevel: 80)),
                                                     .quads: Double(LevelCurve.xp(forLevel: 41))])
        #expect(state.totals[.endurance]?.peakLevel == 80)
        #expect(bestLevel(state) == 41)

        let fresh = try replay(version: .v9)
        let after = try #require(fresh.totals[.chest]?.peakLevel)
        #expect(after > 1)
        #expect(bestLevel(fresh) == after)
    }

    @Test("While Energy is pending, the workout has not raised the level yet")
    func pendingEnergyDoesNotRaiseTheLevel() throws {
        #expect(try bestLevel(replay(version: .v9, energy: nil)) == 1)
    }
}
