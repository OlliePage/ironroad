import Foundation
import Testing

@testable import IronroadCore

/// `ScoringVersion` is the registry every replay reads its constants from:
/// `v1` must be today's shipped numbers, byte for byte, and `v2` is the
/// grill's calibration (`docs/product/2026-09-06-grill-session-decisions.md`
/// decision 5). Nothing here is a literal that isn't also a named field on
/// one of the composed rule types.
@Suite("ScoringVersion registry")
struct ScoringVersionTests {

    @Test("v1 is exactly today's shipped constants, with the level multiplier off")
    func v1IsTodaysConstants() {
        let v1 = ScoringVersion.v1

        #expect(v1.lifting == LiftingXP.Constants.default)
        #expect(v1.levelMultiplierCoefficient == 0)
        #expect(v1.strengthExponent == nil)
        #expect(v1.skillsTakingLevelMultiplier.isEmpty)
        #expect(v1.muscleMemory == MuscleMemory.Rules.default)
        #expect(v1.decay == SkillDecay.Rules.default)
        #expect(v1.cardio == CardioXP.Constants.default)

        // With no skill taking it and coefficient 0, P is 1 everywhere -
        // v1 workouts replay exactly as today's unscaled maths.
        #expect(v1.levelMultiplier(forLevel: 1) == 1)
        #expect(v1.levelMultiplier(forLevel: 50) == 1)
        #expect(v1.levelMultiplier(forLevel: 99) == 1)
    }

    @Test("v2 is the grill's calibration")
    func v2IsTheGrills() {
        let v2 = ScoringVersion.v2

        #expect(v2.lifting.workingSetScale == 250)
        #expect(v2.levelMultiplierCoefficient == 9)
        #expect(v2.strengthExponent == 0.5)
        #expect(v2.cardio.prayerXPPerMinute == 136)
        #expect(v2.cardio.mepScale == 50)

        #expect(
            v2.skillsTakingLevelMultiplier == Set(Skill.lifting).union([.prayer, .flexibility])
        )

        // Prayer and flexibility decay faster under v2; lifting and cardio
        // are untouched, still the shipped rows.
        #expect(v2.decay.flexibility == SkillDecay.GroupRules(
            graceDays: 7, halfLifeDays: 21, floorLevelsBelowPeak: 30
        ))
        #expect(v2.decay.prayer == SkillDecay.GroupRules(
            graceDays: 7, halfLifeDays: 21, floorLevelsBelowPeak: 30
        ))
        #expect(v2.decay.lifting == SkillDecay.Rules.default.lifting)
        #expect(v2.decay.lifting == SkillDecay.GroupRules(
            graceDays: 21, halfLifeDays: 28, floorLevelsBelowPeak: 12
        ))
        #expect(v2.decay.cardio == SkillDecay.Rules.default.cardio)
        #expect(v2.decay.cardio == SkillDecay.GroupRules(
            graceDays: 7, halfLifeDays: 28, floorLevelsBelowPeak: 25
        ))

        // Everything not called out by the grill decision stays default.
        #expect(v2.muscleMemory == MuscleMemory.Rules.default)
    }

    @Test("v3 is v2 plus a three-second hold tempo")
    func v3IsV2PlusHolds() {
        let v2 = ScoringVersion.v2
        let v3 = ScoringVersion.v3

        #expect(v3.id == 3)
        #expect(v3.lifting.holdSecondsPerRepetition == 3)
        #expect(v2.lifting.holdSecondsPerRepetition == nil)
        #expect(ScoringVersion.v1.lifting.holdSecondsPerRepetition == nil)

        var v2LiftingWithHolds = v2.lifting
        v2LiftingWithHolds.holdSecondsPerRepetition = 3
        #expect(v3.lifting == v2LiftingWithHolds)

        #expect(v3.levelMultiplierCoefficient == v2.levelMultiplierCoefficient)
        #expect(v3.strengthExponent == v2.strengthExponent)
        #expect(v3.skillsTakingLevelMultiplier == v2.skillsTakingLevelMultiplier)
        #expect(v3.muscleMemory == v2.muscleMemory)
        #expect(v3.decay == v2.decay)
        #expect(v3.cardio == v2.cardio)
    }

    @Test("v4 is v3 with the cardio bands on heart-rate reserve, cardio under P at 35 a point, and nothing else moved")
    func v4IsV3PlusReserveBands() {
        let v3 = ScoringVersion.v3
        let v4 = ScoringVersion.v4

        #expect(v4.id == 4)
        #expect(v4.lifting == v3.lifting)
        #expect(v4.levelMultiplierCoefficient == v3.levelMultiplierCoefficient)
        #expect(v4.strengthExponent == v3.strengthExponent)
        // Decision 39: the two cardio skills join the multiplier's list, so
        // every one of the fifteen skills now takes `P` at its own level.
        #expect(v4.skillsTakingLevelMultiplier == v3.skillsTakingLevelMultiplier.union([.endurance, .conditioning]))
        #expect(v4.skillsTakingLevelMultiplier.contains(.endurance))
        #expect(v4.skillsTakingLevelMultiplier.contains(.conditioning))
        #expect(!v3.skillsTakingLevelMultiplier.contains(.endurance))
        #expect(v4.muscleMemory == v3.muscleMemory)
        #expect(v4.decay == v3.decay)

        // Decision 38: the scale and the table change; decision 39: the rate
        // moves to 35 with `P`. The prayer rate and every other cardio
        // constant are v3's.
        #expect(v4.cardio.intensityBasis == .reserve)
        #expect(v4.cardio.bandLowerBoundsPercent == [30, 60, 70, 80, 90])
        #expect(v4.cardio.pointsPerMinuteByBand == [2, 3, 4, 5, 6])
        #expect(v4.cardio.conditioningFromBand == 2)
        #expect(v4.cardio.mepScale == 35)
        #expect(v3.cardio.mepScale == 50)
        #expect(v4.cardio.prayerXPPerMinute == v3.cardio.prayerXPPerMinute)
        #expect(v4.cardio.xpPerMETMinute == v3.cardio.xpPerMETMinute)
        #expect(v4.cardio.assumedRestingHeartRate == 60)
        var v3CardioOnReserve = v3.cardio
        v3CardioOnReserve.intensityBasis = .reserve
        v3CardioOnReserve.bandLowerBoundsPercent = [30, 60, 70, 80, 90]
        v3CardioOnReserve.pointsPerMinuteByBand = [2, 3, 4, 5, 6]
        v3CardioOnReserve.conditioningFromBand = 2
        v3CardioOnReserve.mepScale = 35
        #expect(v4.cardio == v3CardioOnReserve)

        // v3 itself is untouched: MyZone's table on percent of maximum.
        #expect(v3.cardio.intensityBasis == .percentOfMaximum)
        #expect(v3.cardio.bandLowerBoundsPercent == [50, 60, 70, 80, 90])
        #expect(v3.cardio.pointsPerMinuteByBand == [1, 2, 3, 4, 4])
    }

    @Test("v5 is v4 with decision 8's prayer half-rate curve, and nothing else moved")
    func v5IsV4PlusThePrayerCurve() {
        let v4 = ScoringVersion.v4
        let v5 = ScoringVersion.v5

        #expect(v5.id == 5)
        #expect(v5.lifting == v4.lifting)
        #expect(v5.levelMultiplierCoefficient == v4.levelMultiplierCoefficient)
        #expect(v5.strengthExponent == v4.strengthExponent)
        #expect(v5.skillsTakingLevelMultiplier == v4.skillsTakingLevelMultiplier)
        #expect(v5.muscleMemory == v4.muscleMemory)
        #expect(v5.decay == v4.decay)

        #expect(v5.cardio.prayerHalfRateMinutes == 30)
        #expect(v4.cardio.prayerHalfRateMinutes == 0)
        var v4CardioWithHalfRate = v4.cardio
        v4CardioWithHalfRate.prayerHalfRateMinutes = 30
        #expect(v5.cardio == v4CardioWithHalfRate)

        // v4 itself is untouched: the flat 60-minute cap it was registered
        // with (decision 5).
        #expect(v4.cardio.prayerHalfRateMinutes == 0)
    }

    @Test("v8 is v7 with the neglect bonus, custom templates scored and the repetition cap, and nothing else moved")
    func v8IsV7PlusNeglectAndCustoms() {
        let v7 = ScoringVersion.v7
        let v8 = ScoringVersion.v8

        #expect(v8.id == 8)
        #expect(v8.neglect == NeglectBonus.Rules(levelsBelowAverage: 10))
        #expect(v8.lifting.scoresCustomTemplates)
        #expect(v8.lifting.capsCountedRepetitions)
        var v7LiftingWithBoth = v7.lifting
        v7LiftingWithBoth.scoresCustomTemplates = true
        v7LiftingWithBoth.capsCountedRepetitions = true
        #expect(v8.lifting == v7LiftingWithBoth)

        #expect(v8.levelMultiplierCoefficient == v7.levelMultiplierCoefficient)
        #expect(v8.strengthExponent == v7.strengthExponent)
        #expect(v8.skillsTakingLevelMultiplier == v7.skillsTakingLevelMultiplier)
        #expect(v8.muscleMemory == v7.muscleMemory)
        #expect(v8.decay == v7.decay)
        #expect(v8.cardio == v7.cardio)
        #expect(v8.activity == v7.activity)

        // None of the three reaches back into a version that is already
        // stamped on somebody's workouts.
        for version in [ScoringVersion.v1, .v2, .v3, .v4, .v5, .v6, .v7] {
            #expect(version.neglect == nil, "v\(version.id) must stay frozen")
            #expect(!version.lifting.scoresCustomTemplates, "v\(version.id) must stay frozen")
            #expect(!version.lifting.capsCountedRepetitions, "v\(version.id) must stay frozen")
        }
    }

    @Test("P at an average is the same curve: a whole average gives exactly the level's own P")
    func levelMultiplierAtAnAverage() {
        for version in ScoringVersion.registry.values {
            for level in LevelCurve.minimumLevel...LevelCurve.maximumLevel {
                let own = version.levelMultiplier(forLevel: level)
                #expect(own == 1 + version.levelMultiplierCoefficient * pow(Double(level) / 99, 2))
                #expect(version.levelMultiplier(forAverageLevel: Double(level)) == own)
            }
        }
        // 1 + 9 × (49.5/99)² = 1 + 9/4, between P(49) and P(50).
        #expect(ScoringVersion.v8.levelMultiplier(forAverageLevel: 49.5) == 3.25)
    }

    @Test("The level multiplier's shape: P = 1 + coefficient × (level/99)²")
    func levelMultiplierShape() {
        let v2 = ScoringVersion.v2

        #expect(abs(v2.levelMultiplier(forLevel: 1) - 1.0) < 0.01)
        // 1 + 9 × (50/99)² ≈ 3.2957 - the formula's own arithmetic, not the
        // brief's rounded "3.31" prose figure (see task-1-report.md).
        #expect(abs(v2.levelMultiplier(forLevel: 50) - 3.2957) < 0.001)
        #expect(v2.levelMultiplier(forLevel: 99) == 10.0)

        let v1 = ScoringVersion.v1
        #expect(v1.levelMultiplier(forLevel: 1) == 1.0)
        #expect(v1.levelMultiplier(forLevel: 50) == 1.0)
        #expect(v1.levelMultiplier(forLevel: 99) == 1.0)
    }

    @Test("The registry resolves every known version and refuses an unknown one")
    func registryResolvesEveryVersionAndRefusesUnknown() {
        #expect(ScoringVersion.registry[ScoringVersion.v1.id] == ScoringVersion.v1)
        #expect(ScoringVersion.registry[ScoringVersion.v2.id] == ScoringVersion.v2)
        #expect(ScoringVersion.registry[ScoringVersion.v3.id] == ScoringVersion.v3)
        #expect(ScoringVersion.registry[ScoringVersion.v4.id] == ScoringVersion.v4)
        #expect(ScoringVersion.registry[ScoringVersion.v5.id] == ScoringVersion.v5)
        #expect(ScoringVersion.registry[ScoringVersion.v6.id] == ScoringVersion.v6)
        #expect(ScoringVersion.registry[ScoringVersion.v7.id] == ScoringVersion.v7)
        #expect(ScoringVersion.registry[ScoringVersion.v8.id] == ScoringVersion.v8)
        #expect(ScoringVersion.registry[ScoringVersion.v9.id] == ScoringVersion.v9)
        #expect(ScoringVersion.registry[ScoringVersion.v10.id] == ScoringVersion.v10)
        #expect(ScoringVersion.registry[ScoringVersion.v11.id] == ScoringVersion.v11 && ScoringVersion.withOutfits == .v11)

        #expect(ScoringVersion.supported(id: ScoringVersion.v1.id) == ScoringVersion.v1)
        #expect(ScoringVersion.supported(id: ScoringVersion.v2.id) == ScoringVersion.v2)
        #expect(ScoringVersion.supported(id: ScoringVersion.v5.id) == ScoringVersion.v5)

        let unknownID = [
            ScoringVersion.v1.id, ScoringVersion.v2.id, ScoringVersion.v3.id,
            ScoringVersion.v4.id, ScoringVersion.v5.id, ScoringVersion.v6.id,
            ScoringVersion.v7.id, ScoringVersion.v8.id, ScoringVersion.v9.id,
            ScoringVersion.v10.id, ScoringVersion.v11.id
        ].max()! + 1
        #expect(ScoringVersion.supported(id: unknownID) == nil)
        #expect(ScoringVersion.registry[unknownID] == nil)
    }

    @Test("current is v7: v6 with lifting sets scored against the pre-session best")
    func currentIsRegistered() {
        // New ingests stamp `v7` (roadmap node `pr-presession-best`): v4's
        // base, P, S, hold tempo and reserve bands, plus decision 8's prayer
        // half-rate curve (v5), plus recorded-activity scoring from Hevy and
        // Health (v6), plus working sets scored against the best from before
        // the session (v7). The phone stamps derived awards with the same id,
        // so the server must carry v7 before a phone scores under it.
        #expect(ScoringVersion.current == ScoringVersion.v7)
        #expect(ScoringVersion.supported(id: ScoringVersion.current.id) == ScoringVersion.current)
        // v8 is registered ahead of its switch-on, as v6 was: the server can
        // already replay it, but nothing stamps it until Ollie says so.
        #expect(ScoringVersion.supported(id: 8) == ScoringVersion.v8)
    }
}
