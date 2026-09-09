import Testing

@testable import IronroadAppOrchestration

// `ShellDestinationTests` is declared in `ShellOverlayPresentationTests.swift`;
// these two are added to that same suite type rather than redeclaring it.
extension ShellDestinationTests {

    @Test("Watch includes every non-game destination actually displayed in the phone rails")
    func watchParity() {
        let phoneTabs = Set(ShellDestination.topRow + ShellDestination.bottomRow)
        #expect(Set(ShellDestination.watchDestinations) == phoneTabs.subtracting([.map]))
        #expect(!ShellDestination.watchDestinations.contains(.bag))
        #expect(ShellDestination.watchDestinations.count == Set(ShellDestination.watchDestinations).count)
    }

    @Test("The bag keeps its original identity when Settings joins the shell")
    func bag() {
        #expect(ShellDestination.bag.seed == 2_007)
        #expect(ShellDestination.bag.title == "Bag")
        #expect(ShellDestination.bag.compactTitle == "BAG")
        #expect(ShellDestination.bag.navigationAssetName == "NavInventory")
        #expect(ShellDestination.bag.accessibilityIDComponent == "bag")
        #expect(ShellDestination.map.seed == 2_000)
    }

    @Test("In a fight the Map tile becomes the Bag tile and the top row is unchanged")
    func rows() {
        #expect(ShellDestination.bottomRow == [.map, .home, .adventureLog, .settings])
        #expect(ShellDestination.bottomRow(inFight: false) == ShellDestination.bottomRow)
        #expect(ShellDestination.bottomRow(inFight: true) == [.bag, .home, .adventureLog, .settings])
        #expect(ShellDestination.topRow == [.skills, .quests, .inventory, .wornEquipment])
    }
}
