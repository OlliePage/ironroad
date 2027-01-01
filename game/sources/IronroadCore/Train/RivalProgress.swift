import Foundation

/// Restoring the fold preserves fractional XP, prior performances and all the
/// fading clocks without replaying or repricing an earlier season.
struct RivalProgress: Codable, Sendable {
    var projection: Projection.Accumulator.TrainingCheckpoint
    var lastDay, previousEnd, returnStart, returnEnd: Date?
    var previousLifts: [String: RookLift] = [:]
    var previousMinutes = 0
    var energy = RecoveryEnergyRules.v3.initialBalance
    var lastReceipt: RivalReceipt?
    var items: [String: Int] = [:]
    var pets: Set<Skill> = []
    var rawEarned: [Skill: Double] = [:]
    var scrolls = 0
    var balances: [String: Int] = [:]

    init(opening: [String: Int], at date: Date) {
        var checkpoint = Projection.Accumulator(versions: ScoringVersion.registry).trainingCheckpoint
        for skill in Skill.allCases {
            guard let xp = opening[skill.rawValue], xp > 0 else { continue }
            checkpoint.granted[skill] = Double(xp)
            checkpoint.fed[skill] = date
            checkpoint.version[skill] = ScoringVersion.withOutfits.id
        }
        projection = checkpoint
    }

    mutating func train(_ slot: RivalSlot, at date: Date, equipped: [String],
                        sharedLifts: [String: [RookLift]]?, bonusWeekend: Bool) throws -> RivalDay {
        guard date.timeIntervalSince1970.isFinite, lastDay.map({ $0 < date }) ?? true else {
            throw Projection.Error.invalidEntry
        }
        let rules = RecoveryEnergyRules.v3
        let elapsed = date.timeIntervalSince(lastDay ?? date)
        let passive = Int(min(100, elapsed / rules.passiveInterval)) * rules.passivePointsPerInterval
        let sleep = RecoveryEnergyCalculator.sleepRestoration(
            asleepSeconds: Double(slot.sleep * 3600), awakeSeconds: nil, rules: rules)
        energy = RecoveryEnergyCalculator.clampedBalance(energy + passive + sleep, rules: rules)
        let startingEnergy = energy
        lastDay = date
        let version = ScoringVersion.withOutfits
        var fold = Projection.Accumulator(checkpoint: projection)
        let before = try fold.totals(evaluateDecayThrough: date)
        let levels = before.mapValues(\.peakLevel)
        let beforeLevels = before.byName(\.level)
        balances = before.byName { Int($0.total) }
        guard let work = RivalWork(slot: slot, levels: before.mapValues(\.level), energy: energy,
                                   lastMinutes: elapsed <= 90_000 ? previousMinutes : 0,
                                   last: previousLifts, shared: sharedLifts) else {
            previousMinutes = 0
            return .init(day: slot.day, xp: 0, minutes: 0, sleepHours: slot.sleep, energy: energy, kind: "Rest")
        }

        let id = "rival-\(Int(date.timeIntervalSince1970))"
        let end = date.addingTimeInterval(Double(work.minutes * 60))
        let mass = 75.0
        let multiplier = RecoveryEnergyXPCalculator.multiplier(for: RecoveryEnergyXPCalculator.tier(for: energy)).value
        let training = bonusWeekend ? BonusWeekend.multiplier : 1
        var gaps: [Comeback.PaidGap] = []
        if let returnStart, let returnEnd { gaps = [.init(startedAt: returnStart, endedAt: returnEnd)] }
        let comeback = Comeback.earned(start: date, previousEnd: previousEnd, paidGaps: gaps)
        let factor = comeback?.multiplier ?? 1
        var worn: [WornSlot: ItemID] = [:]
        for raw in equipped {
            guard let item = ItemCatalog.item(ItemID(rawValue: raw)), let slot = item.slot,
                  ItemCatalog.canEquip(item, levelsBySkill: levels) else { continue }
            worn[slot] = item.id
        }
        let base: [Skill: Double]
        var used: [ItemID] = []
        if let evidence = work.cardio {
            base = try ActivityScoring.score(evidence, version: version).skillShares
            used = version.skillGear?.used(worn: worn, levelsBySkill: levels,
                                           inSessionEarning: base, activity: evidence.activity) ?? []
            try fold.append(.derivedAward(.init(
                id: id, occurredAt: date, scoringVersion: version.id, xpBySkill: base, source: "activity",
                energyMultiplier: multiplier, trainingMultiplier: training, comebackMultiplier: factor,
                worn: worn, activity: evidence.activity)))
        } else {
            let exercises = work.exercises
            let gear = work.modifiers(exercises: exercises, worn: worn, levels: levels, version: version)
            try fold.append(.workout(.init(
                id: id, occurredAt: date, scoringVersion: version.id, exercises: exercises,
                energyMultiplier: multiplier, bodyMassKilograms: mass, deleted: false,
                modifiersByExerciseID: gear.values, trainingMultiplier: training, comebackMultiplier: factor)))
            guard let result = fold.lastWorkoutScoringResult else { throw Projection.Error.invalidEntry }
            base = result.unmodified.xpBySkill
            if base.contains(where: { $0.key.isLifting && $0.value > 0 }) { used = gear.used }
        }

        let report = try fold.snapshot(evaluateDecayThrough: date)
        let after = report.totals
        // Pet odds read raw xp_event values, before Energy. The single-entry
        // fold has no earlier report rows, only their continuation state.
        let prior = rawEarned
        var rawXP = 0.0
        for event in report.xpEvents where event.kind == .earned {
            rawXP += event.xp
            rawEarned[event.skill, default: 0] += event.xp
        }
        let rewards = RivalRewards(base: base, activity: work.cardio?.activity, date: date,
                                   outfitBasis: fold.lastBaseAward?.outfitFindBasis, before: prior,
                                   after: rawEarned, petsOwned: pets, rawXP: rawXP, stream: slot.rewards)
        items.merge(rewards.items, uniquingKeysWith: +)
        pets.formUnion(rewards.pets)
        if rewards.scroll { scrolls += 1 }
        let receipt = RivalReceipt(
            sessionID: id, scoringVersion: version.id, energyVersion: rules.schemaVersion,
            dropVersion: SessionDropTable.default.version, petVersion: SkillPetRules.current.id,
            energy: multiplier, training: training, comeback: factor, worn: worn.values.map(\.rawValue).sorted(),
            bodyMassKilograms: mass, minutes: work.minutes, sleepHours: slot.sleep,
            plannedSeconds: work.cardio?.plannedSeconds, distanceMetres: work.cardio?.distanceMetres,
            averageWatts: work.cardio?.averageWatts, before: before.mapValues(\.total), after: after.mapValues(\.total),
            previous: previousLifts.filter { work.lifts?[$0.key] != nil }, base: base, rewards: rewards)
        lastReceipt = receipt
        var lines = work.lines
        for id in (work.lifts ?? [:]).keys.sorted() {
            guard let old = projection.bests[id], let best = report.rollingBests[id], best.peak > old.peak,
                  let lift = CanonicalLiftMovements.entry(for: id) else { continue }
            let kg = String(format: "%.1f", best.peak)
            lines.append("Personal best · \(lift.movement.name) · estimated max \(kg) kg")
        }
        projection = fold.trainingCheckpoint
        balances = after.byName { Int($0.total) }
        previousEnd = end
        previousMinutes = work.minutes
        if let comeback {
            returnStart = comeback.gapStartedAt
            returnEnd = date
        }
        if let lifts = work.lifts {
            previousLifts.merge(lifts.compactMapValues(\.last)) { _, latest in latest }
        }
        let cost = RecoveryEnergyCalculator.workoutCost(startedAt: date, endedAt: end, rules: rules)
        energy = RecoveryEnergyCalculator.clampedBalance(energy - cost, rules: rules)

        // Compare earned XP like RivalCalendar's xp_event query. Muscle memory
        // restores a skill but does not add to the competition score.
        var skillXP = [String: Double]()
        var earned = 0.0
        for skill in Skill.allCases {
            guard let old = before[skill], let new = after[skill] else { continue }
            earned += new.earned - old.earned
            let gain = new.total - old.total
            if gain > 0 { skillXP[skill.rawValue] = gain }
        }
        let session = RivalSession(
            id: id, date: date, title: work.title, activity: work.cardio?.activity,
            work: lines, lifts: work.lifts, skillXP: skillXP, beforeLevels: beforeLevels,
            afterLevels: after.byName(\.level), energyBefore: startingEnergy, energyAfter: energy, found: rewards.found,
            items: rewards.items.isEmpty ? nil : rewards.items, pets: rewards.pets.isEmpty ? nil : rewards.pets,
            scroll: rewards.scroll ? true : nil, wornDown: used.isEmpty ? nil : used.map(\.rawValue).sorted())
        return .init(day: slot.day, xp: Int(earned.rounded()), minutes: work.minutes, sleepHours: slot.sleep,
                     energy: startingEnergy, kind: work.title, workout: session)
    }
}

private extension Dictionary where Key == Skill, Value == SkillTotals {
    func byName<T>(_ transform: (SkillTotals) -> T) -> [String: T] {
        Dictionary<String, T>(uniqueKeysWithValues: map { ($0.key.rawValue, transform($0.value)) })
    }
}
