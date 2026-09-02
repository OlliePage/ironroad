@testable import FitnessXPAppOrchestration
import Foundation
import Testing

@Suite("Shell destinations")
struct ShellDestinationTests {
    @Test("Map is present and sits in the bottom row")
    func mapIsInTheBottomRow() {
        #expect(ShellDestination.allCases.contains(.map))
        #expect(ShellDestination.bottomRow.contains(.map))
    }

    @Test("Every destination except map appears in exactly one row")
    func rowsPartitionTheOverlayDestinations() {
        let rows = ShellDestination.topRow + ShellDestination.bottomRow
        for destination in ShellDestination.allCases {
            let appearances = rows.filter { $0 == destination }.count
            #expect(appearances == 1, "\(destination) appeared \(appearances) times")
        }
    }

    @Test("Accessibility identifiers match the existing UI test convention")
    func accessibilityComponentsAreStable() {
        #expect(ShellDestination.adventureLog.accessibilityIDComponent == "adventure-log")
        #expect(ShellDestination.wornEquipment.accessibilityIDComponent == "worn-equipment")
        #expect(ShellDestination.map.accessibilityIDComponent == "map")
    }

    @Test("Seeds are unique so stone textures do not repeat between buttons")
    func seedsAreUnique() {
        let seeds = ShellDestination.allCases.map(\.seed)
        #expect(Set(seeds).count == seeds.count)
    }
}
