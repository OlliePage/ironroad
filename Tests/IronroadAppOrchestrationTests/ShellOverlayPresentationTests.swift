@testable import IronroadAppOrchestration
import Testing

@Suite("Shell destinations")
struct ShellDestinationTests {
    @Test("The eight tabs each occupy one seat; Bag replaces Map only in fights")
    func rowsPartitionTheDestinations() {
        let rows = ShellDestination.topRow + ShellDestination.bottomRow
        #expect(rows.count == 8)
        for destination in ShellDestination.allCases where destination != .bag {
            #expect(rows.filter { $0 == destination }.count == 1)
        }
        #expect(!ShellDestination.bottomRow(inFight: true).contains(.map))
        #expect(ShellDestination.bottomRow(inFight: true).contains(.bag))
        #expect(ShellDestination.bottomRow(inFight: true).contains(.settings))
    }

    @Test("Existing accessibility identifiers and texture seeds stay stable")
    func stableIdentifiers() {
        #expect(ShellDestination.adventureLog.accessibilityIDComponent == "adventure-log")
        #expect(ShellDestination.wornEquipment.accessibilityIDComponent == "worn-equipment")
        #expect(ShellDestination.map.seed == 2_000)
        #expect(ShellDestination.bag.seed == 2_007)
        #expect(Set(ShellDestination.allCases.map(\.seed)).count == ShellDestination.allCases.count)
    }
}

@Suite("Shell overlay presentation")
struct ShellOverlayPresentationTests {
    @Test("The uncovered journey has no selected tab")
    func startsOnJourney() {
        let shell = ShellOverlayPresentation()
        #expect(shell.isShowingJourney)
        #expect(shell.selectedButton == nil)
        #expect(shell.retainedDestinations.isEmpty)
        #expect(shell.depth == 0)
    }

    @Test("Every destination opens and toggles closed, including Map and Settings", arguments: ShellDestination.allCases)
    func eachTabIsADestination(_ destination: ShellDestination) {
        var shell = ShellOverlayPresentation()
        shell.select(destination)
        #expect(shell.openDestination == destination)
        #expect(shell.selectedButton == destination)
        #expect(!shell.isShowingJourney)
        #expect(shell.depth == 1)
        shell.select(destination)
        #expect(shell.isShowingJourney)
        #expect(shell.selectedButton == nil)
        #expect(shell.retainedDestinations == [destination])
    }

    @Test("Map switches straight from another panel and retains both trees")
    func mapSwitchesDirectly() {
        var shell = ShellOverlayPresentation()
        shell.select(.skills)
        shell.push()
        shell.select(.map)
        #expect(shell.openDestination == .map)
        #expect(shell.depth == 1)
        #expect(shell.depth(for: .skills) == 2)
        #expect(shell.retainedDestinations == [.map, .skills])
    }

    @Test("Closing and reopening preserves independent navigation depths")
    func retainedDepths() {
        var shell = ShellOverlayPresentation()
        shell.select(.skills)
        shell.push()
        shell.push()
        shell.select(.inventory)
        shell.push()
        shell.dismiss()
        shell.select(.skills)
        #expect(shell.depth == 3)
        shell.pop()
        shell.select(.inventory)
        #expect(shell.depth == 2)
        #expect(shell.depth(for: .skills) == 2)
    }

    @Test("A tab closes at any depth without resetting it")
    func toggleFromDetail() {
        var shell = ShellOverlayPresentation()
        shell.select(.settings)
        shell.setDepth(3, for: .settings)
        shell.select(.settings)
        #expect(shell.isShowingJourney)
        #expect(shell.depth(for: .settings) == 3)
    }

    @Test("Stale depth callbacks cannot mount a destination or dismiss its root")
    func externalDepthIsBounded() {
        var shell = ShellOverlayPresentation()
        shell.setDepth(7, for: .map)
        #expect(shell.retainedDestinations.isEmpty)
        shell.select(.map)
        shell.setDepth(-10, for: .map)
        #expect(shell.depth == 1)
        shell.pop()
        #expect(shell.depth == 1)
        shell.dismiss()
        shell.push()
        shell.pop()
        #expect(shell.depth == 0)
    }
}
