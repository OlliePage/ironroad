import FitnessXPCore

struct SkillSnapshot: Identifiable, Sendable {
    let skill: Skill
    let level: Int
    let progress: Double
    let isDecaying: Bool

    var id: Skill { skill }
}

enum PreviewSkillState {
    static let skills: [SkillSnapshot] = [
        .init(skill: .chest, level: 68, progress: 0.72, isDecaying: false),
        .init(skill: .back, level: 65, progress: 0.31, isDecaying: false),
        .init(skill: .shoulders, level: 61, progress: 0.84, isDecaying: false),
        .init(skill: .biceps, level: 64, progress: 0.46, isDecaying: false),
        .init(skill: .triceps, level: 62, progress: 0.19, isDecaying: false),
        .init(skill: .forearms, level: 47, progress: 0.63, isDecaying: false),
        .init(skill: .quads, level: 59, progress: 0.56, isDecaying: false),
        .init(skill: .hamstrings, level: 55, progress: 0.27, isDecaying: false),
        .init(skill: .glutes, level: 58, progress: 0.78, isDecaying: false),
        .init(skill: .calves, level: 46, progress: 0.38, isDecaying: false),
        .init(skill: .core, level: 52, progress: 0.91, isDecaying: false),
        .init(skill: .endurance, level: 63, progress: 0.42, isDecaying: true),
        .init(skill: .conditioning, level: 57, progress: 0.69, isDecaying: false),
        .init(skill: .flexibility, level: 44, progress: 0.22, isDecaying: false),
        .init(skill: .prayer, level: 50, progress: 0.51, isDecaying: false)
    ]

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

extension Skill {
    var previewSymbolName: String {
        switch self {
        case .chest: "shield.lefthalf.filled"
        case .back: "figure.strengthtraining.traditional"
        case .shoulders: "figure.arms.open"
        case .biceps: "dumbbell.fill"
        case .triceps: "bolt.fill"
        case .forearms: "hand.raised.fill"
        case .quads: "figure.run"
        case .hamstrings: "figure.walk"
        case .glutes: "figure.stairs"
        case .calves: "shoeprints.fill"
        case .core: "circle.hexagongrid.fill"
        case .endurance: "heart.fill"
        case .conditioning: "flame.fill"
        case .flexibility: "figure.flexibility"
        case .prayer: "brain.head.profile"
        }
    }
}
