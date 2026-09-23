import Foundation
import IronroadCore

public enum CalibrationSensitivities {
    public static func run(manifest m: CalibrationManifest, candidate c: CalibrationCandidate,
                           repositoryRoot: URL) throws -> [CalibrationSensitivity] {
        try m.validate()
        var panels: [CalibrationSensitivity] = []
        let start = Date(timeIntervalSince1970: m.startUnixSeconds)
        let reference = m.qualityReference
        func exercise(_ count: Int) -> LiftingXP.Exercise {
            .init(id: "reference", sets: Array(repeating: .init(weightKilograms: reference.weight,
                repetitions: reference.repetitions, kind: .normal), count: count), attribution: [.init(skill: .chest, share: 1)])
        }
        let qReference = try WorkoutScoring.calculate(exercises: [exercise(reference.sets)], at: start,
            version: c.version, totalsBefore: [:], bodyMassKilograms: reference.mass).progressionBeforeEnergy.xpBySkill[.chest] ?? 0
        func opportunity(_ q: Double) throws -> (expected: Double, any: Double) {
            let chances: [Double]
            if c.control == "registered-v2" { chances = [] }
            else if c.control == "registered-v2-barbell" { chances = [EquipmentDropTable.default.chance(for: .ironboundBarbell, baseWorkoutXP: q)] }
            else {
                chances = try c.items.map { try CalibrationRunner.entryChance(quality: q, reference: qReference, density: c.density, rate: $0.rate) }
            }
            return (chances.reduce(0, +), 1 - chances.reduce(1) { $0 * (1 - $1) })
        }
        func fixed(groups: [Int], gear: Double, duration: Double, level: Int) throws -> [String: Double] {
            var fold = Projection.Accumulator(versions: [c.version.id: c.version])
            if level > 1 {
                try fold.append(.grant(.init(id: "initial", occurredAt: start,
                    xpBySkill: [.chest: Double(LevelCurve.xp(forLevel: level))])))
            }
            var sets = 0
            var xp = 0.0
            var unmodified = 0.0
            var adjusted = 0.0
            var expected = 0.0
            var miss = 1.0
            var movePoints = 0
            var bank: Int64 = 0
            let totalSets = groups.reduce(0, +)
            for (index, count) in groups.enumerated() {
                sets += count
                let at = start.addingTimeInterval(duration * Double(sets) / Double(totalSets))
                try fold.append(.workout(.init(id: "bundle-\(index)", occurredAt: at, scoringVersion: c.version.id,
                    exercises: [exercise(count)], energyMultiplier: 1, bodyMassKilograms: reference.mass, deleted: false,
                    modifiersByExerciseID: ["reference": [.chest: gear]])))
                guard let scored = fold.lastWorkoutScoringResult else { throw CalibrationError.invalid("Missing fixed-input score") }
                let earned = sum(scored.progressionBeforeEnergy.xpBySkill)
                let unmodifiedXP = sum(scored.unmodified.xpBySkill)
                let baseXP = sum(scored.baseBeforeP.xpBySkill)
                xp += earned; unmodified += unmodifiedXP; adjusted += baseXP
                let roll = try opportunity(c.control == "registered-v2-barbell" ? unmodifiedXP : earned)
                expected += roll.expected; miss *= 1 - roll.any
                movePoints += Journey.movePoints(baseSessionXP: baseXP, multiplier: 1)
                let forged = try Kinetics.forge(xp: earned + sum(scored.rawMuscleMemoryBonus), bankedUnits: bank)
                bank += forged.eligibleUnits
            }
            return ["earnedXP": xp, "unmodifiedBaseXP": unmodified, "adjustedBaseXP": adjusted,
                    "expectedEntryWins": expected, "chanceAtLeastOneWin": 1 - miss,
                    "movePoints": Double(movePoints), "kinetics": Double(bank / Kinetics.unitsPerCoin),
                    "kineticsRemainderXP": Double(bank % Kinetics.unitsPerCoin) / Double(Kinetics.unitsPerXP),
                    "durationMinutes": duration / 60, "sets": Double(totalSets), "gearFactor": gear,
                    "initialLevel": Double(level), "qualityReference": qReference]
        }
        for gear in m.sensitivities.fixedGearFactors {
            for groups in m.sensitivities.splitGroups {
                panels.append(.init(candidateID: c.id, panel: "splitting", scenario: "groups\(groups.map(String.init).joined(separator: "_"))-gear\(gear)",
                    values: try fixed(groups: groups, gear: gear, duration: 15 * m.sensitivities.secondsPerSet, level: m.sensitivities.startingLevel),
                    note: "Fifteen identical sets; fixed loadout, chronological P, no acquired rewards. Both ladders permit this illustrative 8x loadout at level40."))
            }
            for (count, minutes) in [(15, 30), (30, 60), (15, 60)] {
                panels.append(.init(candidateID: c.id, panel: "work-and-idle", scenario: "\(count)-sets-\(minutes)-minutes-gear\(gear)",
                    values: try fixed(groups: [count], gear: gear, duration: Double(minutes * 60), level: m.sensitivities.startingLevel),
                    note: "Recorded elapsed time alone contributes no lifting XP."))
            }
            let level = gear == 1 ? 1 : m.sensitivities.startingLevel
            let before: [Skill: SkillTotals] = [.chest: .init(skill: .chest, earned: Double(LevelCurve.xp(forLevel: level)), granted: 0)]
            let score = try WorkoutScoring.calculate(exercises: [exercise(reference.sets)], at: start, version: c.version,
                totalsBefore: before, bodyMassKilograms: reference.mass, modifiersByExerciseID: ["reference": [.chest: gear]])
            let earned = sum(score.progressionBeforeEnergy.xpBySkill)
            for fraction in m.sensitivities.pbFractions { for categories in [1, 4] {
                let bonus = earned * fraction
                let actualBarbell = c.control == "registered-v2-barbell"
                let qualityWithoutBonus = actualBarbell ? sum(score.unmodified.xpBySkill) : earned
                let qualityWithBonus = actualBarbell ? qualityWithoutBonus : earned + bonus
                let excluding = try opportunity(qualityWithoutBonus)
                let including = try opportunity(qualityWithBonus)
                let forge = try Kinetics.forge(xp: earned + bonus, bankedUnits: 0)
                panels.append(.init(candidateID: c.id, panel: "synthetic-personal-record", scenario: "pb\(fraction)-gear\(gear)-categories\(categories)",
                    values: ["earnedXP": earned + bonus, "baseEarnedXP": earned, "bonusXP": bonus, "recordCategories": Double(categories),
                        "gearFactor": gear, "level": Double(level), "qualityWithoutBonus": qualityWithoutBonus, "qualityWithBonus": qualityWithBonus,
                        "expectedWinsWithoutBonus": excluding.expected, "expectedWinsWithBonus": including.expected,
                        "chanceWithoutBonus": excluding.any, "chanceWithBonus": including.any, "kinetics": Double(forge.forged)],
                    note: "One externally specified exercise event, bonus after gear/P before neutral Energy. Four record categories still pay one exercise bonus; detection and career frequency are not modeled."
                        + (actualBarbell ? " The registered Barbell control retains its unmodified-XP drop basis, excluding gear, P and the hypothetical record bonus." : "")))
            } }
        }
        for level in [1, 30] {
            let totals = Dictionary(uniqueKeysWithValues: Skill.allCases.map {
                ($0, SkillTotals(skill: $0, earned: Double(LevelCurve.xp(forLevel: level)), granted: 0))
            })
            for modality in m.sensitivities.modalities {
                let base = try CardioXP.sessionXP(heartRate: modality.segments.map {
                    .init(beatsPerMinute: $0.heartRate, duration: $0.minutes * 60)
                }, reference: .init(maximumHeartRate: m.sensitivities.cardioMaximumHeartRate),
                    activeEnergyKilocalories: modality.activeKilocalories,
                    bodyMassKilograms: reference.mass, constants: c.version.cardio)
                let attributed = Dictionary(uniqueKeysWithValues: modality.attribution.map { (Skill(rawValue: $0.key)!, base.xp * $0.value) })
                let graded = try WorkoutScoring.grade(baseXPBySkill: attributed, version: c.version, totalsBefore: totals)
                var values = Dictionary(uniqueKeysWithValues: graded.progressionBeforeEnergy.map { ($0.key.rawValue + "XP", $0.value) })
                values["earnedXP"] = sum(graded.progressionBeforeEnergy)
                values["unattributedBaseXP"] = base.xp
                values["mepScale"] = c.version.cardio.mepScale
                values["minutes"] = modality.segments.reduce(0) { $0 + $1.minutes }
                values["movePoints"] = Double(Journey.movePoints(baseSessionXP: sum(attributed), multiplier: 1))
                panels.append(.init(candidateID: c.id, panel: "modality", scenario: "\(modality.id)-level\(level)", values: values,
                    note: "Synthetic Health inputs, zero ascent. Shared registered cardio scorer with explicit version constants. Heart-rate data selects the current Core path; calories are only a fallback when heart-rate data is absent. Muscle shares are the spec's experimental manifest map; the pinned master has no runtime modality map."))
            }
            for (skill, minutes) in [(Skill.prayer, m.sensitivities.prayerMinutes), (.flexibility, m.sensitivities.flexibilityMinutes)] {
                let base = try skill == .prayer
                    ? CardioXP.prayerXP(mindfulMinutes: minutes, constants: c.version.cardio)
                    : CardioXP.flexibilityXP(minutes: minutes, constants: c.version.cardio)
                let graded = try WorkoutScoring.grade(baseXPBySkill: [skill: base], version: c.version, totalsBefore: totals)
                panels.append(.init(candidateID: c.id, panel: "modality", scenario: "\(skill.rawValue)-level\(level)",
                    values: ["earnedXP": sum(graded.progressionBeforeEnergy), "unmodifiedBaseXP": base, "minutes": minutes,
                             "movePoints": Double(Journey.movePoints(baseSessionXP: base, multiplier: 1))],
                    note: "Registered v2 constants explicitly supplied. Flexibility rate25 is the code baseline, not a newly approved release rate."))
            }
        }
        for name in ["2026-09-04-verified-workout", "2026-09-09-deleted-test-workout", "full-body-a", "oli-and-chris"] {
            let fixture = try CalibrationFixtures.load(named: name, repositoryRoot: repositoryRoot)
            let score = try WorkoutScoring.calculate(exercises: fixture.exercises, at: fixture.occurredAt,
                version: c.version, totalsBefore: fixture.totalsBefore, bodyMassKilograms: fixture.bodyMassKilograms)
            let earned = sum(score.progressionBeforeEnergy.xpBySkill)
            var values = Dictionary(uniqueKeysWithValues: score.progressionBeforeEnergy.xpBySkill.map { ($0.key.rawValue + "XP", $0.value) })
            values["earnedXP"] = earned
            values["minutes"] = fixture.originalDuration / 60
            values["bodyMass"] = fixture.bodyMassKilograms
            values["kinetics"] = Double(try Kinetics.forge(xp: earned + sum(score.rawMuscleMemoryBonus), bankedUnits: 0).forged)
            panels.append(.init(candidateID: c.id, panel: "real-workout", scenario: name, values: values,
                note: "\(fixture.provenance.kind); raw fixtures use synthetic80kg, archived September inputs retain recorded109kg and stored before totals. Deleted September9 is offline evidence only."))
        }
        return panels
    }

    private static func sum(_ values: [Skill: Double]) -> Double {
        values.keys.sorted { $0.rawValue < $1.rawValue }.reduce(0) { $0 + values[$1]! }
    }
}
