@testable import IronroadAppOrchestration
import Foundation
import IronroadCore
import Testing

@Suite("World map reveal")
struct WorldMapRevealTests {
    private let region = WorldMapRegion.lowlands

    @Test("Nodes already passed stay revealed")
    func passedNodesRemainVisible() {
        let revealed = WorldMapReveal.revealedNodes(
            in: region,
            atLegIndex: 5,
            revealLegs: 3
        )
        #expect(revealed.contains { $0.legIndex == 0 })
        #expect(revealed.contains { $0.legIndex == 5 })
    }

    @Test("Nodes within the reveal radius ahead are visible")
    func nodesAheadWithinRadiusAreVisible() {
        let revealed = WorldMapReveal.revealedNodes(
            in: region,
            atLegIndex: 5,
            revealLegs: 3
        )
        #expect(revealed.contains { $0.legIndex == 8 })
    }

    @Test("Nodes beyond the reveal radius stay hidden")
    func nodesBeyondRadiusAreHidden() {
        let revealed = WorldMapReveal.revealedNodes(
            in: region,
            atLegIndex: 5,
            revealLegs: 3
        )
        #expect(!revealed.contains { $0.legIndex == 9 })
    }

    @Test("What a knocked-out traveller had reached stays revealed and can be walked to, and nothing past it does")
    func reachedGroundStays() throws {
        let revealed = WorldMapReveal.revealedNodes(in: region, atLegIndex: 2, furthestLeg: 8)
        #expect(revealed.map(\.legIndex) == Array(0...8))
        #expect(WorldMapReveal.revealedNodes(in: region, atLegIndex: 7, furthestLeg: 8).map(\.legIndex) == Array(0...10))

        let woken = JourneyStatePayload(
            balance: 20, position: 2, regionID: region.id, spendable: 20, respawnLeg: 2, movePointsPerLeg: 1, furthestLeg: 8)
        func tapped(_ leg: Int) throws -> JourneyTapDecision {
            JourneyWalkPlanner.decide(tapped: try #require(region.node(atLegIndex: leg)), state: woken, region: region)
        }
        #expect(try tapped(9) == .notRevealed)
        guard case .walk(let plan) = try tapped(8) else { Issue.record("the way back should be open"); return }
        #expect(plan.cost == 6)
    }

    @Test("The boss is not visible from the region entrance")
    func bossIsHiddenAtTheStart() {
        let revealed = WorldMapReveal.revealedNodes(
            in: region,
            atLegIndex: 0,
            revealLegs: WorldMapReveal.defaultRevealLegs
        )
        #expect(!revealed.contains { $0.kind == .boss })
    }

    @Test("The boss becomes visible on the final approach")
    func bossAppearsNearTheEnd() {
        let revealed = WorldMapReveal.revealedNodes(
            in: region,
            atLegIndex: region.legCount - 2,
            revealLegs: WorldMapReveal.defaultRevealLegs
        )
        #expect(revealed.contains { $0.kind == .boss })
    }

    @Test("Revealed nodes come back ordered by distance")
    func revealedNodesAreOrdered() {
        let revealed = WorldMapReveal.revealedNodes(
            in: region,
            atLegIndex: 4,
            revealLegs: 3
        )
        #expect(revealed.map(\.legIndex) == revealed.map(\.legIndex).sorted())
    }

    @Test("Authored storage order does not change reveal order")
    func storageOrderDoesNotChangeRevealOrder() {
        let shuffled = WorldMapRegion(
            id: region.id,
            name: region.name,
            contentSize: region.contentSize,
            nodes: region.nodes.reversed()
        )
        let revealed = WorldMapReveal.revealedNodes(
            in: shuffled,
            atLegIndex: 4,
            revealLegs: 3
        )
        #expect(revealed.map(\.legIndex) == Array(0...7))
    }

    @Test("A reveal radius wider than the region does not overrun")
    func hugeRadiusIsSafe() {
        let revealed = WorldMapReveal.revealedNodes(
            in: region,
            atLegIndex: 0,
            revealLegs: 9_999
        )
        #expect(revealed.count == region.nodes.count)
    }

    @Test("A reveal horizon at the integer maximum does not trap")
    func maximumRevealHorizonIsSafe() {
        let revealed = WorldMapReveal.revealedNodes(
            in: region,
            atLegIndex: Int.max,
            revealLegs: Int.max
        )
        #expect(revealed == region.nodes)
    }

    @Test("Negative reveal inputs fail closed")
    func negativeRevealInputsReturnNothing() {
        #expect(
            WorldMapReveal.revealedNodes(
                in: region,
                atLegIndex: -1,
                revealLegs: 3
            ).isEmpty
        )
        #expect(
            WorldMapReveal.revealedNodes(
                in: region,
                atLegIndex: 1,
                revealLegs: -1
            ).isEmpty
        )
    }

    @Test("A reveal radius is sufficient when it outruns the largest spend")
    func sufficientRadiusPasses() {
        #expect(
            WorldMapReveal.isSufficient(
                revealLegs: 3,
                largestSingleSpend: 18,
                legCost: 10
            )
        )
    }

    @Test("A reveal radius that a single big session could outrun is insufficient")
    func insufficientRadiusFails() {
        // 18 points at 5 per leg is 3 legs of travel, so revealing 3 is not enough.
        #expect(
            !WorldMapReveal.isSufficient(
                revealLegs: 3,
                largestSingleSpend: 18,
                legCost: 5
            )
        )
    }

    @Test("A zero leg cost cannot claim sufficiency by dividing by zero")
    func zeroLegCostIsInsufficient() {
        #expect(
            !WorldMapReveal.isSufficient(
                revealLegs: 3,
                largestSingleSpend: 18,
                legCost: 0
            )
        )
    }

    @Test("Negative sufficiency inputs fail closed")
    func negativeSufficiencyInputsAreInsufficient() {
        #expect(
            !WorldMapReveal.isSufficient(
                revealLegs: -1,
                largestSingleSpend: 18,
                legCost: 5
            )
        )
        #expect(
            !WorldMapReveal.isSufficient(
                revealLegs: 3,
                largestSingleSpend: -1,
                legCost: 5
            )
        )
        #expect(
            !WorldMapReveal.isSufficient(
                revealLegs: 3,
                largestSingleSpend: 18,
                legCost: -5
            )
        )
    }

    @Test("Zero spend still needs a strictly positive reveal radius")
    func zeroSpendKeepsTheComparisonStrict() {
        #expect(
            !WorldMapReveal.isSufficient(
                revealLegs: 0,
                largestSingleSpend: 0,
                legCost: 5
            )
        )
        #expect(
            WorldMapReveal.isSufficient(
                revealLegs: 1,
                largestSingleSpend: 0,
                legCost: 5
            )
        )
    }

    @Test("An exact three-leg spend needs four revealed legs")
    func exactDivisionMustBeStrictlyExceeded() {
        #expect(
            !WorldMapReveal.isSufficient(
                revealLegs: 3,
                largestSingleSpend: 15,
                legCost: 5
            )
        )
        #expect(
            WorldMapReveal.isSufficient(
                revealLegs: 4,
                largestSingleSpend: 15,
                legCost: 5
            )
        )
    }

    @Test("A non-multiple spend counts only complete traversable legs")
    func nonMultipleSpendUsesWholeLegs() {
        #expect(
            !WorldMapReveal.isSufficient(
                revealLegs: 2,
                largestSingleSpend: 14,
                legCost: 5
            )
        )
        #expect(
            WorldMapReveal.isSufficient(
                revealLegs: 3,
                largestSingleSpend: 14,
                legCost: 5
            )
        )
    }

    @Test("Variable-cost routes use the cheapest traversable leg")
    func variableCostsUseTheMinimum() {
        let traversableLegCosts = [10, 8, 5]
        let cheapestTraversableCost = traversableLegCosts.min()!

        #expect(
            !WorldMapReveal.isSufficient(
                revealLegs: 3,
                largestSingleSpend: 18,
                legCost: cheapestTraversableCost
            )
        )
        #expect(
            WorldMapReveal.isSufficient(
                revealLegs: 4,
                largestSingleSpend: 18,
                legCost: cheapestTraversableCost
            )
        )
    }

    @Test("The sufficiency check does not overflow at the integer maximum")
    func maximumSufficiencyInputsAreSafe() {
        #expect(
            !WorldMapReveal.isSufficient(
                revealLegs: Int.max,
                largestSingleSpend: Int.max,
                legCost: 1
            )
        )
        #expect(
            WorldMapReveal.isSufficient(
                revealLegs: Int.max,
                largestSingleSpend: Int.max,
                legCost: 2
            )
        )
    }

    @Test("The default reveal radius is at least three legs")
    func defaultRadiusMeetsTheSpec() {
        #expect(WorldMapReveal.defaultRevealLegs >= 3)
    }
}
