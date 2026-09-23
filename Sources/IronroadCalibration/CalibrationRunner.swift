import Foundation
import IronroadCore

/// An offline, chronological experiment. The only input I/O is loading the
/// committed fixtures once when constructing a runner; careers make no writes.
public struct CalibrationRunner {
    public typealias UnitDraw = (_ seed: Int, _ sourceOrdinal: Int, _ itemID: String) -> Double
    private let manifest: CalibrationManifest
    private let fixtures: Result<[String: CalibrationFixture], any Error>
    private let unitDraw: UnitDraw?
    private static let skills = Skill.allCases.sorted { $0.rawValue < $1.rawValue }
    private static let targets = [2, 5, 10, 20, 30, 50, 80, 90, 95, 99]

    public init(manifest: CalibrationManifest, repositoryRoot: URL, unitDraw: UnitDraw? = nil) {
        self.manifest = manifest
        self.unitDraw = unitDraw
        fixtures = Result {
            try Dictionary(uniqueKeysWithValues: Set(manifest.schedules.flatMap(\.fixtures)).sorted().map {
                ($0, try CalibrationFixtures.load(named: $0, repositoryRoot: repositoryRoot))
            })
        }
    }

    public func runCareer(candidate: CalibrationCandidate, schedule: CalibrationManifest.Schedule,
                          seed: Int, variant: String = "primary", captureCurves: Bool = true) throws -> CalibrationCareer {
        try manifest.validate()
        try validate(candidate)
        guard seed >= 0, schedule.intervalDays.isFinite, schedule.intervalDays >= 1,
              ["primary", "pre-gear-quality", "never-equip", "delayed-equip", "absence-current", "absence-peak"].contains(variant)
        else { throw CalibrationError.invalid("Invalid career seed, schedule or variant") }
        let loaded = schedule.fixtures.isEmpty ? [:] : try fixtures.get()
        let mixed = try schedule.fixtures.map { name -> CalibrationFixture in
            guard let fixture = loaded[name] else { throw CalibrationError.invalid("Missing schedule fixture: \(name)") }
            return fixture
        }
        let start = Date(timeIntervalSince1970: manifest.startUnixSeconds)
        let version = candidate.version
        let reference = manifest.qualityReference
        let referenceExercise = LiftingXP.Exercise(id: "reference", sets: Array(repeating:
            .init(weightKilograms: reference.weight, repetitions: reference.repetitions, kind: .normal),
            count: reference.sets), attribution: [.init(skill: .chest, share: 1)])
        let qref = Self.sum(try WorkoutScoring.calculate(exercises: [referenceExercise], at: start,
            version: version, totalsBefore: [:], bodyMassKilograms: reference.mass).progressionBeforeEnergy.xpBySkill)
        guard qref.isFinite, qref > 0 else { throw CalibrationError.invalid("Reference quality must be finite and positive") }
        var accumulator = Projection.Accumulator(versions: [version.id: version])
        var acquired: [String: Int] = [:]
        var equipped: [CalibrationItem] = []
        var barbellEquipped = false
        var duplicates = 0
        var firstItem: Double?
        var firstUpgrade: Double?
        var tierDays: [String: Double] = [:]
        var reached: [String: CalibrationMilestone] = [:]
        var checkpoints: [String: CalibrationCheckpoint] = [:]
        var earned = 0.0
        var intensityBase = 0.0
        var unmodified = 0.0
        var adjusted = 0.0
        var moves = 0
        var bankedUnits: Int64 = 0
        var expectedWins = 0.0
        var dry = 0
        var longestDry = 0
        var lastWinDay = 0.0
        var longestDryDays = 0.0
        var workouts = 0
        var ordinal = 0
        var day = 0.0
        var dayIndex = 0
        let checkpointDays = manifest.checkpointDays.sorted()
        let observationDays = captureCurves ? CalibrationCurves.observationDays(manifest: manifest) : []
        var observationIndex = 0
        var curvePoints: [CalibrationCurvePoint] = []
        let delay = manifest.equipDelayWorkouts + (variant == "delayed-equip" ? 1 : 0)
        let isAbsence = variant.hasPrefix("absence-")
        let usesPeak = variant == "absence-peak"
        let barbellID = EquipmentCatalog.ironboundBarbell.id.rawValue

        func checkpoint(_ name: String, day: Double) throws -> CalibrationCheckpoint {
            let totals = try accumulator.totals(evaluateDecayThrough: start.addingTimeInterval(day * 86_400))
            let chest = totals[.chest] ?? SkillTotals(skill: .chest, earned: 0, granted: 0)
            let level = usesPeak ? chest.peakLevel : chest.level
            let active = equipped.filter { level >= $0.requiredLevel }
            let factor = barbellEquipped ? EquipmentCatalog.ironboundBarbell.xpBoosts.reduce(1) { $0 * $1.multiplier }
                : try Self.factor(active)
            return CalibrationCheckpoint(name: name, day: day, workouts: workouts,
                skills: Self.skills.map { skill in
                    let total = totals[skill] ?? SkillTotals(skill: skill, earned: 0, granted: 0)
                    return CalibrationSkillPoint(skill: skill.rawValue, xp: total.total, level: total.level,
                        peakLevel: total.peakLevel, earned: total.earned, muscleMemory: total.muscleMemory, decayed: total.decayed)
                }, gearFactor: factor, ownedItems: acquired.count, equippedItems: active.count + (barbellEquipped ? 1 : 0),
                duplicateWins: duplicates, earnedXP: earned, intensityBaseXP: intensityBase,
                unmodifiedBaseXP: unmodified, adjustedBaseXP: adjusted,
                movePoints: moves, kinetics: Int(bankedUnits / Kinetics.unitsPerCoin),
                kineticsRemainderXP: Double(bankedUnits % Kinetics.unitsPerCoin) / Double(Kinetics.unitsPerXP))
        }

        func observe(_ day: Double) throws {
            let point = try checkpoint("curve", day: day)
            curvePoints.append(.init(day: day, xp: point.skills.map(\.xp), levels: point.skills.map(\.level),
                                     gearFactor: point.gearFactor, kinetics: point.kinetics))
        }
        if captureCurves {
            try observe(0)
            observationIndex = 1
        }

        while day <= manifest.horizonDays {
            // Strictly earlier instants see only completed workouts; equality
            // waits until the next iteration so the same-day workout is included.
            while observationIndex < observationDays.count && observationDays[observationIndex] < day {
                try observe(observationDays[observationIndex])
                observationIndex += 1
            }
            // Checkpoints never advance the scoring state; the live fold only
            // moves when its next actual workout arrives.
            while dayIndex < checkpointDays.count && checkpointDays[dayIndex] < day {
                let point = checkpointDays[dayIndex]
                let name = Self.dayName(point)
                checkpoints[name] = try checkpoint(name, day: point)
                dayIndex += 1
            }
            defer { day += schedule.intervalDays; ordinal += 1 }
            if isAbsence && day >= manifest.sensitivities.absenceStartDay && day < manifest.sensitivities.absenceEndDay { continue }
            let date = start.addingTimeInterval(day * 86_400)
            // Use the same Date round-trip as the existing milestone fixture.
            let eventDay = date.timeIntervalSince(start) / 86_400
            let before = try accumulator.totals(evaluateDecayThrough: date)
            let chest = before[.chest] ?? SkillTotals(skill: .chest, earned: 0, granted: 0)
            let level = usesPeak ? chest.peakLevel : chest.level
            equipped = variant == "never-equip" ? [] : try Self.eligibleLoadout(
                items: candidate.items, acquiredAt: acquired, level: level, workout: workouts, delay: delay)
            barbellEquipped = candidate.control == "registered-v2-barbell" && variant != "never-equip"
                && acquired[barbellID].map { workouts > $0 + delay } == true
            let factor = try Self.factor(equipped)
            if firstUpgrade == nil && (factor > 1 || barbellEquipped) { firstUpgrade = eventDay }

            let exercises: [LiftingXP.Exercise]
            let coordinates: [String: [WorkoutSetCoordinate]]
            let tags: [String: Set<String>]
            let mass: Double
            if mixed.isEmpty {
                let t = manifest.trajectory
                let best = t.mass * t.initialStrengthRatio * pow(t.finalStrengthRatio / t.initialStrengthRatio, min(day / t.growthDays, 1))
                exercises = [.init(id: "tracked", sets: Array(repeating: .init(weightKilograms: best * t.intensity,
                    repetitions: 30 * (1 / t.intensity - 1), kind: .normal), count: t.sets), attribution: [.init(skill: .chest, share: 1)])]
                coordinates = [:]
                mass = t.mass
                // The five-set reference has no Hevy template. Only this
                // explicitly synthetic control treats it as Chest/barbell.
                tags = ["barbell": ["tracked"]]
            } else {
                let fixture = mixed[ordinal % mixed.count]
                exercises = fixture.exercises
                coordinates = fixture.coordinatesByExerciseID
                mass = fixture.bodyMassKilograms
                // Mirror ScoringWorkoutProcessor's existing Hevy contract.
                let tagged = fixture.hevyMetadata.compactMap { id, metadata -> String? in
                    guard metadata.isCustom == false, metadata.primaryMuscleGroup == "chest",
                          metadata.type == "weight_reps", metadata.title?.localizedCaseInsensitiveContains("barbell") == true else { return nil }
                    return id
                }
                tags = ["barbell": Set(tagged)]
            }
            let modifiers: [String: [Skill: Double]]
            if candidate.control != nil {
                modifiers = EquipmentXPModifier.modifiers(equippedItemIDs: barbellEquipped ? [.ironboundBarbell] : [], taggedExerciseIDs: tags)
            } else {
                modifiers = Dictionary(uniqueKeysWithValues: exercises.map { exercise in
                    (exercise.id, Dictionary(uniqueKeysWithValues: Set(exercise.attribution.map(\.skill)).map { ($0, factor) }))
                })
            }
            let priorBests = accumulator.rollingBests
            let intensityExercises = exercises.map { exercise in
                LiftingXP.Exercise(id: exercise.id, sets: exercise.sets, attribution: exercise.attribution,
                                   rollingBest: priorBests[exercise.id])
            }
            intensityBase += Self.sum(try LiftingXP.calculate(exercises: intensityExercises, at: date,
                constants: version.lifting).xpBySkill)
            try accumulator.append(.workout(.init(id: "hit-\(ordinal)", occurredAt: date, scoringVersion: version.id,
                exercises: exercises, energyMultiplier: manifest.energyMultiplier, bodyMassKilograms: mass, deleted: false,
                modifiersByExerciseID: modifiers, sourceCoordinatesByExerciseID: coordinates)))
            guard let score = accumulator.lastWorkoutScoringResult else { throw CalibrationError.invalid("Missing workout scoring result") }
            let earnedWorkout = Self.sum(score.progressionBeforeEnergy.xpBySkill)
            let baseWorkout = Self.sum(score.unmodified.xpBySkill)
            let adjustedWorkout = Self.sum(score.baseBeforeP.xpBySkill)
            earned += earnedWorkout
            unmodified += baseWorkout
            adjusted += adjustedWorkout
            // Dictionary iteration in the released base row is not stable.
            // Sum ordered skill fields without rounding, using the same maths.
            let moveAward = Journey.movePoints(baseSessionXP: adjustedWorkout, multiplier: manifest.energyMultiplier)
            let (newMoves, moveOverflow) = moves.addingReportingOverflow(moveAward)
            guard !moveOverflow, [earned, intensityBase, unmodified, adjusted].allSatisfy({ $0.isFinite }) else {
                throw CalibrationError.invalid("Nonfinite or overflowing career aggregate")
            }
            moves = newMoves
            let forge = try Kinetics.forge(xp: earnedWorkout + Self.sum(score.rawMuscleMemoryBonus), bankedUnits: bankedUnits)
            bankedUnits += forge.eligibleUnits

            var won = false
            if candidate.control == "registered-v2-barbell" {
                let roll = try draw(seed: seed, sourceOrdinal: ordinal, itemID: barbellID)
                // The released v2 control skipped owned items; that behaviour was
                // once-only by design, kept local to this control rather than in
                // `EquipmentDropTable`, which has no notion of ownership at all.
                let chance = Self.releasedV2BarbellChance(baseWorkoutXP: baseWorkout)
                if acquired[barbellID] == nil {
                    expectedWins += chance
                    if roll < chance {
                        acquired[barbellID] = workouts
                        won = true
                    }
                }
            } else if candidate.control == nil {
                let quality = variant == "pre-gear-quality"
                    ? Self.sum(try WorkoutScoring.grade(baseXPBySkill: score.unmodified.xpBySkill, version: version,
                        totalsBefore: before).progressionBeforeEnergy) : earnedWorkout
                for item in candidate.items.sorted(by: { $0.id < $1.id }) {
                    let chance = try Self.entryChance(quality: quality, reference: qref, density: candidate.density, rate: item.rate)
                    expectedWins += chance
                    let roll = try draw(seed: seed, sourceOrdinal: ordinal, itemID: item.id)
                    if roll < chance {
                        won = true
                        if acquired[item.id] == nil { acquired[item.id] = workouts } else { duplicates += 1 }
                    }
                }
            }
            if won {
                if firstItem == nil { firstItem = eventDay }
                longestDryDays = max(longestDryDays, eventDay - lastWinDay)
                lastWinDay = eventDay
                dry = 0
            } else {
                dry += 1
                longestDry = max(longestDry, dry)
            }
            workouts += 1
            let after = accumulator.currentTotals
            for skill in Self.skills {
                let total = after[skill] ?? SkillTotals(skill: skill, earned: 0, granted: 0)
                for target in Self.targets where total.level >= target {
                    let key = "\(skill.rawValue)-\(target)"
                    if reached[key] == nil { reached[key] = .init(skill: skill.rawValue, level: target, day: eventDay, workouts: workouts) }
                }
            }
            let afterChest = after[.chest] ?? SkillTotals(skill: .chest, earned: 0, granted: 0)
            let eligibleLevel = usesPeak ? afterChest.peakLevel : afterChest.level
            for item in candidate.items where eligibleLevel >= item.requiredLevel {
                let key = "tier-\(item.tier)"
                if tierDays[key] == nil { tierDays[key] = eventDay }
            }
            if [1, 3, 10].contains(workouts) {
                let name = "workout-\(workouts)"
                checkpoints[name] = try checkpoint(name, day: eventDay)
            }
        }
        while dayIndex < checkpointDays.count {
            let point = checkpointDays[dayIndex]
            let name = Self.dayName(point)
            checkpoints[name] = try checkpoint(name, day: point)
            dayIndex += 1
        }
        while observationIndex < observationDays.count {
            try observe(observationDays[observationIndex])
            observationIndex += 1
        }
        longestDryDays = max(longestDryDays, manifest.horizonDays - lastWinDay)
        let final = try checkpoint("horizon", day: manifest.horizonDays)
        let finalChest = final.skills.first { $0.skill == "chest" }
        let finalLevel = (usesPeak ? finalChest?.peakLevel : finalChest?.level) ?? 1
        let finalEquipped = equipped.filter { finalLevel >= $0.requiredLevel }
        let names = [1, 3, 10].map { "workout-\($0)" } + checkpointDays.map(Self.dayName)
        let milestones = Self.skills.flatMap { skill in Self.targets.map { target in
            reached["\(skill.rawValue)-\(target)"] ?? .init(skill: skill.rawValue, level: target, day: nil, workouts: nil)
        } }
        guard expectedWins.isFinite else { throw CalibrationError.invalid("Nonfinite expected wins") }
        return CalibrationCareer(candidateID: candidate.id, scheduleID: schedule.id, variant: variant, seed: seed,
            horizonDays: manifest.horizonDays, checkpoints: names.compactMap { checkpoints[$0] }, milestones: milestones,
            firstItemDay: firstItem, firstUsableUpgradeDay: firstUpgrade, tierEligibilityDays: tierDays,
            longestDryWorkouts: longestDry, longestDryDays: longestDryDays, ownedItemIDs: acquired.keys.sorted(),
            equippedItemIDs: barbellEquipped ? [barbellID] : finalEquipped.map(\.id).sorted(), duplicateWins: duplicates,
            expectedEntryWins: expectedWins, finalGearFactor: final.gearFactor, failure: nil, curvePoints: curvePoints)
    }

    public func draw(seed: Int, sourceOrdinal: Int, itemID: String) throws -> Double {
        guard seed >= 0, sourceOrdinal >= 0 else { throw CalibrationError.invalid("Negative random stream seed or ordinal") }
        let value: Double
        if let unitDraw { value = unitDraw(seed, sourceOrdinal, itemID) }
        else {
            var stream = SeededStream(seed: UInt64(seed), name: "\(manifest.simulationVersion):workout-loot:\(itemID)", ordinals: [Int64(sourceOrdinal)])
            value = Double(stream.next() >> 11) / 9_007_199_254_740_992
        }
        guard value.isFinite, (0..<1).contains(value) else { throw CalibrationError.invalid("Unit draw must be finite in [0,1)") }
        return value
    }

    /// The released v2 Barbell formula, `min(0.25, xp / 5_000)`. Kept local
    /// to the `registered-v2-barbell` control so historical calibration
    /// comparisons stay faithful to what shipped, independent of any later
    /// retuning of `EquipmentDropTable.default` (Task 5b, 2026-09-23).
    static func releasedV2BarbellChance(baseWorkoutXP: Double) -> Double {
        min(0.25, baseWorkoutXP / 5_000)
    }

    public static func entryChance(quality: Double, reference: Double, density: Double, rate: Double) throws -> Double {
        guard quality.isFinite, quality >= 0, reference.isFinite, reference > 0,
              density.isFinite, density >= 0, rate.isFinite, rate >= 0,
              (quality + reference).isFinite, (density * rate).isFinite, density * rate < 1 else {
            throw CalibrationError.invalid("Invalid loot arithmetic")
        }
        let chance = density * rate * (quality / (quality + reference))
        guard chance.isFinite, (0..<1).contains(chance) else { throw CalibrationError.invalid("Invalid loot probability") }
        return chance
    }

    static func eligibleLoadout(items: [CalibrationItem], acquiredAt: [String: Int], level: Int,
                                workout: Int, delay: Int) throws -> [CalibrationItem] {
        var slots: [Int: CalibrationItem] = [:]
        for item in items.sorted(by: { $0.id < $1.id }) {
            guard item.factor.isFinite, item.factor > 0 else { throw CalibrationError.invalid("Invalid equipment factor") }
            guard level >= item.requiredLevel, let acquired = acquiredAt[item.id], workout > acquired + delay else { continue }
            if slots[item.slot].map({ item.factor > $0.factor }) ?? true { slots[item.slot] = item }
        }
        return slots.keys.sorted().compactMap { slots[$0] }
    }

    private static func factor(_ items: [CalibrationItem]) throws -> Double {
        let product = items.reduce(1) { $0 * $1.factor }
        guard product.isFinite, product > 0 else { throw CalibrationError.invalid("Nonfinite equipment product") }
        return product
    }

    private static func sum(_ values: [Skill: Double]) -> Double {
        skills.reduce(0) { $0 + (values[$1] ?? 0) }
    }

    private static func dayName(_ day: Double) -> String {
        "day-" + (day.rounded(.down) == day ? String(Int(day)) : String(day))
    }

    private func validate(_ candidate: CalibrationCandidate) throws {
        guard candidate.base.isFinite, candidate.base > 0, candidate.residualCoefficient.isFinite,
              candidate.residualCoefficient >= 0, candidate.density.isFinite, candidate.density >= 0,
              Set(candidate.items.map(\.id)).count == candidate.items.count,
              candidate.control == nil || ["registered-v2", "registered-v2-barbell"].contains(candidate.control!),
              candidate.items.allSatisfy({ !$0.id.isEmpty && $0.factor.isFinite && $0.factor > 0 && $0.slot >= 0
                  && $0.tier >= 0 && (1...99).contains($0.requiredLevel) && $0.rate.isFinite && $0.rate >= 0
                  && candidate.density * $0.rate < 1 }) else { throw CalibrationError.invalid("Invalid candidate parameters") }
    }
}
