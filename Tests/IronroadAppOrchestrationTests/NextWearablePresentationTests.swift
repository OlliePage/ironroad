import IronroadCore
import Testing

@testable import IronroadAppOrchestration

@Suite("Next wearable presentation")
struct NextWearablePresentationTests {
    private static func piece(_ id: ItemID, _ name: String) -> ItemDefinition {
        ItemDefinition(id: id, name: name, kind: .armour, slot: .head,
                       requirement: EquipRequirement(skill: .chest, level: 20), defence: 1,
                       sellPrice: 1, assetName: "Item_\(id.rawValue)")
    }

    @Test("One piece: its name, and the level it can be worn at")
    func onePiece() {
        let row = NextWearablePresentation(NextWearable(level: 20, items: [Self.piece("iron_hood", "Iron Hood")]),
                                           skill: .chest)
        #expect(NextWearablePresentation.title == "Next to wear")
        #expect(row.items.map(\.name) == ["Iron Hood"])
        #expect(row.text == "Can wear at level 20.")
    }

    @Test("Several pieces at one level are all named, in the order given")
    func severalPieces() {
        let pieces = [Self.piece("iron_hood", "Iron Hood"), Self.piece("ash_hood", "Ash Hood")]
        let row = NextWearablePresentation(NextWearable(level: 20, items: pieces), skill: .chest)
        #expect(row.items.map(\.name) == ["Iron Hood", "Ash Hood"])
        #expect(row.text == "Can wear at level 20.")
    }

    @Test("Nothing left says so for that skill only, and names no piece")
    func nothingLeft() {
        for (skill, name) in [(Skill.chest, "Chest"), (.prayer, "Prayer")] {
            let row = NextWearablePresentation(nil, skill: skill)
            #expect(row.items.isEmpty)
            #expect(row.text == "No gear you can find needs a higher \(name) level.")
        }
    }

    @Test("The row reads the shipped catalogue at the best-ever level")
    func readsTheCatalogue() throws {
        for skill in Skill.allCases {
            for peak in [1, 30, 99] {
                let next = NextWearable.lookup(skill: skill, peakLevel: peak)
                let row = try #require(NextWearablePresentation(skill: skill, peakLevel: peak))
                #expect(row.items == next?.items ?? [], "\(skill.rawValue) \(peak)")
                #expect(row.text == (next.map { "Can wear at level \($0.level)." } ?? NextWearablePresentation.nothingLeft(skill)),
                        "\(skill.rawValue) \(peak)")
            }
        }
        #expect(NextWearablePresentation(skill: .forearms, peakLevel: 1)?.items.map(\.name).contains("Stack-Pin Dirk") == true)
        // The best level in any lifting skill decides for outfit pieces. The
        // Blued-Steel Barbell, at 25, is the chest's own last weapon before them.
        #expect(NextWearablePresentation(skill: .chest, peakLevel: 24, bestLiftingLevel: 60)?.items.map(\.name) == ["Blued-Steel Barbell"])
        #expect(NextWearablePresentation(skill: .chest, peakLevel: 25, bestLiftingLevel: 60)?.items.map(\.name).sorted()
            == ["Blackiron Gauntlets", "Blackiron Helm"])
    }

    @Test("With no best-ever level to go by there is no row, rather than a guess from today's level")
    func unknownBest() {
        #expect(NextWearablePresentation(skill: .forearms, peakLevel: nil) == nil)
    }

    @Test("Every registered nextWearable string passes the app-wide speech rule")
    func registeredCopyPassesPolicy() {
        NextWearablePresentation.registerDisplayStrings()
        let entries = DisplayCopyRegistry.allDisplayStrings().filter { $0.context == "nextWearable" }.map(\.text)
        #expect(entries.contains(NextWearablePresentation.title))
        for skill in Skill.allCases { #expect(entries.contains(NextWearablePresentation.nothingLeft(skill))) }
        #expect(entries.contains { $0.hasPrefix("Can wear at level ") })
        for text in entries {
            #expect(DisplayCopyPolicy.violations(in: text, context: "nextWearable").isEmpty, "\(text)")
            #expect(DeveloperWords.found(in: text).isEmpty, "\(text)")
        }
    }
}
