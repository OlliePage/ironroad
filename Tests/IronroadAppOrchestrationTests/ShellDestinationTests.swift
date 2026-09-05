import Testing

@testable import IronroadAppOrchestration

// `ShellDestinationTests` is declared in `ShellOverlayPresentationTests.swift`;
// these two are added to that same suite type rather than redeclaring it.
extension ShellDestinationTests {

    @Test("The bag is a destination, appended last so every tile's stone seed holds")
    func bag() {
        #expect(ShellDestination.allCases.last == .bag)
        #expect(ShellDestination.bag.title == "Bag")
        #expect(ShellDestination.bag.compactTitle == "BAG")
        #expect(ShellDestination.bag.navigationAssetName == "NavInventory")
        #expect(ShellDestination.bag.accessibilityIDComponent == "bag")
        #expect(ShellDestination.map.seed == 2_000)
    }

    @Test("In a fight the Map tile becomes the Bag tile and the top row is unchanged")
    func rows() {
        #expect(ShellDestination.bottomRow == [.map, .home, .adventureLog])
        #expect(ShellDestination.bottomRow(inFight: false) == ShellDestination.bottomRow)
        #expect(ShellDestination.bottomRow(inFight: true) == [.bag, .home, .adventureLog])
        #expect(ShellDestination.topRow == [.skills, .quests, .inventory, .wornEquipment])
    }
}
