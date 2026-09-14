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

        #expect(ScoringVersion.supported(id: ScoringVersion.v1.id) == ScoringVersion.v1)
        #expect(ScoringVersion.supported(id: ScoringVersion.v2.id) == ScoringVersion.v2)

        let unknownID = [ScoringVersion.v1.id, ScoringVersion.v2.id, ScoringVersion.v3.id].max()! + 1
        #expect(ScoringVersion.supported(id: unknownID) == nil)
        #expect(ScoringVersion.registry[unknownID] == nil)
    }

    @Test("current is v2, the grill's calibration, now that the projection exists to score under it")
    func currentIsRegistered() {
        // Task 3's Step 5: the branch stayed deployable at `v1` through
        // Tasks 1–2 so the flip could wait for `Projection.replay` and its
        // calibration (`CalibrationTests`) to land; both are in now.
        #expect(ScoringVersion.current == ScoringVersion.v3)
        #expect(ScoringVersion.supported(id: ScoringVersion.current.id) == ScoringVersion.current)
    }
}
