import Foundation
import IronroadCore

/// A short-lived forecast, separate from already occurring decay or its grace period.
struct SkillDecayWarning: Sendable, Equatable {
    let generatedAt: Date
    let validUntil: Date
    let forecastAt: Date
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
    var hasPet: Bool
    let isLagging: Bool
    var decayWarning: SkillDecayWarning? = nil
    /// The highest level the skill has stood at: the one the screens name.
    var best: Int? = nil
    /// `SkillTotals.peakLevel`, the rules' number: which gear may be worn, and where double XP ends.
    var peakLevel: Int? = nil
    /// The highest of the lifting skills' `peakLevel`, which outfits ask for.
    var bestLiftingLevel: Int? = nil
    var decayedXP: Double? = nil
    var decayStartsAt: Date? = nil
    var decayClockIsKnown: Bool = false
    /// Set when its wait is over: the skill is drawn in rust until it is trained.
    var fading: SkillFading? = nil

    var id: Skill { skill }
    var isDecaying: Bool { fading != nil }
    /// The number the panel shows on the right of the slash: the best the skill
    /// has been, or in a fight the level that a drain or a boost started from.
    var displayedBaseLevel: Int { currentLevel == nil ? max(level, best ?? level) : level }
    var levelsLost: Int { max(0, (best ?? level) - level) }
    /// The day to name on the tile while a drop is close. A server that does not
    /// send `dropsAt` still warns of one that is due.
    func dropDay(at date: Date) -> Date? { fading?.dropDay(at: date) ?? decayWarning?.forecastAt }
    var isAtMaximumLevel: Bool { level >= LevelCurve.maximumLevel }
    /// The number the panel shows on the left of the slash.
    var displayedCurrentLevel: Int { currentLevel ?? level }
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

    static let skills: [SkillSnapshot] = snapshots(samples)

    #if DEBUG
    /// The lamp ritual review's starting levels, set to the approved render's illustrative numbers
    /// (`design/concepts/items/2026-10-03-lamp-ritual/source/render.cjs`, `skills`) so the native
    /// captures line up with the frames: Quads 27 at 98.5%, so one Lesser Lamp crosses to 28.
    /// Skills the render does not show are given levels on the same scale.
    private static let lampRitualReviewSamples: [Sample] = {
        var levels: [Skill: (Int, Double)] = [
            .chest: (23, 0.41), .back: (31, 0.72), .shoulders: (19, 0.15), .biceps: (21, 0.36),
            .triceps: (20, 0.52), .forearms: (17, 0.63), .quads: (27, 0.985), .hamstrings: (24, 0.29),
            .glutes: (25, 0.88), .calves: (15, 0.47), .core: (22, 0.57), .endurance: (34, 0.66),
            .conditioning: (28, 0.18), .flexibility: (1, 0.33), .prayer: (12, 0.24),
        ]
        // Two Lesser Lamps short of 99, where a third would be wasted.
        if ProcessInfo.processInfo.environment["IRONROAD_LAMP_REVIEW_NEAR_99"] == "1" { levels[.chest] = (98, 0.97) }
        return samples.map { sample in
            let (level, progress) = levels[sample.skill] ?? (sample.level, sample.progress)
            return Sample(skill: sample.skill, level: level, progress: progress,
                          decayDaysRemaining: sample.decayDaysRemaining, hasPet: sample.hasPet)
        }
    }()

    /// The review's levels after the XP its fake server has awarded, so a skill read after a
    /// rub shows the rub, as the real server's would.
    static func lampRitualReviewSkills(awarded: [Skill: Int] = [:]) -> [SkillSnapshot] {
        snapshots(lampRitualReviewSamples.map { sample in
            let floor = Double(LevelCurve.xp(forLevel: sample.level))
            let cost = Double(LevelCurve.xp(forLevel: sample.level + 1)) - floor
            let total = floor + cost * sample.progress + Double(awarded[sample.skill] ?? 0)
            let level = LampSpend.level(forTotalXP: total)
            let levelFloor = Double(LevelCurve.xp(forLevel: level))
            let levelCost = Double(LevelCurve.xp(forLevel: min(level + 1, LevelCurve.maximumLevel))) - levelFloor
            return Sample(skill: sample.skill, level: level,
                          progress: levelCost > 0 ? (total - levelFloor) / levelCost : 0,
                          decayDaysRemaining: sample.decayDaysRemaining, hasPet: sample.hasPet)
        })
    }
    #endif

    private static func snapshots(_ samples: [Sample]) -> [SkillSnapshot] {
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
                isLagging: Double(sample.level) < liftingAverage - Double(laggingThreshold),
                best: sample.level,
                peakLevel: sample.level,
                decayedXP: 0,
                fading: sample.decayDaysRemaining.flatMap {
                    SkillFading(level: sample.level, best: sample.level, decayStartsAt: .distantPast,
                                dropsAt: Date().addingTimeInterval(Double($0) * 86_400), now: Date())
                }
            )
        }
    }

    private static var levelsBySkill: [Skill: Int] {
        Dictionary(uniqueKeysWithValues: skills.map { ($0.skill, $0.level) })
    }

    static let totalLevel = HeadlineNumbers.totalLevel(levelsBySkill: levelsBySkill)
    static let fitnessLevel = HeadlineNumbers.powerLevel(levelsBySkill: levelsBySkill)
}
