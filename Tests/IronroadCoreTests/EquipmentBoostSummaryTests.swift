import Foundation
import Testing

@testable import IronroadCore

/// Audit F36: the Equipment screen's boost rows come from the catalogue's
/// `xpBoosts`, never from a hard-coded item and skill.
@Suite("Equipment boost rows")
struct EquipmentBoostSummaryTests {
    @Test("Every catalogue xpBoosts entry produces a non-dash row for its skill")
    func everyBoostHasARow() {
        for item in EquipmentCatalog.all {
            let lines = EquipmentBoostSummary.lines(for: [item])
            #expect(lines.count == item.xpBoosts.count, "\(item.name)")
            for boost in item.xpBoosts {
                let row = EquipmentBoostSummary.rowText(for: boost.skill, in: lines)
                #expect(row != EquipmentBoostSummary.noBoost, "\(item.name) \(boost.skill)")
                #expect(row.hasPrefix("+") && row.hasSuffix("%"), "\(row)")
            }
        }
    }

    @Test("A skill nothing boosts shows a dash, and nothing worn means no boosts")
    func unboostedSkillsShowADash() {
        let lines = EquipmentBoostSummary.lines(for: [EquipmentCatalog.ironboundBarbell])
        #expect(EquipmentBoostSummary.rowText(for: .chest, in: lines) == "+5%")
        #expect(EquipmentBoostSummary.rowText(for: .back, in: lines) == EquipmentBoostSummary.noBoost)
        #expect(EquipmentBoostSummary.lines(for: []).isEmpty)
        #expect(EquipmentBoostSummary.accessibilitySummary([])
            == "Equipment bonuses. No modifiers are active.")
    }

    @Test("A new boost on another skill gets its own row with no screen change")
    func newBoostsAreData() {
        let gauntlets = EquipmentItemDefinition(
            id: .ironboundBarbell, name: "Test Gauntlets", lore: "", slot: .weapon,
            rarity: .common, assetName: "",
            xpBoosts: [
                EquipmentXPBoost(skill: .back, exerciseTag: "cable",
                                 multiplierNumerator: 110, multiplierDenominator: 100),
                EquipmentXPBoost(skill: .back, exerciseTag: "barbell",
                                 multiplierNumerator: 103, multiplierDenominator: 100)
            ]
        )
        let lines = EquipmentBoostSummary.lines(for: [gauntlets])
        #expect(EquipmentBoostSummary.rowText(for: .back, in: lines) == "+13%")
        #expect(lines.map(\.badgeText) == [
            "+10% BACK XP · CABLE EXERCISES", "+3% BACK XP · BARBELL EXERCISES"
        ])
    }

    @Test("The barbell's copy is written from its catalogue entry")
    func barbellCopy() throws {
        let line = try #require(EquipmentBoostSummary.lines(for: [EquipmentCatalog.ironboundBarbell]).first)
        #expect(line.badgeText == "+5% CHEST XP · BARBELL EXERCISES")
        #expect(line.sentence == "Ironbound Barbell adds 5 per cent Chest XP to barbell exercises.")
    }

    @Test("The Equipment screen names no item or percentage of its own")
    func screenHasNoHardCodedBoost() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let text = try String(
            contentsOf: root.appendingPathComponent("Apps/iOS/PhoneEquipmentScreen.swift"),
            encoding: .utf8
        )
        #expect(!text.contains(".ironboundBarbell"))
        #expect(!text.contains("+5%"))
        #expect(!text.contains("five percent"))
    }
}
