import Testing

@testable import IronroadCore

@Suite("Type chart")
struct TypeChartTests {

    @Test("The weakness is super effective, a resistance is not very effective, the rest neutral",
          arguments: DamageType.allCases)
    func table(attack: DamageType) {
        let effectiveness = TypeChart.effectiveness(
            of: attack, weakness: .crush, resistances: [.slash, .pierce]
        )
        switch attack {
        case .crush: #expect(effectiveness == .superEffective)
        case .slash, .pierce: #expect(effectiveness == .notVeryEffective)
        case .fire: #expect(effectiveness == .neutral)
        }
    }

    @Test("Multipliers come from the rules")
    func multipliers() {
        let rules = CombatRules.default
        #expect(TypeChart.multiplierPercent(.superEffective, rules: rules) == rules.superEffectivePercent)
        #expect(TypeChart.multiplierPercent(.neutral, rules: rules) == 100)
        #expect(TypeChart.multiplierPercent(.notVeryEffective, rules: rules) == rules.notVeryEffectivePercent)
    }

    @Test("Eleven worn slots in the character contract's order")
    func wornSlots() {
        #expect(WornSlot.allCases.map(\.rawValue) == [
            "head", "cape", "neck", "ammunition", "weapon", "body",
            "shield", "legs", "hands", "feet", "ring"
        ])
    }
}
