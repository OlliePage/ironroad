@testable import IronroadAppOrchestration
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
        // The bag stands in for the map's bottom-row slot only in a fight
        // (`bottomRow(inFight:)`), so it holds no seat in the static rows.
        for destination in ShellDestination.allCases where destination != .bag {
            let appearances = rows.filter { $0 == destination }.count
            #expect(appearances == 1, "\(destination) appeared \(appearances) times")
        }
        #expect(ShellDestination.bottomRow(inFight: true).contains(.bag))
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

@Suite("Shell overlay presentation")
struct ShellOverlayPresentationTests {
    @Test("The shell starts on the map with nothing open")
    func startsOnMap() {
        let shell = ShellOverlayPresentation()
        #expect(shell.isShowingMap)
        #expect(shell.openDestination == nil)
        #expect(shell.depth == 0)
        #expect(shell.selectedButton == .map)
    }

    @Test("Selecting a closed destination opens it over the map")
    func selectingOpensAnOverlay() {
        var shell = ShellOverlayPresentation()
        shell.select(.skills)
        #expect(shell.openDestination == .skills)
        #expect(!shell.isShowingMap)
        #expect(shell.depth == 1)
        #expect(shell.selectedButton == .skills)
    }

    @Test("Selecting the open destination again dismisses to the map")
    func theButtonIsAToggle() {
        var shell = ShellOverlayPresentation()
        shell.select(.inventory)
        shell.select(.inventory)
        #expect(shell.isShowingMap)
        #expect(shell.selectedButton == .map)
    }

    @Test("Selecting a different destination swaps directly without a map flash")
    func selectingAnotherSwapsDirectly() {
        var shell = ShellOverlayPresentation()
        shell.select(.skills)
        shell.select(.quests)
        #expect(shell.openDestination == .quests)
        #expect(!shell.isShowingMap)
    }

    @Test("Selecting map dismisses whatever is open")
    func mapAlwaysDismisses() {
        var shell = ShellOverlayPresentation()
        shell.select(.wornEquipment)
        shell.select(.map)
        #expect(shell.isShowingMap)
    }

    @Test("Selecting map while already on the map is a no-op")
    func mapOnMapIsHarmless() {
        var shell = ShellOverlayPresentation()
        shell.select(.map)
        #expect(shell.isShowingMap)
        #expect(shell.depth == 0)
    }

    @Test("An overlay at its first level leaves a strip of map visible")
    func firstLevelIsPartial() {
        var shell = ShellOverlayPresentation()
        shell.select(.skills)
        #expect(shell.coverage == .partial)
        #expect(shell.mapIsVisible)
    }

    @Test("Pushing past the first level covers the map entirely")
    func secondLevelIsFullScreen() {
        var shell = ShellOverlayPresentation()
        shell.select(.skills)
        shell.push()
        #expect(shell.depth == 2)
        #expect(shell.coverage == .full)
        #expect(!shell.mapIsVisible)
    }

    @Test("Popping back returns the map strip")
    func poppingRestoresPartial() {
        var shell = ShellOverlayPresentation()
        shell.select(.skills)
        shell.push()
        shell.pop()
        #expect(shell.depth == 1)
        #expect(shell.coverage == .partial)
    }

    @Test("Popping never falls below the overlay's own first level")
    func popIsFloored() {
        var shell = ShellOverlayPresentation()
        shell.select(.skills)
        shell.pop()
        shell.pop()
        #expect(shell.depth == 1)
        #expect(shell.openDestination == .skills)
    }

    @Test("The toggle dismisses from any depth, not just the first")
    func toggleDismissesFromDepth() {
        var shell = ShellOverlayPresentation()
        shell.select(.skills)
        shell.push()
        shell.push()
        shell.select(.skills)
        #expect(shell.isShowingMap)
    }

    @Test("Reopening an overlay restores the depth it was left at")
    func depthIsRemembered() {
        var shell = ShellOverlayPresentation()
        shell.select(.skills)
        shell.push()
        shell.select(.skills)      // dismiss to map
        shell.select(.quests)      // somewhere else entirely
        shell.select(.skills)      // back again
        #expect(shell.depth == 2)
        #expect(shell.coverage == .full)
    }

    @Test("Depths are remembered per destination and do not leak between them")
    func depthsAreIndependent() {
        var shell = ShellOverlayPresentation()
        shell.select(.skills)
        shell.push()
        shell.select(.quests)
        #expect(shell.depth == 1)
    }

    @Test("Push and pop on the map are ignored")
    func depthChangesNeedAnOpenOverlay() {
        var shell = ShellOverlayPresentation()
        shell.push()
        shell.pop()
        #expect(shell.isShowingMap)
        #expect(shell.depth == 0)
    }

    @Test("Visited overlays stay retained across dismissal and direct switches")
    func visitedOverlaysStayRetained() {
        var shell = ShellOverlayPresentation()
        shell.select(.inventory)
        shell.dismiss()
        #expect(shell.retainedDestinations == [.inventory])

        shell.select(.skills)
        shell.select(.quests)
        #expect(shell.retainedDestinations.contains(.inventory))
        #expect(shell.retainedDestinations.contains(.skills))
        #expect(shell.retainedDestinations.contains(.quests))
    }

    @Test("Retained overlays use destination order rather than visit order")
    func retainedOverlaysHaveStableOrder() {
        var shell = ShellOverlayPresentation()
        shell.select(.wornEquipment)
        shell.select(.home)
        shell.select(.inventory)

        #expect(shell.retainedDestinations == [.home, .inventory, .wornEquipment])
    }

    @Test("External depth updates are independent and drive retained coverage")
    func externalDepthUpdatesAreIndependent() {
        var shell = ShellOverlayPresentation()
        shell.select(.skills)
        shell.select(.quests)
        shell.setDepth(3, for: .skills)

        #expect(shell.depth(for: .skills) == 3)
        #expect(shell.coverage(for: .skills) == .full)
        #expect(shell.depth(for: .quests) == 1)
        #expect(shell.coverage(for: .quests) == .partial)
        #expect(shell.depth == 1)
        #expect(shell.coverage == .partial)
    }

    @Test("External depth updates are clamped to an overlay's first level")
    func externalDepthIsClamped() {
        var shell = ShellOverlayPresentation()
        shell.select(.skills)
        shell.setDepth(-12, for: .skills)

        #expect(shell.depth(for: .skills) == 1)
        #expect(shell.coverage(for: .skills) == .partial)
    }

    @Test("External depth ignores map and destinations that have not been visited")
    func externalDepthNeedsARetainedOverlay() {
        var shell = ShellOverlayPresentation()
        shell.select(.skills)
        shell.setDepth(7, for: .map)
        shell.setDepth(7, for: .quests)

        #expect(shell.depth(for: .map) == 0)
        #expect(shell.depth(for: .quests) == 0)
        #expect(shell.retainedDestinations == [.skills])
    }
}
