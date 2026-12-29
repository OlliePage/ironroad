import Foundation

/// One skill in the wire format returned by `GET /skills`.
///
/// `skill` deliberately remains a string so a server that learns a new skill
/// cannot make an older app reject all of the skills it still understands.
public struct SkillPayload: Codable, Sendable, Equatable {
    public let skill: String
    public let displayName: String
    public let level: Int
    public let earnedXP: Double
    public let grantedXP: Double
    public let totalXP: Double
    /// Nil when the skill has reached level 99.
    public let xpToNextLevel: Int?
    public let progress: Double
    /// Cumulative XP Atrophy has removed. Zero for a skill decay has never
    /// touched.
    public let decayed: Double
    /// `SkillTotals.peakLevel`, the number the rules use: which gear may be
    /// worn, and how far lost levels return at double speed. No screen calls
    /// it a best; that is `bestLevel`.
    public let peakLevel: Int
    public let peakLevelIsKnown: Bool
    /// The highest level the skill has really stood at. Only to an app that
    /// asks (`X-Ironroad-Bests-Held`), and nil from an older server.
    public let bestHeldLevel: Int?
    public let decayedIsKnown: Bool
    /// The canonical end of training grace, including effective Settings pauses.
    /// A known nil means the skill has never been fed; an absent key is unknown.
    public let decayStartsAt: Date?
    public let decayClockIsKnown: Bool
    /// When the skill next loses a level if it goes untrained, near or far. Nil
    /// when it cannot fall, when fading is paused, and from an older server.
    public let dropsAt: Date?
    /// Each level after that one, in order, down to the lowest it can fall. Empty when
    /// that one is the last, and nil from an older server.
    public let laterDropsAt: [Date]?

    public init(
        skill: String,
        displayName: String,
        level: Int,
        earnedXP: Double,
        grantedXP: Double,
        totalXP: Double,
        xpToNextLevel: Int?,
        progress: Double,
        decayed: Double? = nil,
        peakLevel: Int? = nil,
        decayStartsAt: Date? = nil,
        decayClockIsKnown: Bool = false,
        dropsAt: Date? = nil,
        laterDropsAt: [Date]? = nil,
        bestHeldLevel: Int? = nil
    ) {
        self.bestHeldLevel = bestHeldLevel
        self.skill = skill
        self.displayName = displayName
        self.level = level
        self.earnedXP = earnedXP
        self.grantedXP = grantedXP
        self.totalXP = totalXP
        self.xpToNextLevel = xpToNextLevel
        self.progress = progress
        self.decayed = decayed ?? 0
        self.peakLevel = peakLevel ?? level
        self.decayedIsKnown = decayed != nil
        self.peakLevelIsKnown = peakLevel != nil
        self.decayStartsAt = decayStartsAt
        self.decayClockIsKnown = decayClockIsKnown || decayStartsAt != nil
        self.dropsAt = dropsAt
        self.laterDropsAt = laterDropsAt
    }

    public var resolvedSkill: Skill? { Skill(rawValue: skill) }

    /// The best to name. An answer without one, as kept by the app before this,
    /// is read as it was then: hiding a level lost would be worse.
    public var bestLevel: Int? { bestHeldLevel.map { max($0, level) } ?? (peakLevelIsKnown ? peakLevel : nil) }

    // Preserve missing metadata through cache encode/decode. Numeric defaults
    // keep older callers compatible, while the detail page uses presence to
    // avoid treating unknown history as a known peak or zero decay.
    private enum CodingKeys: String, CodingKey {
        case skill, displayName, level, earnedXP, grantedXP, totalXP
        case xpToNextLevel, progress, decayed, peakLevel, decayStartsAt, dropsAt, laterDropsAt, bestHeldLevel
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        skill = try container.decode(String.self, forKey: .skill)
        displayName = try container.decode(String.self, forKey: .displayName)
        level = try container.decode(Int.self, forKey: .level)
        earnedXP = try container.decode(Double.self, forKey: .earnedXP)
        grantedXP = try container.decode(Double.self, forKey: .grantedXP)
        totalXP = try container.decode(Double.self, forKey: .totalXP)
        xpToNextLevel = try container.decodeIfPresent(Int.self, forKey: .xpToNextLevel)
        progress = try container.decode(Double.self, forKey: .progress)
        decayed = try container.decodeIfPresent(Double.self, forKey: .decayed) ?? 0
        peakLevel = try container.decodeIfPresent(Int.self, forKey: .peakLevel) ?? level
        decayedIsKnown = try container.decodeIfPresent(Double.self, forKey: .decayed) != nil
        peakLevelIsKnown = try container.decodeIfPresent(Int.self, forKey: .peakLevel) != nil
        decayStartsAt = try container.decodeIfPresent(Date.self, forKey: .decayStartsAt)
        decayClockIsKnown = container.contains(.decayStartsAt)
        dropsAt = try container.decodeIfPresent(Date.self, forKey: .dropsAt)
        laterDropsAt = try container.decodeIfPresent([Date].self, forKey: .laterDropsAt)
        bestHeldLevel = try container.decodeIfPresent(Int.self, forKey: .bestHeldLevel)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(skill, forKey: .skill)
        try container.encode(displayName, forKey: .displayName)
        try container.encode(level, forKey: .level)
        try container.encode(earnedXP, forKey: .earnedXP)
        try container.encode(grantedXP, forKey: .grantedXP)
        try container.encode(totalXP, forKey: .totalXP)
        try container.encodeIfPresent(xpToNextLevel, forKey: .xpToNextLevel)
        try container.encode(progress, forKey: .progress)
        if decayedIsKnown { try container.encode(decayed, forKey: .decayed) }
        if peakLevelIsKnown { try container.encode(peakLevel, forKey: .peakLevel) }
        if decayClockIsKnown { try container.encode(decayStartsAt, forKey: .decayStartsAt) }
        try container.encodeIfPresent(dropsAt, forKey: .dropsAt)
        try container.encodeIfPresent(laterDropsAt, forKey: .laterDropsAt)
        try container.encodeIfPresent(bestHeldLevel, forKey: .bestHeldLevel)
    }
}

/// The shared wire format returned by `GET /skills`.
public struct SkillsPayload: Codable, Sendable, Equatable {
    public let skills: [SkillPayload]
    public let totalLevel: Int
    public let kinetics: KineticsWallet?
    public let bonusWeekend: BonusWeekend?
    public let decayForecast: SkillDecayForecastPayload?
    /// Levels lost to atrophy, for each device to tell of once. Nil from an older server.
    public let levelFalls: [LevelFall]?
    /// The highest Power has been. The skills' own bests cannot say: they were reached on different days.
    /// Nil from an older server.
    public let bestPower: Int?
    /// What is worn, so that a device which never reads the bag, the Watch, can still draw the player.
    /// Nil from an older server, and when the bag could not be read.
    public let worn: [WornItemPayload]?

    public init(skills: [SkillPayload], totalLevel: Int, kinetics: KineticsWallet? = nil,
                decayForecast: SkillDecayForecastPayload? = nil, bonusWeekend: BonusWeekend? = nil, levelFalls: [LevelFall]? = nil,
                bestPower: Int? = nil, worn: [WornItemPayload]? = nil) {
        self.worn = worn
        self.levelFalls = levelFalls
        self.bestPower = bestPower
        self.skills = skills
        self.totalLevel = totalLevel
        self.kinetics = kinetics
        self.decayForecast = decayForecast
        self.bonusWeekend = bonusWeekend
    }

    /// Nil when the server did not say.
    public var wornBySlot: [WornSlot: ItemID]? { worn.map { BagPayload(stacks: [], worn: $0, coins: 0).wornBySlot } }

    /// A forecast and its baseline are one read snapshot. Never combine a
    /// warning with a newer skill total, a missing row, or an ambiguous row.
    public func validateDecayForecast() throws {
        guard let decayForecast else { return }
        try decayForecast.validated()
        for warning in decayForecast.skills {
            let matches = skills.filter { $0.resolvedSkill == warning.skill }
            guard matches.count == 1, let current = matches.first,
                  current.totalXP == warning.totalXPBefore,
                  current.level == warning.levelBefore else {
                throw WorkoutOutcomeValidationError.inconsistentSkillAward
            }
        }
    }

    private enum CodingKeys: String, CodingKey { case skills, totalLevel, kinetics, decayForecast, bonusWeekend, levelFalls, bestPower, worn }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        skills = try container.decode([SkillPayload].self, forKey: .skills)
        totalLevel = try container.decode(Int.self, forKey: .totalLevel)
        kinetics = try container.decodeIfPresent(KineticsWallet.self, forKey: .kinetics)
        decayForecast = try container.decodeIfPresent(SkillDecayForecastPayload.self, forKey: .decayForecast)
        bonusWeekend = try container.decodeIfPresent(BonusWeekend.self, forKey: .bonusWeekend)
        levelFalls = try container.decodeIfPresent([LevelFall].self, forKey: .levelFalls)
        bestPower = try container.decodeIfPresent(Int.self, forKey: .bestPower)
        worn = try container.decodeIfPresent([WornItemPayload].self, forKey: .worn)
        try validateDecayForecast()
    }

    public func encode(to encoder: Encoder) throws {
        try validateDecayForecast()
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(skills, forKey: .skills)
        try container.encode(totalLevel, forKey: .totalLevel)
        try container.encodeIfPresent(kinetics, forKey: .kinetics)
        try container.encodeIfPresent(decayForecast, forKey: .decayForecast)
        try container.encodeIfPresent(bonusWeekend, forKey: .bonusWeekend)
        try container.encodeIfPresent(levelFalls, forKey: .levelFalls)
        try container.encodeIfPresent(bestPower, forKey: .bestPower)
        try container.encodeIfPresent(worn, forKey: .worn)
    }
}
