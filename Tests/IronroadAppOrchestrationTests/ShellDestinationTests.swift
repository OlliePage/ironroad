import Testing
import IronroadCore

@testable import IronroadAppOrchestration

// `ShellDestinationTests` is declared in `ShellOverlayPresentationTests.swift`;
// these two are added to that same suite type rather than redeclaring it.
extension ShellDestinationTests {

    @Test("Watch keeps its established destinations while Wiki is phone-only")
    func watchParity() {
        let phoneTabs = Set(ShellDestination.topRow + ShellDestination.bottomRow)
        #expect(Set(ShellDestination.watchDestinations) == phoneTabs.subtracting([.map, .wiki]))
        #expect(!ShellDestination.watchDestinations.contains(.bag))
        #expect(ShellDestination.watchDestinations.count == Set(ShellDestination.watchDestinations).count)
    }

    @Test("The bag keeps its original identity when Settings joins the shell")
    func bag() {
        #expect(ShellDestination.bag.seed == 2_007)
        // Labelled "Inventory" for the player (Ollie, 28 Sep 2026); its
        // identity (seed, asset, accessibility id) is unchanged.
        #expect(ShellDestination.bag.title == "Inventory")
        #expect(ShellDestination.bag.compactTitle == "INVENTORY")
        #expect(ShellDestination.bag.navigationAssetName == "NavInventory")
        #expect(ShellDestination.bag.accessibilityIDComponent == "bag")
        #expect(ShellDestination.map.seed == 2_000)
    }

    @Test("In a fight the Map tile becomes the Bag tile and the top row is unchanged")
    func rows() {
        #expect(ShellDestination.bottomRow == [.map, .home, .adventureLog, .settings])
        #expect(ShellDestination.bottomRow(inFight: false) == ShellDestination.bottomRow)
        #expect(ShellDestination.bottomRow(inFight: true) == [.bag, .home, .adventureLog, .settings])
        #expect(ShellDestination.topRow == [.skills, .quests, .inventory, .wornEquipment, .wiki])
    }

    @Test("The Quests tab is called Challenges; its identifiers are unchanged (Ollie, 28 Sep 2026)")
    func noticeBoardRename() {
        #expect(ShellDestination.quests.title == "Challenges")
        #expect(ShellDestination.quests.compactTitle == "CHALLENGES")
        #expect(ShellDestination.quests.accessibilityIDComponent == "quests")
        #expect(ShellDestination.quests.navigationAssetName == "NavQuests")
    }

    @Test("Every registered shellDestinations string passes the app-wide speech rule")
    func registeredCopyPassesPolicy() {
        ShellDestination.registerDisplayStrings()
        let entries = DisplayCopyRegistry.allDisplayStrings().filter { $0.context == "shellDestinations" }
        #expect(!entries.isEmpty)
        for entry in entries {
            let violations = DisplayCopyPolicy.violations(in: entry.text, context: entry.context)
            #expect(violations.isEmpty, "\"\(entry.text)\" contains \(violations)")
        }
    }
}
