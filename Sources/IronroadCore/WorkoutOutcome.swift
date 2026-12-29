import Foundation

public enum WorkoutOutcomeSource: String, Codable, Sendable, Equatable {
    case hevy
    case healthKit
}

public struct WorkoutOutcomeEnergyXP: Codable, Sendable, Equatable {
    public let status: RecoveryEnergyXPStatus
    public let tier: RecoveryEnergyXPTier?
    public let multiplierNumerator: Int
    public let multiplierDenominator: Int

    public init(
        status: RecoveryEnergyXPStatus,
        tier: RecoveryEnergyXPTier?,
        multiplierNumerator: Int,
        multiplierDenominator: Int
    ) {
        self.status = status
        self.tier = tier
        self.multiplierNumerator = multiplierNumerator
        self.multiplierDenominator = multiplierDenominator
    }

    public var multiplier: RecoveryEnergyXPMultiplier? {
        guard multiplierNumerator >= 0, multiplierDenominator > 0 else { return nil }
        return RecoveryEnergyXPMultiplier(
            numerator: multiplierNumerator,
            denominator: multiplierDenominator
        )
    }
}

public struct WorkoutOutcomeSkillAward: Codable, Sendable, Equatable {
    private enum CodingKeys: String, CodingKey {
        case skill, xpAwarded, totalXPBefore, totalXPAfter, levelBefore, levelAfter
        case muscleMemoryBonusXP, bestLevelBefore
    }

    public let skill: Skill
    public let xpAwarded: Double
    public let totalXPBefore: Double
    public let totalXPAfter: Double
    public let levelBefore: Int
    public let levelAfter: Int
    /// The share of `xpAwarded` this session paid at `MuscleMemory`'s
    /// multiplier for this skill, priced by the same Energy multiplier as
    /// `xpAwarded`. Zero when the skill earned no bonus this session.
    ///
    /// Additive: decoded with `decodeIfPresent` so a payload written before
    /// this field existed still decodes (as zero, i.e. no tag), and an old
    /// phone build simply ignores the extra key on a new payload.
    public let muscleMemoryBonusXP: Double
    /// The best this skill had been before the workout. Nil on a receipt from
    /// before it was kept, and where no level was gained. Additive as above.
    public let bestLevelBefore: Int?

    /// A level that was held once, lost and climbed back to. "Level up!" is
    /// only for a level never held before.
    public var isRegained: Bool { levelAfter > levelBefore && levelAfter <= (bestLevelBefore ?? levelBefore) }

    public init(
        skill: Skill,
        xpAwarded: Double,
        totalXPBefore: Double,
        totalXPAfter: Double,
        levelBefore: Int,
        levelAfter: Int,
        muscleMemoryBonusXP: Double = 0,
        bestLevelBefore: Int? = nil
    ) {
        self.skill = skill
        self.xpAwarded = xpAwarded
        self.totalXPBefore = totalXPBefore
        self.totalXPAfter = totalXPAfter
        self.levelBefore = levelBefore
        self.levelAfter = levelAfter
        self.muscleMemoryBonusXP = muscleMemoryBonusXP
        self.bestLevelBefore = bestLevelBefore
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        skill = try container.decode(Skill.self, forKey: .skill)
        xpAwarded = try container.decode(Double.self, forKey: .xpAwarded)
        totalXPBefore = try container.decode(Double.self, forKey: .totalXPBefore)
        totalXPAfter = try container.decode(Double.self, forKey: .totalXPAfter)
        levelBefore = try container.decode(Int.self, forKey: .levelBefore)
        levelAfter = try container.decode(Int.self, forKey: .levelAfter)
        muscleMemoryBonusXP = try container.decodeIfPresent(Double.self, forKey: .muscleMemoryBonusXP) ?? 0
        bestLevelBefore = try container.decodeIfPresent(Int.self, forKey: .bestLevelBefore)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(skill, forKey: .skill)
        try container.encode(xpAwarded, forKey: .xpAwarded)
        try container.encode(totalXPBefore, forKey: .totalXPBefore)
        try container.encode(totalXPAfter, forKey: .totalXPAfter)
        try container.encode(levelBefore, forKey: .levelBefore)
        try container.encode(levelAfter, forKey: .levelAfter)
        try container.encode(muscleMemoryBonusXP, forKey: .muscleMemoryBonusXP)
        try container.encodeIfPresent(bestLevelBefore, forKey: .bestLevelBefore)
    }
}

/// Effective current Stats at one causal transaction. These changes can be
/// signed and include skills outside the newly awarded workout.
public struct WorkoutOutcomeSkillProgression: Codable, Sendable, Equatable {
    public let skill: Skill
    public let totalXPBefore: Double
    public let totalXPAfter: Double
    public let levelBefore: Int
    public let levelAfter: Int

    public init(skill: Skill, totalXPBefore: Double, totalXPAfter: Double, levelBefore: Int, levelAfter: Int) {
        self.skill = skill
        self.totalXPBefore = totalXPBefore
        self.totalXPAfter = totalXPAfter
        self.levelBefore = levelBefore
        self.levelAfter = levelAfter
    }

    public var xpChange: Double { totalXPAfter - totalXPBefore }
    public var levelChange: Int { levelAfter - levelBefore }
    /// Worth a row: a level or at least one whole XP moved. A skill past its
    /// grace period fades by a fraction of an XP between any two reads.
    public var isVisibleChange: Bool { levelChange != 0 || abs(xpChange).rounded(.toNearestOrEven) >= 1 }
}

public struct WorkoutOutcomeProgressionSnapshot: Codable, Sendable, Equatable {
    public let asOf: Date
    public let skills: [WorkoutOutcomeSkillProgression]
    /// The best that each one that rose had been before the workout: every skill, awarded or not, and Power.
    /// None on a receipt from before they were kept.
    public let bests: [LevelUpSubject: Int]

    public init(asOf: Date, skills: [WorkoutOutcomeSkillProgression], bests: [LevelUpSubject: Int] = [:]) {
        self.asOf = asOf
        self.skills = skills
        self.bests = bests
    }

    private enum CodingKeys: String, CodingKey { case asOf, skills, bests }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        asOf = try container.decode(Date.self, forKey: .asOf)
        skills = try container.decode([WorkoutOutcomeSkillProgression].self, forKey: .skills)
        bests = try (container.decodeIfPresent([String: Int].self, forKey: .bests) ?? [:]).reduce(into: [:]) { bests, row in
            if let subject = LevelUpSubject(rawValue: row.key) { bests[subject] = row.value }
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(asOf, forKey: .asOf)
        try container.encode(skills, forKey: .skills)
        if !bests.isEmpty, encoder.userInfo[WorkoutOutcomePayload.omitBestsFromEncoding] as? Bool != true {
            try container.encode(Dictionary(uniqueKeysWithValues: bests.map { ($0.key.rawValue, $0.value) }), forKey: .bests)
        }
    }

    public var levelIncreases: [WorkoutOutcomeSkillProgression] { skills.filter { $0.levelChange > 0 } }
    public var levelFalls: [WorkoutOutcomeSkillProgression] { skills.filter { $0.levelChange < 0 } }
}

/// A reference to the workout's unopened drop, never its contents: item,
/// quantity, rarity and roll appear only once the drop is opened. `dropID` is
/// the workout id `POST /drops/{workoutID}/open` takes, because a workout's
/// drop is its one session-drop bundle (`nt-reward-reveal`).
/// `clueCasket` says the bundle holds a completed clue scroll's casket; it is
/// encoded only when true, so an ordinary sealed reward keeps the design's
/// exact `{"state":"sealed","dropID":"…"}` form.
public enum WorkoutOutcomeReward: Sendable, Equatable, Codable {
    case sealed(dropID: String, clueCasket: Bool = false)

    private enum CodingKeys: String, CodingKey {
        case state
        case dropID
        case clueCasket
    }

    private enum State: String, Codable {
        case sealed
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard try container.decode(State.self, forKey: .state) == .sealed else {
            throw DecodingError.dataCorruptedError(
                forKey: .state,
                in: container,
                debugDescription: "Unsupported reward state."
            )
        }
        self = .sealed(
            dropID: try container.decode(String.self, forKey: .dropID),
            clueCasket: try container.decodeIfPresent(Bool.self, forKey: .clueCasket) ?? false
        )
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .sealed(let dropID, let clueCasket):
            try container.encode(State.sealed, forKey: .state)
            try container.encode(dropID, forKey: .dropID)
            if clueCasket { try container.encode(true, forKey: .clueCasket) }
        }
    }
}

public enum WorkoutOutcomeValidationError: Error, Sendable, Equatable {
    case unsupportedSchemaVersion(Int)
    case invalidEventID
    case invalidSourceIdentifier
    case invalidWorkout
    case invalidTimestamp
    case invalidEnergy
    case invalidXP
    case invalidSkillOrder
    case inconsistentSkillAward
    case inconsistentTotals
    case invalidLevel
    case inconsistentPresentation
    case invalidReward
    case invalidPetWins
}

public enum WorkoutOutcomeIdentifiers {
    public static func isValidEventID(_ value: String) -> Bool {
        guard value.utf8.count == 36, value.hasPrefix("evt_") else { return false }
        return value.dropFirst(4).allSatisfy {
            ($0 >= "0" && $0 <= "9") || ($0 >= "a" && $0 <= "f")
        }
    }
}

public struct WorkoutOutcomePayload: Codable, Sendable, Equatable, Identifiable {
    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case id
        case source
        case sourceWorkoutID
        case workoutID
        case workoutTitle
        case occurredAt
        case finalizedAt
        case energyXP
        case bonusWeekend
        case comeback
        case totalXP
        case totalLevelBefore
        case totalLevelAfter
        case skillAwards
        case progression
        case reward
        case presentation
        case seenAt
        case kinetics
        case petWins
        case brokenGear
    }

    public let schemaVersion: Int
    public let id: String
    public let source: WorkoutOutcomeSource
    public let sourceWorkoutID: String
    public let workoutID: String?
    public let workoutTitle: String
    public let occurredAt: Date
    public let finalizedAt: Date
    public let energyXP: WorkoutOutcomeEnergyXP
    public let bonusWeekend: BonusWeekend?
    public let comeback: Comeback?
    public let totalXP: Double
    public let totalLevelBefore: Int
    public let totalLevelAfter: Int
    public let skillAwards: [WorkoutOutcomeSkillAward]
    /// Required in schema 2. Schema 1 retains its original award/delta identity.
    public let progression: WorkoutOutcomeProgressionSnapshot?
    public let reward: WorkoutOutcomeReward?
    public let presentation: WorkoutOutcomePresentationPayload
    public let seenAt: Date?
    public let kinetics: KineticsForgeReceipt?
    /// Accepted permanent pet rows for this exact source workout, terminal only.
    /// Empty for legacy payloads; carries evidence, never a fresh reward roll.
    public let petWins: [Skill]
    /// The gear this workout wore to 0, now off the body (`GearWear`).
    public let brokenGear: [ItemID]

    public init(
        schemaVersion: Int = 1,
        id: String,
        source: WorkoutOutcomeSource,
        sourceWorkoutID: String,
        workoutID: String?,
        workoutTitle: String,
        occurredAt: Date,
        finalizedAt: Date,
        energyXP: WorkoutOutcomeEnergyXP,
        totalXP: Double,
        totalLevelBefore: Int,
        totalLevelAfter: Int,
        skillAwards: [WorkoutOutcomeSkillAward],
        reward: WorkoutOutcomeReward?,
        presentation: WorkoutOutcomePresentationPayload,
        seenAt: Date?,
        progression: WorkoutOutcomeProgressionSnapshot? = nil,
        kinetics: KineticsForgeReceipt? = nil,
        bonusWeekend: BonusWeekend? = nil,
        comeback: Comeback? = nil,
        petWins: [Skill] = [],
        brokenGear: [ItemID] = []
    ) {
        self.schemaVersion = schemaVersion
        self.id = id
        self.source = source
        self.sourceWorkoutID = sourceWorkoutID
        self.workoutID = workoutID
        self.workoutTitle = workoutTitle
        self.occurredAt = occurredAt
        self.finalizedAt = finalizedAt
        self.energyXP = energyXP
        self.bonusWeekend = bonusWeekend
        self.comeback = comeback
        self.totalXP = totalXP
        self.totalLevelBefore = totalLevelBefore
        self.totalLevelAfter = totalLevelAfter
        self.skillAwards = skillAwards
        self.progression = progression
        self.reward = reward
        self.presentation = presentation
        self.seenAt = seenAt
        self.kinetics = kinetics
        self.petWins = petWins
        self.brokenGear = brokenGear
    }

    @discardableResult
    public func validated() throws -> Self {
        try validateWorkoutOutcome(self)
        return self
    }

    /// The best that a skill which rose had been before the workout. One that rose beside it, as when fading is
    /// undone, has no award to say. Nil on a receipt from before it was kept.
    public func bestBefore(_ skill: Skill) -> Int? {
        skillAwards.first { $0.skill == skill }?.bestLevelBefore ?? progression?.bests[.skill(skill)]
    }

    /// Leaves `bonusWeekend`, `comeback` and `petWins` out, for an installed
    /// app that refuses an outcome with a key it does not know.
    public static let omitExtrasFromEncoding = CodingUserInfoKey(rawValue: "ironroad.omitOutcomeExtras")!
    /// Leaves `brokenGear` out, for one that knows those three and not this.
    public static let omitBrokenGearFromEncoding = CodingUserInfoKey(rawValue: "ironroad.omitBrokenGear")!
    /// The same for `progression.bests`.
    public static let omitBestsFromEncoding = CodingUserInfoKey(rawValue: "ironroad.omitOutcomeBests")!

    /// An activity that settled after its own XP had landed was stored with the
    /// same totals before and after, so its result claims no change and no
    /// levels. Stored rows are never rewritten: whoever reads such a receipt
    /// restores it here, as before = after − awarded. Any other receipt is
    /// returned as it stands. Two flat receipts for the same skill each count
    /// from the same total, so both can name one level: neither knows of the
    /// other, and the level was reached with both.
    public func restoringProgressionBeforeAward() -> WorkoutOutcomePayload {
        guard schemaVersion == 2, source == .healthKit, ActivityAwards.isActivityAwardID(sourceWorkoutID),
              let progression, !skillAwards.isEmpty else { return self }
        let isFlat = skillAwards.allSatisfy { reconcilesOutcomeXP($0.totalXPBefore, $0.totalXPAfter) }
        // A total floored at zero cannot say what stood before the award.
        let isRecoverable = skillAwards.allSatisfy { $0.totalXPAfter >= $0.xpAwarded }
        guard isFlat, isRecoverable else { return self }

        let awards = skillAwards.map { award -> WorkoutOutcomeSkillAward in
            let before = award.totalXPAfter - award.xpAwarded
            return WorkoutOutcomeSkillAward(
                skill: award.skill, xpAwarded: award.xpAwarded,
                totalXPBefore: before, totalXPAfter: award.totalXPAfter,
                levelBefore: LevelCurve.level(forXP: Int(before.rounded(.down))), levelAfter: award.levelAfter,
                muscleMemoryBonusXP: award.muscleMemoryBonusXP, bestLevelBefore: award.bestLevelBefore
            )
        }
        let rows = progression.skills.map { row -> WorkoutOutcomeSkillProgression in
            guard let award = awards.first(where: { $0.skill == row.skill }) else { return row }
            return WorkoutOutcomeSkillProgression(
                skill: row.skill, totalXPBefore: award.totalXPBefore, totalXPAfter: row.totalXPAfter,
                levelBefore: award.levelBefore, levelAfter: row.levelAfter
            )
        }
        let restored = WorkoutOutcomePayload(
            schemaVersion: schemaVersion, id: id, source: source, sourceWorkoutID: sourceWorkoutID,
            workoutID: workoutID, workoutTitle: workoutTitle, occurredAt: occurredAt, finalizedAt: finalizedAt,
            energyXP: energyXP, totalXP: totalXP,
            totalLevelBefore: rows.reduce(0) { $0 + $1.levelBefore }, totalLevelAfter: totalLevelAfter,
            skillAwards: awards, reward: reward, presentation: presentation, seenAt: seenAt,
            progression: WorkoutOutcomeProgressionSnapshot(asOf: progression.asOf, skills: rows, bests: progression.bests),
            kinetics: kinetics, bonusWeekend: bonusWeekend, comeback: comeback, petWins: petWins,
            brokenGear: brokenGear
        )
        return (try? restored.validated()) ?? self
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        id = try container.decode(String.self, forKey: .id)
        source = try container.decode(WorkoutOutcomeSource.self, forKey: .source)
        sourceWorkoutID = try container.decode(String.self, forKey: .sourceWorkoutID)
        workoutID = try container.decodeIfPresent(String.self, forKey: .workoutID)
        workoutTitle = try container.decode(String.self, forKey: .workoutTitle)
        occurredAt = try container.decode(Date.self, forKey: .occurredAt)
        finalizedAt = try container.decode(Date.self, forKey: .finalizedAt)
        energyXP = try container.decode(WorkoutOutcomeEnergyXP.self, forKey: .energyXP)
        bonusWeekend = try container.decodeIfPresent(BonusWeekend.self, forKey: .bonusWeekend)
        comeback = try container.decodeIfPresent(Comeback.self, forKey: .comeback)
        totalXP = try container.decode(Double.self, forKey: .totalXP)
        totalLevelBefore = try container.decode(Int.self, forKey: .totalLevelBefore)
        totalLevelAfter = try container.decode(Int.self, forKey: .totalLevelAfter)
        skillAwards = try container.decode([WorkoutOutcomeSkillAward].self, forKey: .skillAwards)
        progression = try container.decodeIfPresent(WorkoutOutcomeProgressionSnapshot.self, forKey: .progression)
        reward = try container.decodeIfPresent(WorkoutOutcomeReward.self, forKey: .reward)
        presentation = try container.decode(WorkoutOutcomePresentationPayload.self, forKey: .presentation)
        seenAt = try container.decodeIfPresent(Date.self, forKey: .seenAt)
        kinetics = try container.decodeIfPresent(KineticsForgeReceipt.self, forKey: .kinetics)
        petWins = try container.decodeIfPresent([Skill].self, forKey: .petWins) ?? []
        brokenGear = try container.decodeIfPresent([ItemID].self, forKey: .brokenGear) ?? []
        try validateWorkoutOutcome(self)
    }

    public func encode(to encoder: Encoder) throws {
        try validateWorkoutOutcome(self)
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(schemaVersion, forKey: .schemaVersion)
        try container.encode(id, forKey: .id)
        try container.encode(source, forKey: .source)
        try container.encode(sourceWorkoutID, forKey: .sourceWorkoutID)
        try container.encode(workoutID, forKey: .workoutID)
        try container.encode(workoutTitle, forKey: .workoutTitle)
        try container.encode(occurredAt, forKey: .occurredAt)
        try container.encode(finalizedAt, forKey: .finalizedAt)
        try container.encode(energyXP, forKey: .energyXP)
        if encoder.userInfo[Self.omitExtrasFromEncoding] as? Bool != true {
            try container.encodeIfPresent(bonusWeekend, forKey: .bonusWeekend)
            try container.encodeIfPresent(comeback, forKey: .comeback)
            if !petWins.isEmpty { try container.encode(petWins, forKey: .petWins) }
        }
        if !brokenGear.isEmpty, encoder.userInfo[Self.omitBrokenGearFromEncoding] as? Bool != true {
            try container.encode(brokenGear, forKey: .brokenGear)
        }
        try container.encode(totalXP, forKey: .totalXP)
        try container.encode(totalLevelBefore, forKey: .totalLevelBefore)
        try container.encode(totalLevelAfter, forKey: .totalLevelAfter)
        try container.encode(skillAwards, forKey: .skillAwards)
        try container.encodeIfPresent(progression, forKey: .progression)
        try container.encode(reward, forKey: .reward)
        try container.encode(presentation, forKey: .presentation)
        try container.encode(seenAt, forKey: .seenAt)
        if encoder.userInfo[Kinetics.omitFromOutcomeEncoding] as? Bool != true {
            try container.encodeIfPresent(kinetics, forKey: .kinetics)
        }
    }
}

public func validateWorkoutOutcome(_ outcome: WorkoutOutcomePayload) throws {
    try outcome.kinetics?.validate()
    guard outcome.petWins == Skill.allCases.filter(Set(outcome.petWins).contains) else {
        throw WorkoutOutcomeValidationError.invalidPetWins
    }
    guard (1...2).contains(outcome.schemaVersion) else {
        throw WorkoutOutcomeValidationError.unsupportedSchemaVersion(outcome.schemaVersion)
    }
    guard WorkoutOutcomeIdentifiers.isValidEventID(outcome.id) else {
        throw WorkoutOutcomeValidationError.invalidEventID
    }
    guard isBoundedIdentifier(outcome.sourceWorkoutID),
          outcome.workoutID.map(isBoundedIdentifier) ?? true else {
        throw WorkoutOutcomeValidationError.invalidSourceIdentifier
    }
    do {
        try validateOutcomePlainText(outcome.workoutTitle, bytes: 1...128)
    } catch {
        throw WorkoutOutcomeValidationError.invalidWorkout
    }
    guard outcome.occurredAt.timeIntervalSince1970.isFinite,
          outcome.finalizedAt.timeIntervalSince1970.isFinite,
          outcome.finalizedAt >= outcome.occurredAt,
          outcome.seenAt.map({ $0.timeIntervalSince1970.isFinite && $0 >= outcome.finalizedAt }) ?? true else {
        throw WorkoutOutcomeValidationError.invalidTimestamp
    }
    try validateEnergy(outcome.energyXP)
    guard outcome.totalXP.isFinite, outcome.totalXP >= 0 else {
        throw WorkoutOutcomeValidationError.invalidXP
    }
    let levelRange = Skill.allCases.count...(Skill.allCases.count * LevelCurve.maximumLevel)
    guard levelRange.contains(outcome.totalLevelBefore),
          levelRange.contains(outcome.totalLevelAfter),
          (outcome.schemaVersion == 2 || outcome.totalLevelAfter >= outcome.totalLevelBefore) else {
        throw WorkoutOutcomeValidationError.invalidLevel
    }

    if outcome.schemaVersion == 1 {
        guard outcome.progression == nil else { throw WorkoutOutcomeValidationError.inconsistentTotals }
    } else {
        guard let snapshot = outcome.progression, snapshot.asOf == outcome.finalizedAt,
              snapshot.skills.map(\.skill) == Skill.allCases else {
            throw WorkoutOutcomeValidationError.inconsistentTotals
        }
        for row in snapshot.skills {
            guard row.totalXPBefore.isFinite, row.totalXPBefore >= 0, row.totalXPBefore < Double(Int.max),
                  row.totalXPAfter.isFinite, row.totalXPAfter >= 0, row.totalXPAfter < Double(Int.max),
                  row.levelBefore == LevelCurve.level(forXP: Int(row.totalXPBefore.rounded(.down))),
                  row.levelAfter == LevelCurve.level(forXP: Int(row.totalXPAfter.rounded(.down))) else {
                throw WorkoutOutcomeValidationError.inconsistentSkillAward
            }
        }
        guard snapshot.skills.reduce(0, { $0 + $1.levelBefore }) == outcome.totalLevelBefore,
              snapshot.skills.reduce(0, { $0 + $1.levelAfter }) == outcome.totalLevelAfter else {
            throw WorkoutOutcomeValidationError.inconsistentTotals
        }
    }

    var previousOrdinal = -1
    var seen = Set<Skill>()
    var awardTotal = 0.0
    var levelGain = 0
    for award in outcome.skillAwards {
        guard let ordinal = Skill.allCases.firstIndex(of: award.skill),
              ordinal > previousOrdinal,
              seen.insert(award.skill).inserted else {
            throw WorkoutOutcomeValidationError.invalidSkillOrder
        }
        previousOrdinal = ordinal
        guard award.xpAwarded.isFinite, award.xpAwarded > 0,
              award.totalXPBefore.isFinite, award.totalXPBefore >= 0,
              award.totalXPBefore < Double(Int.max),
              award.totalXPAfter.isFinite, award.totalXPAfter >= 0,
              award.totalXPAfter < Double(Int.max),
              award.muscleMemoryBonusXP.isFinite, award.muscleMemoryBonusXP >= 0,
              award.muscleMemoryBonusXP <= award.xpAwarded + 1e-8 else {
            throw WorkoutOutcomeValidationError.invalidXP
        }
        guard award.levelBefore == LevelCurve.level(forXP: Int(award.totalXPBefore.rounded(.down))),
              award.levelAfter == LevelCurve.level(forXP: Int(award.totalXPAfter.rounded(.down))),
              (outcome.schemaVersion == 2 ||
                (award.totalXPAfter >= award.totalXPBefore && award.levelAfter >= award.levelBefore &&
                 reconcilesOutcomeXP(award.totalXPAfter, award.totalXPBefore + award.xpAwarded))) else {
            throw WorkoutOutcomeValidationError.inconsistentSkillAward
        }
        if let snapshot = outcome.progression {
            guard let row = snapshot.skills.first(where: { $0.skill == award.skill }),
                  row.totalXPBefore == award.totalXPBefore, row.totalXPAfter == award.totalXPAfter,
                  row.levelBefore == award.levelBefore, row.levelAfter == award.levelAfter else {
                throw WorkoutOutcomeValidationError.inconsistentSkillAward
            }
        }
        awardTotal += award.xpAwarded
        levelGain += award.levelAfter - award.levelBefore
    }
    guard reconcilesOutcomeXP(outcome.totalXP, awardTotal),
          (outcome.schemaVersion == 2 || outcome.totalLevelAfter - outcome.totalLevelBefore == levelGain) else {
        throw WorkoutOutcomeValidationError.inconsistentTotals
    }

    do {
        try outcome.presentation.validated()
        guard outcome.presentation.category != .correction else { throw WorkoutOutcomeValidationError.inconsistentPresentation }
    } catch {
        throw WorkoutOutcomeValidationError.inconsistentPresentation
    }
    let hasLevel = outcome.progression.map { !$0.levelIncreases.isEmpty }
        ?? outcome.skillAwards.contains { $0.levelAfter > $0.levelBefore }
    if outcome.presentation.category == .levelUp, !hasLevel {
        throw WorkoutOutcomeValidationError.inconsistentPresentation
    }
    if outcome.presentation.category == .rewardReady, outcome.reward == nil {
        throw WorkoutOutcomeValidationError.inconsistentPresentation
    }
    if case .sealed(let dropID, _)? = outcome.reward, !isBoundedIdentifier(dropID) {
        throw WorkoutOutcomeValidationError.invalidReward
    }
}

private func validateEnergy(_ energy: WorkoutOutcomeEnergyXP) throws {
    guard let multiplier = energy.multiplier else {
        throw WorkoutOutcomeValidationError.invalidEnergy
    }
    let rules = RecoveryEnergyXPRules.v1
    switch energy.status {
    case .pending:
        throw WorkoutOutcomeValidationError.invalidEnergy
    case .neutralUnavailable:
        guard energy.tier == nil, multiplier == rules.normalMultiplier else {
            throw WorkoutOutcomeValidationError.invalidEnergy
        }
    case .applied:
        guard let tier = energy.tier,
              RecoveryEnergyXPCalculator.multiplier(for: tier, rules: rules) == multiplier else {
            throw WorkoutOutcomeValidationError.invalidEnergy
        }
    }
}

private func isBoundedIdentifier(_ value: String) -> Bool {
    !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        && value.utf8.count <= 256
}

private func reconcilesOutcomeXP(_ first: Double, _ second: Double) -> Bool {
    let tolerance = max(1e-8, max(abs(first), abs(second)) * 1e-12)
    return abs(first - second) <= tolerance
}

/// Normalises provider-authored workout labels before they enter a frozen
/// notification snapshot. Scoring remains unaffected by presentation limits.
public enum WorkoutOutcomeText {
    public static func sanitizedWorkoutTitle(_ value: String) -> String {
        let replacedControls = String(value.unicodeScalars.map { scalar in
            scalar.value < 0x20 || scalar.value == 0x7F ? " " : Character(String(scalar))
        })
        let collapsed = replacedControls
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
        let source = collapsed.isEmpty ? "Workout" : collapsed

        var result = ""
        for character in source {
            let candidate = result + String(character)
            guard candidate.utf8.count <= 128 else { break }
            result = candidate
        }
        return result.isEmpty ? "Workout" : result
    }
}

/// When a finished result is no longer news.
///
/// Apple Health can hand over a session weeks after it ended. A visible
/// workout notice lives for a day (the live outcomes design, 2 September
/// 2026), and counted from the end of such a session that day is already
/// over. So nobody is sent a notice or shown a banner for it: the result waits
/// unread in the app, with every level and drop it brought.
public enum WorkoutOutcomeNotices {
    public static let lifeSeconds: TimeInterval = 86_400

    public static func isTooLate(source: WorkoutOutcomeSource, occurredAt: Date, finalizedAt: Date) -> Bool {
        source == .healthKit && finalizedAt.timeIntervalSince(occurredAt) >= lifeSeconds
    }
}

extension WorkoutOutcomePayload {
    /// Whether the workout earned a whole XP. A run, ride or row inside it is paid under an
    /// id of its own: `totalXP` leaves that out, and only the skills it raised show it.
    public var earnedXP: Bool {
        totalXP >= 1 || progression?.skills.contains { $0.xpChange > 0 && $0.isVisibleChange } == true
    }

    public var isTooLateToAnnounce: Bool {
        WorkoutOutcomeNotices.isTooLate(source: source, occurredAt: occurredAt, finalizedAt: finalizedAt)
    }
}

public enum NotificationPreference: String, CaseIterable, Sendable, Equatable {
    case workoutSummaries
    case levelUps
    case lootReady
    case zeroXPDiagnostics
    case decayWarnings
    case bonusEvents

    public var displayName: String {
        switch self {
        case .workoutSummaries: "Workout summaries"
        case .levelUps: "Level ups"
        case .lootReady: "Loot ready"
        case .zeroXPDiagnostics: "Zero XP diagnostics"
        case .decayWarnings: "Atrophy warnings"
        case .bonusEvents: "Bonus events"
        }
    }
}

public struct NotificationPreferenceSet: Codable, Sendable, Equatable {
    public let workoutSummaries: Bool
    public let levelUps: Bool
    public let lootReady: Bool
    public let zeroXPDiagnostics: Bool
    public let decayWarnings: Bool
    public let bonusEvents: Bool

    public init(
        workoutSummaries: Bool,
        levelUps: Bool,
        lootReady: Bool,
        zeroXPDiagnostics: Bool,
        decayWarnings: Bool,
        bonusEvents: Bool
    ) {
        self.workoutSummaries = workoutSummaries
        self.levelUps = levelUps
        self.lootReady = lootReady
        self.zeroXPDiagnostics = zeroXPDiagnostics
        self.decayWarnings = decayWarnings
        self.bonusEvents = bonusEvents
    }

    public static let defaults = NotificationPreferenceSet(
        workoutSummaries: true,
        levelUps: true,
        lootReady: true,
        zeroXPDiagnostics: true,
        decayWarnings: true,
        bonusEvents: true
    )

    private enum CodingKeys: String, CodingKey, CaseIterable, Hashable {
        case workoutSummaries
        case levelUps
        case lootReady
        case zeroXPDiagnostics
        case decayWarnings
        case bonusEvents
    }

    public init(from decoder: Decoder) throws {
        let dynamicContainer = try decoder.container(keyedBy: OutcomeDynamicCodingKey.self)
        guard Set(dynamicContainer.allKeys.map(\.stringValue))
            == Set(CodingKeys.allCases.map(\.stringValue)) else {
            throw DecodingError.dataCorrupted(
                .init(codingPath: decoder.codingPath, debugDescription: "Expected the exact schema-v1 preference key set.")
            )
        }
        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard Set(container.allKeys) == Set(CodingKeys.allCases) else {
            throw DecodingError.dataCorrupted(
                .init(codingPath: decoder.codingPath, debugDescription: "Expected the exact schema-v1 preference key set.")
            )
        }
        workoutSummaries = try container.decode(Bool.self, forKey: .workoutSummaries)
        levelUps = try container.decode(Bool.self, forKey: .levelUps)
        lootReady = try container.decode(Bool.self, forKey: .lootReady)
        zeroXPDiagnostics = try container.decode(Bool.self, forKey: .zeroXPDiagnostics)
        decayWarnings = try container.decode(Bool.self, forKey: .decayWarnings)
        bonusEvents = try container.decode(Bool.self, forKey: .bonusEvents)
    }
}

private struct OutcomeDynamicCodingKey: CodingKey, Hashable {
    let stringValue: String
    let intValue: Int?

    init?(stringValue: String) {
        self.stringValue = stringValue
        self.intValue = nil
    }

    init?(intValue: Int) {
        self.stringValue = String(intValue)
        self.intValue = intValue
    }
}

public struct NotificationPreferencesPayload: Codable, Sendable, Equatable {
    public let schemaVersion: Int
    public let revision: Int
    public let preferences: NotificationPreferenceSet

    public init(
        schemaVersion: Int = 1,
        revision: Int,
        preferences: NotificationPreferenceSet
    ) {
        self.schemaVersion = schemaVersion
        self.revision = revision
        self.preferences = preferences
    }

    @discardableResult
    public func validated() throws -> Self {
        guard schemaVersion == 1 else {
            throw WorkoutOutcomeValidationError.unsupportedSchemaVersion(schemaVersion)
        }
        guard revision >= 1 else {
            throw WorkoutOutcomeValidationError.invalidSourceIdentifier
        }
        return self
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        revision = try container.decode(Int.self, forKey: .revision)
        preferences = try container.decode(NotificationPreferenceSet.self, forKey: .preferences)
        try validated()
    }
}
