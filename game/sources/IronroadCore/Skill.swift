import Foundation

/// The fifteen skills.
///
/// The spec describes fourteen — ten lifting, two cardio, flexibility, prayer.
/// `forearms` is the fifteenth, added because Hevy tags it as a primary muscle
/// group and the spec explicitly allows the set to grow: "More skills can be
/// added later if the split turns out wrong; the schema shouldn't assume
/// fourteen is fixed."
///
/// Two consequences follow and are recorded here rather than buried:
///
/// - Maximum total level is 1,485, not the 1,386 the spec quotes.
/// - Power combines primary and ancillary group averages at 70/30.
///
/// Declaration order stays canonical for wire data, receipts and reward draws.
/// What a player sees follows `gridOrder`, and Power roles affect neither.
public enum Skill: String, CaseIterable, Sendable, Codable, Hashable {
    // Lifting (11)
    case chest
    case back
    case shoulders
    case biceps
    case triceps
    case forearms
    case quads
    case hamstrings
    case glutes
    case calves
    case core

    // Cardio (2)
    case endurance
    case conditioning

    // Passive (2)
    case flexibility
    case prayer

    public enum Category: Sendable, Hashable {
        case lifting
        case cardio
        case passive
    }

    public var category: Category {
        switch self {
        case .chest, .back, .shoulders, .biceps, .triceps, .forearms,
             .quads, .hamstrings, .glutes, .calves, .core:
            .lifting
        case .endurance, .conditioning:
            .cardio
        case .flexibility, .prayer:
            .passive
        }
    }

    public var isLifting: Bool { category == .lifting }

    /// Every page that shows all the skills shows them so (Ollie, 30 December
    /// 2026: designed once, "so we don't change it again"). The grid is a body,
    /// head to toe: the front of it on the left, the back on the right, and what
    /// is in neither between them. The bottom row is what is no muscle.
    public static let gridOrder: [Skill] = [
        .chest, .conditioning, .back,
        .biceps, .shoulders, .triceps,
        .forearms, .core, .glutes,
        .quads, .calves, .hamstrings,
        .prayer, .endurance, .flexibility
    ]

    /// The same body lying down, for a grid five across: its front along the
    /// top, its back along the bottom.
    public static func grid(across columns: Int) -> [Skill] {
        guard columns == 5 else { return gridOrder }
        return (0..<3).flatMap { side in stride(from: side, to: gridOrder.count, by: 3).map { gridOrder[$0] } }
    }

    public static let lifting: [Skill] = allCases.filter { $0.category == .lifting }
    public static let cardio: [Skill] = allCases.filter { $0.category == .cardio }

    /// Power roles are independent of the exercise category and XP source.
    public enum PowerGroup: String, CaseIterable, Sendable {
        case primary, ancillary

        public var displayName: String {
            switch self { case .primary: "Primary skills"; case .ancillary: "Ancillary skills" }
        }
        public var skills: [Skill] { Skill.allCases.filter { $0.powerGroup == self } }
        public var sharePercent: Int { self == .primary ? 70 : 30 }

        // Seven × 8 and eight × 3 make the exact 70/30 group shares.
        var levelWeight: Int { self == .primary ? 8 : 3 }
    }

    public var powerGroup: PowerGroup {
        switch self {
        case .chest, .back, .quads, .hamstrings, .glutes, .endurance, .conditioning: .primary
        case .shoulders, .biceps, .triceps, .forearms, .calves, .core, .flexibility, .prayer: .ancillary
        }
    }

    /// Which data source feeds this skill. Lifting arrives server-side from
    /// Hevy webhooks; everything else is computed on-device from HealthKit,
    /// because Health data cannot leave the phone.
    public enum Source: Sendable, Hashable {
        case hevy
        case healthKit
    }

    public var source: Source {
        isLifting ? .hevy : .healthKit
    }

    /// UK English display name.
    public var displayName: String {
        switch self {
        case .chest: "Chest"
        case .back: "Back"
        case .shoulders: "Shoulders"
        case .biceps: "Biceps"
        case .triceps: "Triceps"
        case .forearms: "Forearms"
        case .quads: "Quads"
        case .hamstrings: "Hamstrings"
        case .glutes: "Glutes"
        case .calves: "Calves"
        case .core: "Core"
        case .endurance: "Endurance"
        case .conditioning: "Conditioning"
        case .flexibility: "Flexibility"
        case .prayer: "Prayer"
        }
    }
}
