import Foundation
import IronroadCore

/// A short-lived forecast, separate from already occurring decay or its grace period.
struct SkillDecayWarning: Sendable, Equatable {
    let generatedAt: Date
    let validUntil: Date
    let forecastAt: Date
    var accessibilityText: String { SkillDecayForecastContent.warning }
    func isFresh(at date: Date) -> Bool { date >= generatedAt && date < validUntil }
}

struct SkillSnapshot: Identifiable, Sendable {
    let skill: Skill
    /// The level the ledger has earned: the permanent one, which only training
    /// moves and only decay lowers.
    let level: Int
    /// What the skill is worth right now, in the OSRS sense: the base level
    /// drained by an enemy or raised by a potion. Fights are the only thing
    /// that move it, they never write to the ledger, and a drain does not
    /// outlive the fight (Ollie, 2026-09-06) — so everywhere outside a fight
    /// this equals `level`, which is why it defaults to it.
    var currentLevel: Int?
    let progress: Double
    /// XP awarded by completed training and stored in the append-only ledger.
    let earnedXP: Double
    /// Lamps, bonuses or other explicit awards. Kept separate so the UI never
    /// presents granted XP as if it came from a workout.
    let grantedXP: Double
    let totalXP: Double
    /// The server's whole-XP distance to the next level. Nil only at level 99.
    let xpToNextLevel: Int?
    let decayDaysRemaining: Int?
    let hasPet: Bool
    let isLagging: Bool
    var decayWarning: SkillDecayWarning? = nil

    var id: Skill { skill }
    var isDecaying: Bool { decayDaysRemaining != nil }
    var isAtMaximumLevel: Bool { level >= LevelCurve.maximumLevel }
    /// The number the panel shows on the left of the slash.
    var displayedCurrentLevel: Int { currentLevel ?? level }

    /// What the tile shows besides colour and says to VoiceOver, on both grids.
    var accessibility: SkillTileAccessibility {
        SkillTileAccessibility(
            skill: skill, level: level, currentLevel: displayedCurrentLevel, progress: progress,
            decayDaysRemaining: decayDaysRemaining, hasPet: hasPet, hasDecayWarning: decayWarning != nil
        )
    }
}

enum PreviewSkillState {
    static let skillCap = 99
    static let laggingThreshold = 10

    private struct Sample {
        let skill: Skill
        let level: Int
        let progress: Double
        let decayDaysRemaining: Int?
        let hasPet: Bool
    }

    private static let samples: [Sample] = [
        .init(skill: .chest, level: 62, progress: 0.58, decayDaysRemaining: nil, hasPet: false),
        .init(skill: .back, level: 64, progress: 0.31, decayDaysRemaining: nil, hasPet: true),
        .init(skill: .shoulders, level: 58, progress: 0.72, decayDaysRemaining: nil, hasPet: false),
        .init(skill: .biceps, level: 55, progress: 0.44, decayDaysRemaining: nil, hasPet: false),
        .init(skill: .triceps, level: 57, progress: 0.19, decayDaysRemaining: nil, hasPet: false),
        .init(skill: .forearms, level: 44, progress: 0.52, decayDaysRemaining: nil, hasPet: false),
        .init(skill: .quads, level: 61, progress: 0.42, decayDaysRemaining: nil, hasPet: false),
        .init(skill: .hamstrings, level: 52, progress: 0.66, decayDaysRemaining: nil, hasPet: false),
        .init(skill: .glutes, level: 54, progress: 0.23, decayDaysRemaining: nil, hasPet: false),
        .init(skill: .calves, level: 38, progress: 0.81, decayDaysRemaining: nil, hasPet: false),
        .init(skill: .core, level: 47, progress: 0.35, decayDaysRemaining: nil, hasPet: false),
        .init(skill: .endurance, level: 66, progress: 0.49, decayDaysRemaining: nil, hasPet: false),
        .init(skill: .conditioning, level: 49, progress: 0.61, decayDaysRemaining: 2, hasPet: false),
        .init(skill: .flexibility, level: 33, progress: 0.27, decayDaysRemaining: nil, hasPet: false),
        .init(skill: .prayer, level: 45, progress: 0.74, decayDaysRemaining: nil, hasPet: false)
    ]

    static let skills: [SkillSnapshot] = {
        let liftingLevels = samples.filter(\.skill.isLifting).map(\.level)
        let liftingAverage = Double(liftingLevels.reduce(0, +)) / Double(liftingLevels.count)

        return samples.map { sample in
            let levelFloor = LevelCurve.xp(forLevel: sample.level)
            let levelCeiling = LevelCurve.xp(
                forLevel: min(sample.level + 1, LevelCurve.maximumLevel)
            )
            let totalXP = sample.level >= LevelCurve.maximumLevel
                ? Double(levelFloor)
                : Double(levelFloor)
                    + Double(levelCeiling - levelFloor) * sample.progress
            let wholeXP = Int(totalXP.rounded(.down))

            return SkillSnapshot(
                skill: sample.skill,
                level: sample.level,
                progress: sample.progress,
                earnedXP: totalXP,
                grantedXP: 0,
                totalXP: totalXP,
                xpToNextLevel: LevelCurve.xpToNextLevel(fromXP: wholeXP),
                decayDaysRemaining: sample.decayDaysRemaining,
                hasPet: sample.hasPet,
                isLagging: Double(sample.level) < liftingAverage - Double(laggingThreshold)
            )
        }
    }()

    private static var levelsBySkill: [Skill: Int] {
        Dictionary(uniqueKeysWithValues: skills.map { ($0.skill, $0.level) })
    }

    static let totalLevel = HeadlineNumbers.totalLevel(levelsBySkill: levelsBySkill)
    static let fitnessLevel = HeadlineNumbers.powerLevel(levelsBySkill: levelsBySkill)
}
