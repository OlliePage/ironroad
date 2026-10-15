import IronroadCore

extension SkillPayload {
    /// Builds the shared wire type from the server's append-only ledger view.
    public init(totals: SkillTotals) {
        // Level-99 display maths cannot distinguish XP above the cap. Clamp
        // before converting so a valid but enormous finite ledger total does
        // not trap at the narrower `Double` -> `Int` boundary.
        let maximumLevelXP = LevelCurve.xp(forLevel: LevelCurve.maximumLevel)
        let wholeXP: Int
        if totals.total >= Double(maximumLevelXP) {
            wholeXP = maximumLevelXP
        } else if totals.total.isFinite, totals.total > 0 {
            wholeXP = Int(totals.total.rounded(.down))
        } else {
            wholeXP = 0
        }
        self.init(
            skill: totals.skill.rawValue,
            displayName: totals.skill.displayName,
            level: totals.level,
            earnedXP: totals.earned,
            grantedXP: totals.granted,
            totalXP: totals.total,
            xpToNextLevel: LevelCurve.xpToNextLevel(fromXP: wholeXP),
            progress: LevelCurve.progressThroughLevel(fromXP: wholeXP),
            decayed: totals.decayed,
            peakLevel: totals.peakLevel
        )
    }
}

extension SkillsPayload {
    public init(totals: [SkillTotals], kinetics: KineticsWallet? = nil, decayForecast: SkillDecayForecastPayload? = nil, bonusWeekend: BonusWeekend? = nil) {
        let levels = Dictionary(uniqueKeysWithValues: totals.map { ($0.skill, $0.level) })
        self.init(
            skills: totals.map(SkillPayload.init(totals:)),
            totalLevel: HeadlineNumbers.totalLevel(levelsBySkill: levels), kinetics: kinetics, decayForecast: decayForecast, bonusWeekend: bonusWeekend
        )
    }
}
