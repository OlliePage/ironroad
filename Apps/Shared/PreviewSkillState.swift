import FitnessXPCore

struct SkillSnapshot: Identifiable, Sendable {
    let skill: Skill
    let level: Int
    let progress: Double
    let decayDaysRemaining: Int?
    let hasPet: Bool
    let isLagging: Bool

    var id: Skill { skill }
    var isDecaying: Bool { decayDaysRemaining != nil }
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
            SkillSnapshot(
                skill: sample.skill,
                level: sample.level,
                progress: sample.progress,
                decayDaysRemaining: sample.decayDaysRemaining,
                hasPet: sample.hasPet,
                isLagging: Double(sample.level) < liftingAverage - Double(laggingThreshold)
            )
        }
    }()

    static let totalLevel = skills.reduce(0) { $0 + $1.level }

    static let fitnessLevel: Int = {
        let levels = Dictionary(uniqueKeysWithValues: skills.map { ($0.skill, $0.level) })
        let lifting = Skill.lifting.compactMap { levels[$0] }
        let meanLifting = Double(lifting.reduce(0, +)) / Double(lifting.count)
        let minimumLifting = Double(lifting.min() ?? 1)
        let base = (meanLifting + minimumLifting) / 2
        let cardio = Double((levels[.endurance] ?? 1) + (levels[.conditioning] ?? 1)) / 2
        let passive = Double((levels[.flexibility] ?? 1) + (levels[.prayer] ?? 1)) / 2
        return Int((0.5 * base + 0.4 * cardio + 0.1 * passive).rounded(.down))
    }()
}
