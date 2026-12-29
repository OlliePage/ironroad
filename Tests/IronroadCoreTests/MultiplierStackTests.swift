import Foundation
import Testing
@testable import IronroadCore

/// Decision 2 (`docs/product/2026-09-06-grill-session-decisions.md`): fresh
/// legs, comeback, muscle memory, bonus weekends and gear all multiply, with
/// no cap. A creatine shake multiplies with them, by the approved armoury
/// draft. Built from the real constants, so changing any one of them has to be
/// a decision made here too.
@Suite struct MultiplierStackTests {
    private let at = Date(timeIntervalSince1970: 1_800_000_000)
    private let ironbound = EquipmentCatalog.ironboundBarbell.xpBoosts
    private let freshLegs = RecoveryEnergyXPCalculator.multiplier(for: .freshLegs).value

    /// One bench session for a skill that long ago fell far below its old
    /// peak, so muscle memory pays on all of it. The level multiplier is part
    /// of the plain session, not one of these, and muscle memory pays on the
    /// XP before it, so it is divided out here.
    private func returning(energy: Double = 1, weekend: Double = 1, comeback: Double = 1, drink: Double = 1,
                           gear: [EquipmentXPBoost] = []) throws -> (progression: Double, memory: Double) {
        let peak = oldPeak(level: 70)
        let modifiers = EquipmentXPModifier.modifiers(boosts: gear,
                                                      taggedExerciseIDs: ["barbell": ["bench"], Barbells.exerciseTag: ["bench"]])
        let session = WorkoutEntry(id: "return", occurredAt: at, scoringVersion: ScoringVersion.current.id,
            exercises: [.init(id: "bench", sets: Array(repeating: .init(weightKilograms: 60, repetitions: 8, kind: .normal), count: 3),
                              attribution: [.init(skill: .chest, share: 1)])],
            energyMultiplier: energy, bodyMassKilograms: 80, deleted: false, modifiersByExerciseID: modifiers,
            trainingMultiplier: weekend, comebackMultiplier: comeback, drinkMultiplier: drink)
        func replay(_ stream: [ProjectionEntry]) throws -> ProjectionState {
            try Projection.replay(stream: stream, versions: ScoringVersion.registry, evaluateDecayThrough: at)
        }
        let level = try #require(try replay([.derivedAward(peak)]).totals[.chest]).level
        let state = try replay([.derivedAward(peak), .workout(session)])
        return (try #require(state.xpEvents.first { $0.workoutID == "return" && $0.skill == .chest }).xp * energy
                    / ScoringVersion.current.levelMultiplier(forLevel: level),
                (state.muscleMemoryEvents.first { $0.workoutID == "return" && $0.skill == .chest }?.xpBonus ?? 0) * energy)
    }

    @Test("Everything at once pays 6.93 times the plain session")
    func worstCaseIs6_93() throws {
        let gear = try #require(EquipmentCatalog.all.flatMap(\.xpBoosts).map(\.multiplier).max())
        #expect(freshLegs == 1.1)
        #expect(Comeback.multiplier == 2)
        #expect(MuscleMemory.Rules.default.multiplier == 2)
        #expect(BonusWeekend.multiplier == 1.5)
        #expect(gear == 1.05)

        let plain = try returning()
        // Every point of the plain session is caught up at double.
        #expect(abs(plain.memory - plain.progression) < 1e-6)
        let stacked = try returning(energy: freshLegs, weekend: BonusWeekend.multiplier, comeback: Comeback.multiplier, gear: ironbound)
        #expect(abs((stacked.progression + stacked.memory) / plain.progression - 6.93) < 1e-9)
    }

    /// The Lodestone Barbell, at Back 75, in place of the Ironbound one.
    @Test("The best barbell there is makes it 8.91")
    func worstCaseWithTheBestBarbell() throws {
        let best = try #require(Barbells.all.map { Barbells.boosts(of: $0.itemID) }.max { $0[0].multiplier < $1[0].multiplier })
        #expect(best.map(\.multiplier).max() == 1.35)
        let plain = try returning()
        let stacked = try returning(energy: freshLegs, weekend: BonusWeekend.multiplier, comeback: Comeback.multiplier, gear: best)
        #expect(abs((stacked.progression + stacked.memory) / plain.progression - 8.91) < 1e-9)
    }

    @Test("A creatine shake as well makes it 7.623")
    func worstCaseWithAShake() throws {
        #expect(ItemDrinking.boostMultiplier == 1.1)
        let plain = try returning()
        let stacked = try returning(energy: freshLegs, weekend: BonusWeekend.multiplier, comeback: Comeback.multiplier,
                                    drink: ItemDrinking.boostMultiplier, gear: ironbound)
        #expect(abs((stacked.progression + stacked.memory) / plain.progression - 7.623) < 1e-9)
    }

    /// A potion waits for a session without the comeback bonus, and a session
    /// uses one drink at most, so neither case above can be passed.
    @Test("A Bonus XP Potion in the comeback bonus's place makes the same 6.93")
    func worstCaseWithAPotion() throws {
        let plain = try returning()
        let stacked = try returning(energy: freshLegs, weekend: BonusWeekend.multiplier, drink: ItemDrinking.potionMultiplier, gear: ironbound)
        #expect(abs((stacked.progression + stacked.memory) / plain.progression - 6.93) < 1e-9)
    }

    /// Months ago, so the skill has fallen as far as it can.
    private func oldPeak(level: Int) -> DerivedAwardEntry {
        DerivedAwardEntry(id: "peak", occurredAt: at.addingTimeInterval(-300 * 86_400),
            scoringVersion: ScoringVersion.current.id, xpBySkill: [.chest: Double(LevelCurve.xp(forLevel: level))], source: "health")
    }

    /// Muscle memory is worked out to close half the gap, so paid more than twice over it goes past the level the
    /// skill's own XP comes to. A little fading later the skill is still at that level or above it, with a higher
    /// one behind it, so comparing the two can never say that it stands at its best.
    @Test("Muscle memory alone is paid up to 3.63 times, which carries a skill past the rules' number")
    func muscleMemoryPastTheRulesNumber() throws {
        let drinkOrComeback = max(Comeback.multiplier * ItemDrinking.boostMultiplier, ItemDrinking.potionMultiplier)
        #expect(abs(freshLegs * BonusWeekend.multiplier * drinkOrComeback - 3.63) < 1e-9)

        let session = WorkoutEntry(id: "return", occurredAt: at, scoringVersion: ScoringVersion.current.id,
            exercises: [.init(id: "bench", sets: Array(repeating: .init(weightKilograms: 60, repetitions: 8, kind: .normal), count: 2),
                              attribution: [.init(skill: .chest, share: 1)])],
            energyMultiplier: freshLegs, bodyMassKilograms: 80, deleted: false, trainingMultiplier: BonusWeekend.multiplier,
            comebackMultiplier: Comeback.multiplier, drinkMultiplier: ItemDrinking.boostMultiplier)
        let fold = try Projection.folded(stream: [.derivedAward(oldPeak(level: 20)), .workout(session)], versions: ScoringVersion.registry,
            decaySpeeds: [.init(startsAt: at.addingTimeInterval(-400 * 86_400), speed: .normal)], keepsXPChanges: true)
        let back = try #require(try fold.snapshot(evaluateDecayThrough: at).totals[.chest])
        #expect(back.level > back.peakLevel)

        let later = try fold.snapshot(evaluateDecayThrough: at.addingTimeInterval(14 * 86_400))
        let faded = try #require(later.totals[.chest]), bests = try #require(later.bestsHeld)
        #expect(faded.level >= faded.peakLevel && faded.level < back.level)
        #expect(faded.hasFaded && bests.level(of: faded) == back.level)
    }

    @Test("A weekend pays 1.5 times and nothing past 2 is ever accepted")
    func weekendCeilingIsEnforced() throws {
        let ceiling = 2.0
        #expect(BonusWeekend.multiplier == 1.5)
        #expect(BonusWeekend.multiplier <= ceiling)
        for weekend in [ceiling.nextUp, BonusWeekend.multiplier * Comeback.multiplier, 6] {
            #expect(throws: Projection.Error.invalidEntry) { try returning(weekend: weekend) }
            #expect(throws: Projection.Error.invalidEntry) {
                try Projection.replay(stream: [.derivedAward(.init(id: "activity", occurredAt: at, scoringVersion: ScoringVersion.current.id,
                    xpBySkill: [.endurance: 100], source: "activity", trainingMultiplier: weekend))],
                    versions: ScoringVersion.registry, evaluateDecayThrough: at)
            }
        }
        // The one live combination decision 2 names: a comeback, on fresh
        // legs, on a bonus weekend. Shipped on purpose.
        let plain = try returning(), live = try returning(energy: freshLegs, weekend: BonusWeekend.multiplier, comeback: Comeback.multiplier)
        #expect(abs(live.progression / plain.progression - 3.3) < 1e-9)
    }
}
