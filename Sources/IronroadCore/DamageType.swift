import Foundation

public enum DamageType: String, Codable, CaseIterable, Sendable, Hashable {
    case crush
    case pierce
    case slash
    case fire
}

/// The living world document's weakness table, made a type chart.
public enum TypeChart {
    public enum Effectiveness: String, Codable, Sendable, Equatable {
        case superEffective
        case neutral
        case notVeryEffective
    }

    public static func effectiveness(
        of attack: DamageType,
        weakness: DamageType?,
        resistances: Set<DamageType>
    ) -> Effectiveness {
        if attack == weakness { return .superEffective }
        if resistances.contains(attack) { return .notVeryEffective }
        return .neutral
    }

    public static func multiplierPercent(
        _ effectiveness: Effectiveness,
        rules: CombatRules
    ) -> Int {
        switch effectiveness {
        case .superEffective: rules.superEffectivePercent
        case .neutral: 100
        case .notVeryEffective: rules.notVeryEffectivePercent
        }
    }
}

/// The eleven equipment slots. Order is owned by the character contract §2.8
/// and mirrored here; `PhoneWornSlot` in the app must match it.
public enum WornSlot: String, Codable, CaseIterable, Sendable, Hashable {
    case head
    case cape
    case neck
    case ammunition
    case weapon
    case body
    case shield
    case legs
    case hands
    case feet
    case ring
}
