import Foundation
import IronroadCore
import Testing

@testable import IronroadAppOrchestration

@Suite("Energy accessibility")
struct EnergyAccessibilityTests {
    static let boundaryBalances = [0, 9, 10, 29, 30, 59, 60, 79, 80, 99, 100]

    static func entry(
        _ kind: RecoveryEnergyEvent.Kind, delta: Int, before: Int, title: String, id: String = "e"
    ) -> RecoveryEnergyLedgerEntry {
        RecoveryEnergyLedgerEntry(
            event: RecoveryEnergyEvent(
                id: id, kind: kind, effectiveAt: Date(timeIntervalSince1970: 1_788_274_800),
                requestedDelta: delta, title: title, detail: nil, sleepDurationSeconds: nil
            ),
            balanceBefore: before, appliedDelta: delta, balanceAfter: before + delta
        )
    }

    static let entries: [RecoveryEnergyLedgerEntry] = [
        entry(.sleep, delta: 27, before: 61, title: "Sleep recovery"),
        entry(.sleep, delta: 3, before: 88, title: "Deep sleep", id: "night:deep-bonus"),
        entry(.workout, delta: -39, before: 100, title: "Upper Body"),
        entry(.passiveRest, delta: 1, before: 60, title: "Rest"),
        entry(.passiveRest, delta: 0, before: 100, title: "Rest")
    ]

    @Test("Every boundary balance says the resource, balance, state and XP in words")
    func everyBalanceIsSpoken() {
        for balance in Self.boundaryBalances {
            let band = RecoveryEnergyCalculator.band(for: balance)
            let spoken = EnergyAccessibility.summary(balance: balance, band: band)
            #expect(spoken.hasPrefix("Energy, \(balance) of 100, \(band.displayName). "), "\(spoken)")
            #expect(!spoken.contains("×") && !spoken.contains("·"), "\(spoken)")
            #expect(DisplayCopyPolicy.violations(in: spoken).isEmpty, "\(spoken)")
        }
    }

    @Test("The XP tier is spoken with the calculator's own multiplier")
    func spokenTier() {
        #expect(EnergyAccessibility.spokenTier(.freshLegs) == "Fresh legs: 1.1 times XP.")
        #expect(EnergyAccessibility.spokenTier(.normal) == "Next activity: full XP.")
        #expect(EnergyAccessibility.spokenTier(.lowEnergy) == "Low Energy: 0.75 times XP.")
        #expect(EnergyAccessibility.spokenTier(.exhausted) == "Exhausted: 0.25 times XP.")
        let recalibrated = RecoveryEnergyXPRules(lowEnergyMultiplier: .init(numerator: 1, denominator: 2))
        #expect(EnergyAccessibility.spokenTier(.lowEnergy, rules: recalibrated)
            == "Low Energy: 0.5 times XP.")
        #expect(EnergyAccessibility.summary(balance: 100, band: .energized)
            == "Energy, 100 of 100, Energized. Fresh legs: 1.1 times XP.")
    }

    @Test("The card adds the latest change, and every ledger row says its source, amount and balances")
    func changesAreSpoken() {
        #expect(EnergyAccessibility.card(balance: 88, band: .energized, latest: Self.entries[0])
            == "Energy, 88 of 100, Energized. Next activity: full XP. 27 Energy restored from sleep.")
        #expect(EnergyAccessibility.card(balance: 88, band: .energized, latest: nil)
            == "Energy, 88 of 100, Energized. Next activity: full XP.")
        #expect(EnergyAccessibility.latestChange(Self.entries[1]) == "3 bonus Energy restored for Deep sleep.")
        #expect(EnergyAccessibility.latestChange(Self.entries[2]) == "39 Energy spent by Upper Body.")
        #expect(EnergyAccessibility.ledgerRow(Self.entries[0]) == "Sleep recovery. Restored 27 Energy, 61 to 88.")
        #expect(EnergyAccessibility.ledgerRow(Self.entries[1]) == "Deep sleep bonus. Restored 3 Energy, 88 to 91.")
        #expect(EnergyAccessibility.ledgerRow(Self.entries[2]) == "Upper Body. Spent 39 Energy, 100 to 61.")
        #expect(EnergyAccessibility.ledgerRow(Self.entries[4]) == "Rest. No change, 100 to 100.")
        for entry in Self.entries {
            for text in [EnergyAccessibility.latestChange(entry), EnergyAccessibility.ledgerRow(entry)] {
                #expect(!text.isEmpty)
                #expect(DisplayCopyPolicy.violations(in: text).isEmpty, "\(text)")
            }
        }
    }

    @Test("Bands, XP tiers and changes are told apart without their colours")
    func colourIndependent() {
        let elements: [(String, [(name: String, cue: StateCue)])] = [
            ("Energy band", RecoveryEnergyBand.allCases.map { ($0.rawValue, EnergyAccessibility.band($0)) }),
            ("XP tier", RecoveryEnergyXPTier.allCases.map { ($0.rawValue, EnergyAccessibility.tier($0)) }),
            ("ledger change", [-39, -1, 0, 1, 27].map { ("\($0)", EnergyAccessibility.change($0)) })
        ]
        for (element, states) in elements {
            let violations = ColourIndependence.violations(element: element, states: states)
            #expect(violations.isEmpty, "\(violations)")
        }
        #expect(EnergyAccessibility.change(-39).text == "-39")
        #expect(EnergyAccessibility.change(27).text == "+27")
        #expect(EnergyAccessibility.change(0).text == "+0")
    }
}
