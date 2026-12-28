import Foundation

/// What the recording behind an award measured, read from its stored record,
/// so an activity saved before this existed shows its figures too. Each app
/// records different things, hence the optionals.
public struct ActivityMeasurementsPayload: Codable, Sendable, Equatable {
    /// Nil for a Hevy row: its window is the whole workout's, not its own.
    public let startedAt: Date?
    public let endedAt: Date
    public let activeSeconds: Double?
    public let elapsedSeconds: Double?
    public let distanceMetres: Double?
    public let averageWatts: Double?

    public init(
        startedAt: Date?, endedAt: Date, activeSeconds: Double?, elapsedSeconds: Double?,
        distanceMetres: Double?, averageWatts: Double?
    ) {
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.activeSeconds = activeSeconds
        self.elapsedSeconds = elapsedSeconds
        self.distanceMetres = distanceMetres
        self.averageWatts = averageWatts
    }
}

/// One skill's part of an award: `baseXP × weekend × comeback × Energy ×
/// (gearMultiplier ?? 1) × levelMultiplier × (neglectMultiplier ?? 1)` is
/// `earnedXP`, and muscle memory was added to that.
public struct ActivitySkillXPBasisPayload: Codable, Sendable, Equatable {
    /// `Skill.rawValue`, as `WorkoutXPAttributionPayload` carries it, so a
    /// skill this app does not know cannot stop the receipt decoding.
    public let skill: String
    /// How much of the activity's base XP this skill was paid.
    public let share: Double
    public let baseXP: Double
    /// The level held just before the activity. Nil when the rules give this
    /// skill no level multiplier.
    public let levelBefore: Int?
    public let levelMultiplier: Double
    /// What a muscle far behind the others was multiplied by as well, to catch
    /// up (`NeglectBonus`). Nil for every other skill.
    public let neglectMultiplier: Double?
    /// What the gear worn that day added (`SkillGearRules`). Nil for none, and
    /// then left out of the JSON. An app that does not know it finds the sum
    /// short and shows none (`multipliesOut`).
    public let gearMultiplier: Double?
    public let earnedXP: Double
    public let muscleMemoryXP: Double

    public init(
        skill: String, share: Double, baseXP: Double, levelBefore: Int?, levelMultiplier: Double,
        neglectMultiplier: Double? = nil, gearMultiplier: Double? = nil, earnedXP: Double, muscleMemoryXP: Double
    ) {
        self.skill = skill
        self.share = share
        self.baseXP = baseXP
        self.levelBefore = levelBefore
        self.levelMultiplier = levelMultiplier
        self.neglectMultiplier = neglectMultiplier
        self.gearMultiplier = gearMultiplier
        self.earnedXP = earnedXP
        self.muscleMemoryXP = muscleMemoryXP
    }
}

/// The sum behind an activity's XP. Where the rules priced its minutes,
/// `minuteXP × creditedMinutes × (paceFactor ?? 1) × (estimateShare ?? 1)`
/// is `baseXP`; an award scored from heart rate, or on the Flexibility curve,
/// carries `baseXP` alone.
public struct ActivityXPBasisPayload: Codable, Sendable, Equatable {
    /// The scoring version whose rules priced `baseXP`.
    public let scoringVersion: Int
    public let minuteXP: Double?
    public let referenceSpeedMetresPerSecond: Double?
    public let referenceWatts: Double?
    /// Minutes the distance takes at the reference speed, or the time itself
    /// when the activity was scored from power or from time alone.
    public let creditedMinutes: Double?
    /// `paceFactor` before the rules' lowest and highest limits.
    public let measuredPaceFactor: Double?
    /// What going faster or slower than the reference multiplied the minutes by.
    public let paceFactor: Double?
    /// The part of a measured activity's rate that a time-only estimate pays.
    public let estimateShare: Double?
    public let baseXP: Double
    public let weekendMultiplier: Double
    /// Nil without a comeback bonus, and then left out of the JSON. An app that
    /// does not know it finds the sum short and shows none (`multipliesOut`).
    public let comebackMultiplier: Double?
    public let energyMultiplier: Double
    /// Every skill the activity paid, the one paid most first.
    public let skills: [ActivitySkillXPBasisPayload]

    public init(
        scoringVersion: Int, minuteXP: Double?, referenceSpeedMetresPerSecond: Double?, referenceWatts: Double?,
        creditedMinutes: Double?, measuredPaceFactor: Double?, paceFactor: Double?, estimateShare: Double?,
        baseXP: Double, weekendMultiplier: Double, comebackMultiplier: Double? = nil, energyMultiplier: Double,
        skills: [ActivitySkillXPBasisPayload]
    ) {
        self.scoringVersion = scoringVersion
        self.minuteXP = minuteXP
        self.referenceSpeedMetresPerSecond = referenceSpeedMetresPerSecond
        self.referenceWatts = referenceWatts
        self.creditedMinutes = creditedMinutes
        self.measuredPaceFactor = measuredPaceFactor
        self.paceFactor = paceFactor
        self.estimateShare = estimateShare
        self.baseXP = baseXP
        self.weekendMultiplier = weekendMultiplier
        self.comebackMultiplier = comebackMultiplier
        self.energyMultiplier = energyMultiplier
        self.skills = skills
    }
}

extension ActivityMeasurementsPayload {
    public init(record: ActivityRecord) {
        self.init(
            startedAt: record.windowIsExact ? record.windowStart : nil, endedAt: record.windowEnd,
            activeSeconds: record.activeSeconds, elapsedSeconds: record.elapsedSeconds,
            distanceMetres: record.distanceMetres, averageWatts: record.averageWatts)
    }
}

extension ActivityXPBasisPayload {
    /// Works an award's sum back out of what was stored. The record is scored
    /// again by the rules that priced it. Nil as soon as anything disagrees with
    /// a stored figure, so a receipt shows no sum rather than a wrong one.
    ///
    /// `gradedLevels` are the levels kept with the award. Without them each is
    /// read from what the skill earned: `earned ÷ (base × weekend × comeback ×
    /// Energy)` must be the multiplier of one whole level. A bonus left out here
    /// is not always caught by that: twice what level 66 pays is what level 99
    /// pays.
    ///
    /// `earned` and `muscleMemory` are as the receipt shows them, after both
    /// bonuses and Energy. `rules` priced the base; `grading` holds the level
    /// multipliers.
    public static func workingOut(
        record: ActivityRecord, method: ActivityScoreMethod, rules: ScoringVersion, grading: ScoringVersion,
        baseXP: [Skill: Double], earned: [Skill: Double], muscleMemory: [Skill: Double],
        weekendMultiplier: Double, comebackMultiplier: Double? = nil, energyMultiplier: Double,
        gradedLevels: [Skill: GradedLevel]? = nil
    ) -> ActivityXPBasisPayload? {
        let memory = muscleMemory.filter { $0.value > 0 }
        guard Set(earned.keys) == Set(baseXP.keys), memory.keys.allSatisfy({ baseXP[$0] != nil }),
              let pricing = Pricing(record: record, method: method, rules: rules, storedBaseXP: baseXP) else { return nil }

        let scale = weekendMultiplier * (comebackMultiplier ?? 1) * energyMultiplier
        var skills: [ActivitySkillXPBasisPayload] = []
        for (skill, base) in paidMostFirst(baseXP) {
            let earnedXP = earned[skill] ?? 0
            let base = grading.activityBaseXP(base, for: skill)
            let gear = gradedLevels?[skill]?.gear
            guard let held = levelHeld(earning: earnedXP, from: base * scale * (gear ?? 1), skill: skill, version: grading,
                                       stored: gradedLevels?[skill]) else { return nil }
            skills.append(ActivitySkillXPBasisPayload(
                skill: skill.rawValue, share: base / pricing.baseXP, baseXP: base, levelBefore: held.level,
                levelMultiplier: held.multiplier, neglectMultiplier: held.neglect, gearMultiplier: gear, earnedXP: earnedXP,
                muscleMemoryXP: memory[skill] ?? 0))
        }
        let basis = ActivityXPBasisPayload(
            scoringVersion: rules.id, minuteXP: pricing.minuteXP, referenceSpeedMetresPerSecond: pricing.referenceSpeed,
            referenceWatts: pricing.referenceWatts, creditedMinutes: pricing.minutes,
            measuredPaceFactor: pricing.measuredFactor, paceFactor: pricing.factor, estimateShare: pricing.estimateShare,
            baseXP: pricing.baseXP, weekendMultiplier: weekendMultiplier, comebackMultiplier: comebackMultiplier,
            energyMultiplier: energyMultiplier, skills: skills)
        return basis.multipliesOut ? basis : nil
    }

    /// What the bonuses and Energy together multiplied every skill's base by.
    var scale: Double { weekendMultiplier * (comebackMultiplier ?? 1) * energyMultiplier }

    /// Whether the figures come to the XP they explain. A phone asks again
    /// before it prints them: a step a newer server added, which this app has no
    /// line for, then hides the sum instead of leaving it short.
    var multipliesOut: Bool {
        if let minuteXP, let creditedMinutes {
            let factor = paceFactor ?? 1
            let share = estimateShare ?? 1
            let priced = minuteXP * creditedMinutes * factor * share
            guard SkillSetLedgerResolver.reconciles(priced, baseXP) else { return false }
        }
        return skills.allSatisfy { line in
            let geared = line.baseXP * scale * (line.gearMultiplier ?? 1)
            return SkillSetLedgerResolver.reconciles(
                geared * line.levelMultiplier * (line.neglectMultiplier ?? 1), line.earnedXP)
        }
    }

    /// The skill paid most, which in cardio takes the whole base, then the rest
    /// in the app's own order.
    private static func paidMostFirst(_ baseXP: [Skill: Double]) -> [(skill: Skill, base: Double)] {
        let paid = Skill.allCases.compactMap { skill in baseXP[skill].map { (skill: skill, base: $0) } }
        guard let most = paid.max(by: { $0.base < $1.base }) else { return [] }
        return [most] + paid.filter { $0.skill != most.skill }
    }

    /// The level that turns `base` into `earned`, and what catching up added to
    /// it. The level is nil for a skill these rules give no multiplier, which
    /// must then have earned its base. The whole result is nil when the stored
    /// level does not come to `earned`; without one, when no level fits or more
    /// than one does.
    private static func levelHeld(
        earning earned: Double, from base: Double, skill: Skill, version: ScoringVersion, stored: GradedLevel?
    ) -> (level: Int?, multiplier: Double, neglect: Double?)? {
        guard version.skillsTakingLevelMultiplier.contains(skill) else {
            return SkillSetLedgerResolver.reconciles(earned, base) ? (nil, 1, nil) : nil
        }
        if let stored {
            let own = version.levelMultiplier(for: skill, atLevel: stored.level)
            guard SkillSetLedgerResolver.reconciles(earned, base * stored.multiplier) else { return nil }
            if SkillSetLedgerResolver.reconciles(stored.multiplier, own) { return (stored.level, own, nil) }
            return stored.multiplier > own ? (stored.level, own, stored.multiplier / own) : nil
        }
        // A muscle catching up earns what a higher level would, so under these
        // rules its XP would name the wrong one.
        guard version.neglect == nil else { return nil }
        let levels = (LevelCurve.minimumLevel...LevelCurve.maximumLevel).filter { level in
            SkillSetLedgerResolver.reconciles(earned, base * version.levelMultiplier(for: skill, atLevel: level))
        }
        guard levels.count == 1, let level = levels.first else { return nil }
        return (level, version.levelMultiplier(for: skill, atLevel: level), nil)
    }
}

/// How the rules priced an award's base XP, once scoring its record again has
/// come to the stored figures.
private struct Pricing {
    var baseXP: Double
    var minuteXP: Double?
    var referenceSpeed: Double?
    var referenceWatts: Double?
    var minutes: Double?
    var measuredFactor: Double?
    var factor: Double?
    var estimateShare: Double?

    init?(record: ActivityRecord, method: ActivityScoreMethod, rules version: ScoringVersion, storedBaseXP: [Skill: Double]) {
        guard !storedBaseXP.isEmpty else { return nil }
        // The Flexibility curve goes by the minutes already credited that day,
        // which this record cannot say, so its stored base stands.
        guard method != .flexibilityMinutes else {
            baseXP = storedBaseXP.values.reduce(0, +)
            return
        }
        guard let rules = version.activity, let entry = rules.registry[record.activity],
              let score = try? ActivityScoring.score(record.evidence(), version: version), score.method == method,
              score.skillShares.count == storedBaseXP.count,
              score.skillShares.allSatisfy({ SkillSetLedgerResolver.reconciles($0.value, storedBaseXP[$0.key] ?? .nan) })
        else { return nil }
        baseXP = score.baseXP

        switch method {
        case .performanceDistance:
            guard let distance = record.distanceMetres, let active = record.activeSeconds,
                  let reference = entry.referenceSpeedMetresPerSecond else { return nil }
            minuteXP = entry.referenceMinuteXP(cardio: version.cardio, assumedMaximalMET: rules.assumedMaximalMET)
            referenceSpeed = reference
            minutes = distance / reference / 60
            measuredFactor = distance / active / reference
            factor = score.speedFactor
        case .performancePower:
            guard let watts = record.averageWatts, let active = record.activeSeconds,
                  let reference = entry.referenceWatts else { return nil }
            minuteXP = entry.referenceMinuteXPForPower(cardio: version.cardio, assumedMaximalMET: rules.assumedMaximalMET)
            referenceWatts = reference
            minutes = active / 60
            // Power is paid by the square of the speed factor it stands for.
            let measured = pow(watts / reference, 1.0 / 3.0)
            let limited = min(max(measured, rules.speedFactorFloor), rules.speedFactorCap)
            measuredFactor = measured * measured
            factor = limited * limited
        case .durationEstimate:
            guard let seconds = record.activeSeconds ?? record.elapsedSeconds else { return nil }
            minuteXP = ActivityScoring.Entry.minuteXP(
                met: entry.met, cardio: version.cardio, assumedMaximalMET: rules.assumedMaximalMET)
            minutes = seconds / 60
            estimateShare = rules.durationEstimateDiscount
        case .heartRateFallback:
            break
        case .flexibilityMinutes, .insufficientEvidence, .invalid:
            return nil
        }
    }
}
