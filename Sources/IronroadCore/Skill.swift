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
/// - `fitness` weights `min(lifting levels)`, so forearms can drag it. It
///   accrues from secondary attribution on pulling work rather than sitting at
///   level 1, but it is the term most likely to bind.
///
/// Declaration order is grid order. The spec requires tile order to be fixed
/// and never re-sort, so `allCases` is the display order and changing it
/// changes the UI.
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

    public static let lifting: [Skill] = allCases.filter { $0.category == .lifting }
    public static let cardio: [Skill] = allCases.filter { $0.category == .cardio }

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
