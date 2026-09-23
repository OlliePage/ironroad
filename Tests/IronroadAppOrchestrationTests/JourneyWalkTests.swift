import Foundation
import IronroadCore
import Testing

@testable import IronroadAppOrchestration

/// The phone's walk (wd-journey-phone): a tap on a revealed node ahead is a
/// priced walk, the spend goes out under an ordinal that can never pay twice,
/// and the nodes walked through come back in leg order.
@Suite("Journey walk")
struct JourneyWalkTests {
    private let region = WorldMapRegion.lowlands

    private func state(
        position: Int, spendable: Int, balance: Int? = nil,
        lastSpendOrdinal: Int64? = 0, movePointsPerLeg: Int? = 1
    ) -> JourneyStatePayload {
        JourneyStatePayload(
            balance: balance ?? spendable, position: position, regionID: "lowlands", spendable: spendable,
            lastSpendOrdinal: lastSpendOrdinal, movePointsPerLeg: movePointsPerLeg
        )
    }

    private func node(_ leg: Int) throws -> WorldMapNode {
        try #require(region.node(atLegIndex: leg))
    }

    // MARK: The plan

    @Test("A revealed node ahead is a walk through every leg between, priced at the server's leg cost")
    func revealedNodeAheadIsAPricedWalk() throws {
        let decision = JourneyWalkPlanner.decide(
            tapped: try node(5), state: state(position: 2, spendable: 10, movePointsPerLeg: 4), region: region
        )
        guard case .walk(let plan) = decision else { Issue.record("expected a walk, got \(decision)"); return }
        #expect(plan.fromLeg == 2 && plan.toLeg == 5 && plan.legs == 3)
        #expect(plan.cost == 12)
        #expect(plan.destination.id == "cache")
    }

    @Test("The node underfoot, one behind and one past the reveal are not walks")
    func onlyRevealedGroundAheadIsWalkable() throws {
        let here = state(position: 4, spendable: 99)
        #expect(JourneyWalkPlanner.decide(tapped: try node(4), state: here, region: region) == .notAhead)
        #expect(JourneyWalkPlanner.decide(tapped: try node(1), state: here, region: region) == .notAhead)
        #expect(JourneyWalkPlanner.decide(
            tapped: try node(4 + WorldMapReveal.defaultRevealLegs + 1), state: here, region: region
        ) == .notRevealed)
        guard case .walk = JourneyWalkPlanner.decide(
            tapped: try node(4 + WorldMapReveal.defaultRevealLegs), state: here, region: region
        ) else { Issue.record("the furthest revealed node should be walkable"); return }
    }

    @Test("Too few Move Points is a refusal that names how far the balance reaches; a debt reaches nowhere")
    func tooFewMovePointsIsARefusal() throws {
        let short = JourneyWalkPlanner.decide(tapped: try node(3), state: state(position: 0, spendable: 2), region: region)
        guard case .cannotAfford(let plan, let affordable) = short else {
            Issue.record("expected a refusal, got \(short)"); return
        }
        #expect(plan.legs == 3 && affordable == 2)

        // The server reports spendable 0 for a negative balance.
        let debt = JourneyWalkPlanner.decide(
            tapped: try node(1), state: state(position: 0, spendable: 0, balance: -7), region: region
        )
        guard case .cannotAfford(_, let none) = debt else { Issue.record("expected a refusal, got \(debt)"); return }
        #expect(none == 0)
        #expect(JourneyWalkCopy.cannotAfford(affordableLegs: none, destination: "The Banner") == JourneyWalkCopy.cannotWalkYet)
    }

    @Test("An older server that does not price legs still gives a walk, unpriced")
    func unpricedWalk() throws {
        let decision = JourneyWalkPlanner.decide(
            tapped: try node(2), state: state(position: 0, spendable: 5, movePointsPerLeg: nil), region: region
        )
        guard case .walk(let plan) = decision else { Issue.record("expected a walk"); return }
        #expect(plan.cost == nil)
        #expect(JourneyWalkCopy.confirmDetail(plan) == "2 legs")
    }

    // MARK: The ordinal

    @Test("A fresh spend carries one past the server's last ordinal")
    func freshOrdinalFollowsTheServer() throws {
        let read = state(position: 2, spendable: 9, lastSpendOrdinal: 6)
        let plan = JourneyWalkPlan(fromLeg: 2, destination: try node(4), cost: 2)
        #expect(JourneySpendOrdinal.request(for: plan, state: read, pending: nil)
            == JourneySpendRequest(regionID: "lowlands", toLeg: 4, ordinal: 7))
    }

    @Test("An unanswered spend's ordinal is reused, whatever the destination, until a read shows it landed")
    func pendingOrdinalIsReusedUntilLanded() throws {
        let pending = JourneyPendingSpend(ordinal: 7, toLeg: 4)
        let beforeItLanded = state(position: 2, spendable: 9, lastSpendOrdinal: 6)
        let elsewhere = JourneyWalkPlan(fromLeg: 2, destination: try node(5), cost: 3)
        #expect(JourneySpendOrdinal.request(for: elsewhere, state: beforeItLanded, pending: pending)?.ordinal == 7)
        #expect(!JourneySpendOrdinal.hasLanded(pending, in: beforeItLanded))

        let afterItLanded = state(position: 4, spendable: 7, lastSpendOrdinal: 7)
        #expect(JourneySpendOrdinal.hasLanded(pending, in: afterItLanded))
        let onward = JourneyWalkPlan(fromLeg: 4, destination: try node(5), cost: 1)
        #expect(JourneySpendOrdinal.request(for: onward, state: afterItLanded, pending: pending)?.ordinal == 8)
    }

    @Test("Without the server's last ordinal the phone does not guess one")
    func olderServerCannotSpend() throws {
        let read = state(position: 0, spendable: 9, lastSpendOrdinal: nil)
        let plan = JourneyWalkPlan(fromLeg: 0, destination: try node(1), cost: 1)
        #expect(JourneySpendOrdinal.request(for: plan, state: read, pending: nil) == nil)
        #expect(!JourneySpendOrdinal.hasLanded(JourneyPendingSpend(ordinal: 1, toLeg: 1), in: read))
    }

    @Test("A pending spend survives being written and read back")
    func pendingSpendRoundTrips() throws {
        let pending = JourneyPendingSpend(ordinal: 12, toLeg: 9)
        let data = try JSONEncoder().encode(pending)
        #expect(try JSONDecoder().decode(JourneyPendingSpend.self, from: data) == pending)
    }

    @Test("The spend's answer is read from the status and, for the two 409s, the error code")
    func spendAnswersAreReadByCode() throws {
        func error(_ code: String) -> Data { Data(#"{"error":{"code":"\#(code)","message":"x"}}"#.utf8) }
        let spent = JourneySpendResponsePayload(
            balance: 4, position: 3, regionID: "lowlands", spendable: 4, respawnLeg: nil, nodeKind: "merchant",
            arrivals: [JourneyArrivalPayload(leg: 3, kind: "merchant", outcome: .shop)]
        )
        #expect(JourneySpendReply.read(status: 200, body: try APIJSONCoding.encode(spent)) == .success(.spent(spent)))
        #expect(JourneySpendReply.read(status: 409, body: error("wrong_ordinal")) == .success(.wrongOrdinal))
        #expect(JourneySpendReply.read(status: 409, body: error("insufficient_move_points"))
            == .success(.insufficientMovePoints))
        #expect(JourneySpendReply.read(status: 409, body: error("something_new")) == .failure(.otherConflict))
        #expect(JourneySpendReply.read(status: 400, body: error("invalid_leg")) == .success(.refused))
        #expect(JourneySpendReply.read(status: 401, body: Data()) == .failure(.unauthorised))
        #expect(JourneySpendReply.read(status: 503, body: Data()) == .failure(.server(status: 503)))
        #expect(JourneySpendReply.read(status: 200, body: Data("{}".utf8)) == .failure(.malformed))
    }

    // MARK: Arrivals

    @Test("Arrivals come back in leg order: waypoints pass, a den stops for its encounter, outcomes are notices")
    func arrivalsAreSequencedInLegOrder() throws {
        let arrivals = [
            JourneyArrivalPayload(leg: 8, kind: "den"),
            JourneyArrivalPayload(leg: 6, kind: "event", outcome: .clueScroll("scroll-1")),
            JourneyArrivalPayload(leg: 7, kind: "waypoint"),
            JourneyArrivalPayload(leg: 9, kind: "campfire", outcome: .rest)
        ]
        let steps = JourneyArrivalSteps.steps(for: arrivals, region: region)
        #expect(steps.map(\.leg) == [6, 7, 8, 9])
        #expect(steps[0].show == .notice(JourneyArrivalNotice(title: "The Cairn", lines: [JourneyWalkCopy.clueScroll])))
        #expect(steps[1].show == nil)
        #expect(steps[2].show == .encounter(speciesID: "moor_bandit"))
        #expect(steps[3].show == .notice(JourneyArrivalNotice(title: "The Shallows", lines: [JourneyWalkCopy.rested])))
    }

    @Test("Every outcome kind reads as its own notice, and the boss stops for its encounter")
    func everyOutcomeHasItsWords() throws {
        let item = JourneyArrivalOutcomePayload.item(JourneyArrivalItemPayload(itemID: "bread", quantity: 2))
        #expect(JourneyWalkCopy.lines(for: item) == ["Found 2 × Bread."])
        #expect(JourneyWalkCopy.lines(for: .shop) == [JourneyWalkCopy.merchant])
        #expect(JourneyWalkCopy.lines(for: .alreadyClaimed) == [JourneyWalkCopy.alreadyClaimed])
        let gathered = JourneyArrivalOutcomePayload.gather(JourneyArrivalGatherPayload(
            tableID: "orchard", name: "Orchard", items: [JourneyArrivalItemPayload(itemID: "bread", quantity: 1)]))
        #expect(JourneyWalkCopy.lines(for: gathered) == ["Orchard: Bread."])
        let bare = JourneyArrivalOutcomePayload.gather(JourneyArrivalGatherPayload(tableID: "orchard", name: "Orchard", items: []))
        #expect(JourneyWalkCopy.lines(for: bare) == ["Orchard: nothing to gather this time."])
        #expect(JourneyWalkCopy.lines(for: JourneyArrivalOutcomePayload()) == nil)

        let boss = JourneyArrivalSteps.steps(for: [JourneyArrivalPayload(leg: 11, kind: "boss")], region: region)
        #expect(boss.first?.show == .encounter(speciesID: "anvil"))
    }

    @Test("A walk with nothing reported still passes every leg and stops only where a species lives")
    func passThroughWalksEveryLeg() {
        let steps = JourneyArrivalSteps.passThrough(from: 6, to: 9, region: region)
        #expect(steps.map(\.leg) == [7, 8, 9])
        #expect(steps.map(\.show) == [nil, .encounter(speciesID: "moor_bandit"), nil])
        #expect(JourneyArrivalSteps.passThrough(from: 4, to: 4, region: region).isEmpty)
    }

    // MARK: Words

    @Test("Every line the walk can show passes the display vocabulary scan")
    func copyPassesTheVocabularyScan() throws {
        let plan = JourneyWalkPlan(fromLeg: 0, destination: try node(3), cost: 3)
        let samples = JourneyWalkCopy.staticCopy + [
            JourneyWalkCopy.confirmTitle(destination: "The Pedlar"),
            JourneyWalkCopy.confirmDetail(plan),
            JourneyWalkCopy.cannotAfford(affordableLegs: 2, destination: "The Pedlar"),
            "Found 2 × Bread."
        ]
        for sample in samples {
            #expect(DisplayCopyPolicy.violations(in: sample).isEmpty, "\(sample)")
            #expect(FightSurfaceStyle.violations(in: sample).isEmpty, "\(sample)")
        }
    }
}
