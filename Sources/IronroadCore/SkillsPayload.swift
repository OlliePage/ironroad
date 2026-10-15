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
    /// The level `earnedXP + grantedXP` alone reaches, ignoring decay —
    /// always >= `level`. The skill grid's downward marker (a later,
    /// Xcode-gated task) draws between the two.
    public let peakLevel: Int

    public init(
        skill: String,
        displayName: String,
        level: Int,
        earnedXP: Double,
        grantedXP: Double,
        totalXP: Double,
        xpToNextLevel: Int?,
        progress: Double,
        decayed: Double = 0,
        peakLevel: Int? = nil
    ) {
        self.skill = skill
        self.displayName = displayName
        self.level = level
        self.earnedXP = earnedXP
        self.grantedXP = grantedXP
        self.totalXP = totalXP
        self.xpToNextLevel = xpToNextLevel
        self.progress = progress
        self.decayed = decayed
        self.peakLevel = peakLevel ?? level
    }

    public var resolvedSkill: Skill? { Skill(rawValue: skill) }

    // `decayed` and `peakLevel` arrived after this payload shipped, so a
    // decoder — an older cached fixture, a JSON blob hand-written before
    // this workstream — must tolerate their absence rather than reject the
    // whole payload over two fields no earlier server or fixture could have
    // written.
    private enum CodingKeys: String, CodingKey {
        case skill, displayName, level, earnedXP, grantedXP, totalXP
        case xpToNextLevel, progress, decayed, peakLevel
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
    }
}

/// The shared wire format returned by `GET /skills`.
public struct SkillsPayload: Codable, Sendable, Equatable {
    public let skills: [SkillPayload]
    public let totalLevel: Int
    public let kinetics: KineticsWallet?
    public let bonusWeekend: BonusWeekend?
    public let decayForecast: SkillDecayForecastPayload?

    public init(skills: [SkillPayload], totalLevel: Int, kinetics: KineticsWallet? = nil,
                decayForecast: SkillDecayForecastPayload? = nil, bonusWeekend: BonusWeekend? = nil) {
        self.skills = skills
        self.totalLevel = totalLevel
        self.kinetics = kinetics
        self.decayForecast = decayForecast
        self.bonusWeekend = bonusWeekend
    }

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

    private enum CodingKeys: String, CodingKey { case skills, totalLevel, kinetics, decayForecast, bonusWeekend }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        skills = try container.decode([SkillPayload].self, forKey: .skills)
        totalLevel = try container.decode(Int.self, forKey: .totalLevel)
        kinetics = try container.decodeIfPresent(KineticsWallet.self, forKey: .kinetics)
        decayForecast = try container.decodeIfPresent(SkillDecayForecastPayload.self, forKey: .decayForecast)
        bonusWeekend = try container.decodeIfPresent(BonusWeekend.self, forKey: .bonusWeekend)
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
    }
}
