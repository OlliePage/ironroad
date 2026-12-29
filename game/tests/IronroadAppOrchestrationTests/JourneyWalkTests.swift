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
        lastSpendOrdinal: Int64? = 0, movePointsPerLeg: Int? = 1, bossDefeated: Bool? = nil
    ) -> JourneyStatePayload {
        JourneyStatePayload(
            balance: balance ?? spendable, position: position, regionID: "lowlands", spendable: spendable,
            lastSpendOrdinal: lastSpendOrdinal, movePointsPerLeg: movePointsPerLeg, bossDefeated: bossDefeated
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

    @Test("A fresh spend carries one past the server's last ordinal, and the leg its card was priced from")
    func freshOrdinalFollowsTheServer() throws {
        let read = state(position: 2, spendable: 9, lastSpendOrdinal: 6)
        let plan = JourneyWalkPlan(fromLeg: 2, destination: try node(4), cost: 2)
        #expect(JourneySpendOrdinal.request(for: plan, state: read, pending: nil)
            == JourneySpendRequest(regionID: "lowlands", fromLeg: 2, toLeg: 4, ordinal: 7))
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

    // MARK: The double-spend protection

    private final class MemoryPendingStore: JourneyPendingSpendStore {
        var pendingSpend: JourneyPendingSpend?
        var untoldWalk: JourneyUntoldWalk?
        var toldLostFight: Int64?
        init(_ pending: JourneyPendingSpend? = nil) { pendingSpend = pending }
    }

    private struct Unreachable: Error {}

    private func spent(
        position: Int, arrivals: [JourneyArrivalPayload] = [], bossDefeated: Bool? = nil
    ) -> JourneySpendReply {
        .spent(JourneySpendResponsePayload(
            balance: 5, position: position, regionID: "lowlands", spendable: 5,
            respawnLeg: nil, nodeKind: "waypoint", bossDefeated: bossDefeated, arrivals: arrivals
        ))
    }

    @Test("The pending ordinal is on the device before the request leaves, and a definite answer clears it")
    func pendingIsPersistedBeforeSending() async throws {
        let store = MemoryPendingStore()
        let plan = JourneyWalkPlan(fromLeg: 2, destination: try node(4), cost: 2)
        var heldWhenSent: JourneyPendingSpend?
        let outcome = await JourneySpender.walk(
            plan, state: state(position: 2, spendable: 9, lastSpendOrdinal: 6), region: region, store: store,
            send: { _ in heldWhenSent = store.pendingSpend; return self.spent(position: 4) },
            read: { Issue.record("a successful spend needs no read"); throw Unreachable() }
        )
        #expect(heldWhenSent == JourneyPendingSpend(ordinal: 7, toLeg: 4, fromLeg: 2),
                "an app killed while the request is in flight must still know its ordinal")
        guard case .walked(let after, _) = outcome else { Issue.record("expected a walk, got \(outcome)"); return }
        #expect(after.position == 4 && after.lastSpendOrdinal == 7)
        #expect(store.pendingSpend == nil)
    }

    @Test("Two players on one phone: the walk one of them is unsure of stays theirs, and is there when they are back")
    func pendingIsOnePlayers() throws {
        let suite = "JourneyWalkTests." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let unsure = JourneyPendingSpend(ordinal: 7, toLeg: 4)
        UserDefaultsJourneyPendingSpendStore(player: "owner", defaults: defaults).pendingSpend = unsure
        let friends = UserDefaultsJourneyPendingSpendStore(player: "friend", defaults: defaults)
        #expect(friends.pendingSpend == nil)
        friends.pendingSpend = JourneyPendingSpend(ordinal: 1, toLeg: 1)
        friends.pendingSpend = nil
        #expect(UserDefaultsJourneyPendingSpendStore(player: "owner", defaults: defaults).pendingSpend == unsure)

        let untold = JourneyUntoldWalk(ordinal: 7, fromLeg: 2, toLeg: 4)
        UserDefaultsJourneyPendingSpendStore(player: "owner", defaults: defaults).untoldWalk = untold
        #expect(friends.untoldWalk == nil)
        #expect(UserDefaultsJourneyPendingSpendStore(player: "owner", defaults: defaults).untoldWalk == untold)

        UserDefaultsJourneyPendingSpendStore(player: "owner", defaults: defaults).toldLostFight = 11
        #expect(friends.toldLostFight == nil)
        #expect(UserDefaultsJourneyPendingSpendStore(player: "owner", defaults: defaults).toldLostFight == 11)
    }

    // MARK: A walk paid for and not shown

    @Test("A walk whose answer was lost keeps where it set out from, and one kept by an earlier build still opens")
    func pendingSpendsBecomeUntoldWalks() throws {
        let pending = JourneyPendingSpend(ordinal: 7, toLeg: 9, fromLeg: 6)
        let landed = state(position: 9, spendable: 6, lastSpendOrdinal: 7)
        #expect(JourneyUntoldWalk(pending, landedIn: landed) == JourneyUntoldWalk(ordinal: 7, fromLeg: 6, toLeg: 9))
        // Not landed; used by another device's walk; knocked out since.
        for elsewhere in [(6, 6), (8, 7), (2, 7), (9, 8)] as [(Int, Int64)] {
            let read = state(position: elsewhere.0, spendable: 6, lastSpendOrdinal: elsewhere.1)
            #expect(JourneyUntoldWalk(pending, landedIn: read) == nil)
        }

        let older = try JSONDecoder().decode(JourneyPendingSpend.self, from: Data(#"{"ordinal":7,"toLeg":9}"#.utf8))
        #expect(older == JourneyPendingSpend(ordinal: 7, toLeg: 9))
        #expect(JourneyUntoldWalk(older, landedIn: landed) == nil)
    }

    @Test("What is still to be met on a walk not shown is met; what was fought, and what a fall or a later walk ended, is not")
    func untoldWalksMeetWhatIsLeft() {
        let walk = JourneyUntoldWalk(ordinal: 7, fromLeg: 5, toLeg: 9)
        let met = JourneyRecentEncounterPayload(leg: 7, speciesID: "reeve", spendOrdinal: 7)
        func read(position: Int = 9, ordinal: Int64 = 7, met: [JourneyRecentEncounterPayload]? = nil) -> JourneyStatePayload {
            JourneyStatePayload(balance: 7, position: position, regionID: "lowlands", spendable: 7,
                                lastSpendOrdinal: ordinal, recentEncounters: met)
        }
        func fights(_ walk: JourneyUntoldWalk, _ read: JourneyStatePayload) -> [Int] {
            walk.steps(in: read, region: region).filter(\.isEncounter).map(\.leg)
        }
        #expect(fights(walk, read(met: [met])) == [7, 8], "the creature on the road, and the den")
        #expect(walk.steps(in: read(met: [met]), region: region).map(\.leg) == [6, 7, 8, 9])
        #expect(fights(walk.walked(to: 7), read()) == [8])
        #expect(walk.walked(to: 3) == walk, "it never goes back")
        #expect(walk.walked(to: 8).steps(in: read(), region: region).isEmpty, "with nothing left to meet it is not walked again")
        #expect(walk.steps(in: read(position: 2), region: region).isEmpty)
        #expect(walk.steps(in: read(ordinal: 8), region: region).isEmpty)
    }

    @Test("A walk refused because a fight is open leaves no ordinal behind, and brings the fight with it")
    func anOpenFightClosesTheRoad() async throws {
        #expect(try JourneySpendReply.read(status: 409, body: Data(#"{"error":{"code":"encounter_open"}}"#.utf8)).get() == .fightOpen)
        let store = MemoryPendingStore()
        let fight = JourneyOpenFightPayload(speciesID: "moor_bandit", leg: 1)
        let outcome = await JourneySpender.walk(
            JourneyWalkPlan(fromLeg: 2, destination: try node(4), cost: 2),
            state: state(position: 2, spendable: 9, lastSpendOrdinal: 6), region: region, store: store,
            send: { _ in .fightOpen },
            read: {
                JourneyStatePayload(balance: 9, position: 2, regionID: "lowlands", spendable: 9,
                                    lastSpendOrdinal: 6, openFight: fight)
            }
        )
        guard case .fightOpen(let after) = outcome else { Issue.record("expected the open fight, got \(outcome)"); return }
        #expect(after?.openFight == fight)
        #expect(store.pendingSpend == nil)
    }

    @Test("A failure that leaves the outcome unknown keeps the ordinal, and the retry reuses it for any destination")
    func unknownOutcomesKeepThePendingOrdinal() async throws {
        let store = MemoryPendingStore()
        let read = state(position: 2, spendable: 9, lastSpendOrdinal: 6)
        let outcome = await JourneySpender.walk(
            JourneyWalkPlan(fromLeg: 2, destination: try node(4), cost: 2), state: read, region: region, store: store,
            send: { _ in throw Unreachable() }, read: { read }
        )
        guard case .unanswered = outcome else { Issue.record("expected no answer, got \(outcome)"); return }
        #expect(store.pendingSpend == JourneyPendingSpend(ordinal: 7, toLeg: 4, fromLeg: 2))

        var sent: [JourneySpendRequest] = []
        _ = await JourneySpender.walk(
            JourneyWalkPlan(fromLeg: 2, destination: try node(5), cost: 3), state: read, region: region, store: store,
            send: { sent.append($0); return self.spent(position: 5) }, read: { read }
        )
        #expect(sent.map(\.ordinal) == [7], "the retry must reuse the unanswered ordinal")
        #expect(store.pendingSpend == nil)
    }

    @Test("A refusal is a definite answer: nothing was written, so the ordinal is free again")
    func refusalsClearThePendingOrdinal() async throws {
        let plan = JourneyWalkPlan(fromLeg: 0, destination: try node(3), cost: 3)
        let before = state(position: 0, spendable: 5, lastSpendOrdinal: 2)
        let poorer = state(position: 0, spendable: 1, lastSpendOrdinal: 2)
        let short = MemoryPendingStore()
        let refusal = await JourneySpender.walk(
            plan, state: before, region: region, store: short,
            send: { _ in .insufficientMovePoints }, read: { poorer }
        )
        guard case .cannotAfford(let fresh) = refusal else { Issue.record("expected a refusal"); return }
        #expect(fresh == poorer)
        #expect(short.pendingSpend == nil)

        let refused = MemoryPendingStore()
        guard case .refused = await JourneySpender.walk(
            plan, state: before, region: region, store: refused, send: { _ in .refused }, read: { before }
        ) else { Issue.record("expected a refusal"); return }
        #expect(refused.pendingSpend == nil)
    }

    @Test("A used ordinal whose spend had landed replays every leg walked, stopping at the den on the way")
    func landedAfterAllReplaysTheLegs() async throws {
        let store = MemoryPendingStore(JourneyPendingSpend(ordinal: 7, toLeg: 9))
        let outcome = await JourneySpender.walk(
            JourneyWalkPlan(fromLeg: 6, destination: try node(9), cost: 3),
            state: state(position: 6, spendable: 9, lastSpendOrdinal: 6), region: region, store: store,
            send: { _ in .wrongOrdinal },
            read: { self.state(position: 9, spendable: 6, lastSpendOrdinal: 7) }
        )
        guard case .alreadySettled(let landed, let after, let steps) = outcome else {
            Issue.record("expected a settled spend, got \(outcome)"); return
        }
        #expect(landed)
        #expect(after.position == 9)
        #expect(steps.map(\.leg) == [7, 8, 9])
        #expect(steps[1].show == .encounter(speciesID: "moor_bandit"))
        #expect(store.pendingSpend == nil)
    }

    @Test("A used ordinal is settled only by a read: when the read fails the ordinal stays pending")
    func wrongOrdinalWithoutARead() async throws {
        let store = MemoryPendingStore()
        let outcome = await JourneySpender.walk(
            JourneyWalkPlan(fromLeg: 6, destination: try node(9), cost: 3),
            state: state(position: 6, spendable: 9, lastSpendOrdinal: 6), region: region, store: store,
            send: { _ in .wrongOrdinal }, read: { throw Unreachable() }
        )
        guard case .unanswered = outcome else { Issue.record("expected no answer, got \(outcome)"); return }
        #expect(store.pendingSpend == JourneyPendingSpend(ordinal: 7, toLeg: 9, fromLeg: 6))
    }

    @Test("A used ordinal spent by another device is not reported as this walk landing")
    func ordinalUsedElsewhere() async throws {
        let store = MemoryPendingStore()
        let outcome = await JourneySpender.walk(
            JourneyWalkPlan(fromLeg: 6, destination: try node(9), cost: 3),
            state: state(position: 6, spendable: 9, lastSpendOrdinal: 6), region: region, store: store,
            send: { _ in .wrongOrdinal },
            read: { self.state(position: 7, spendable: 8, lastSpendOrdinal: 7) }
        )
        guard case .alreadySettled(let landed, _, let steps) = outcome else { Issue.record("expected settled"); return }
        #expect(!landed)
        #expect(steps.map(\.leg) == [7])
        #expect(store.pendingSpend == nil)
    }

    @Test("A read older than the known state is ignored; a tap on a stale refusal or on nothing reads again")
    func staleReadsAndFreshReads() throws {
        let known = state(position: 5, spendable: 3, lastSpendOrdinal: 4)
        #expect(!JourneySpender.isCurrent(state(position: 2, spendable: 6, lastSpendOrdinal: 3), comparedWith: known))
        #expect(JourneySpender.isCurrent(state(position: 5, spendable: 9, lastSpendOrdinal: 4), comparedWith: known))
        #expect(JourneySpender.isCurrent(state(position: 2, spendable: 6, lastSpendOrdinal: nil), comparedWith: known))
        #expect(JourneySpender.isCurrent(known, comparedWith: nil))

        #expect(JourneySpender.wantsFreshRead(nil))
        let plan = JourneyWalkPlan(fromLeg: 0, destination: try node(2), cost: 2)
        #expect(JourneySpender.wantsFreshRead(.cannotAfford(plan, affordableLegs: 1)))
        #expect(!JourneySpender.wantsFreshRead(.walk(plan)))
        #expect(!JourneySpender.wantsFreshRead(.notAhead))
    }

    // MARK: Sent back to a campfire

    @Test("A read that puts the avatar back at a campfire replaces the known state; the read from before the fall does not")
    func knockOutMovesTheKnownStateBack() throws {
        let atTheDen = state(position: 8, spendable: 3, lastSpendOrdinal: 4)
        let atTheCampfire = state(position: 2, spendable: 3, lastSpendOrdinal: 4)
        #expect(JourneySpender.isCurrent(atTheCampfire, comparedWith: atTheDen))
        // No spend lies between the two, so only the fall can: a read that left
        // before it and arrived after it must not put the avatar back up the road.
        #expect(!JourneySpender.isCurrent(atTheDen, comparedWith: atTheCampfire))
        #expect(JourneySpender.isCurrent(
            state(position: 5, spendable: 0, lastSpendOrdinal: 5), comparedWith: atTheCampfire
        ))

        guard case .walk(let plan) = JourneyWalkPlanner.decide(
            tapped: try node(4), state: atTheCampfire, region: region
        ) else { Issue.record("the road from the campfire should be walkable again"); return }
        #expect(plan.fromLeg == 2 && plan.cost == 2)
    }

    @Test("A walk that landed before a knock-out replays nothing: the avatar is at the campfire already")
    func landedThenKnockedOutReplaysNothing() async throws {
        let store = MemoryPendingStore(JourneyPendingSpend(ordinal: 7, toLeg: 8))
        let outcome = await JourneySpender.walk(
            JourneyWalkPlan(fromLeg: 6, destination: try node(8), cost: 2),
            state: state(position: 6, spendable: 9, lastSpendOrdinal: 6), region: region, store: store,
            send: { _ in .wrongOrdinal },
            read: { self.state(position: 2, spendable: 7, lastSpendOrdinal: 7) }
        )
        guard case .alreadySettled(_, let after, let steps) = outcome else {
            Issue.record("expected a settled spend, got \(outcome)"); return
        }
        #expect(after.position == 2)
        #expect(steps.isEmpty)
        #expect(store.pendingSpend == nil)
    }

    @Test("An unanswered spend is still held after a knock-out, and its ordinal goes out again from the campfire")
    func pendingSpendSurvivesAKnockOut() async throws {
        let pending = JourneyPendingSpend(ordinal: 7, toLeg: 9)
        let store = MemoryPendingStore(pending)
        let sentBack = state(position: 2, spendable: 9, lastSpendOrdinal: 6)
        #expect(!JourneySpendOrdinal.hasLanded(pending, in: sentBack))

        var sent: [JourneySpendRequest] = []
        _ = await JourneySpender.walk(
            JourneyWalkPlan(fromLeg: 2, destination: try node(4), cost: 2), state: sentBack, region: region, store: store,
            send: { sent.append($0); return self.spent(position: 4) }, read: { sentBack }
        )
        #expect(sent == [JourneySpendRequest(regionID: "lowlands", fromLeg: 2, toLeg: 4, ordinal: 7)])
        #expect(store.pendingSpend == nil)
    }

    @Test("A walk agreed to before a knock-out is not sent: from the campfire it would cost more than the player saw")
    func planFromBeforeAKnockOutIsNotSent() async throws {
        let pending = JourneyPendingSpend(ordinal: 7, toLeg: 9)
        let store = MemoryPendingStore(pending)
        let outcome = await JourneySpender.walk(
            JourneyWalkPlan(fromLeg: 8, destination: try node(9), cost: 1),
            state: state(position: 2, spendable: 9, lastSpendOrdinal: 6), region: region, store: store,
            send: { _ in Issue.record("one leg was agreed to, not seven"); return self.spent(position: 9) },
            read: { throw Unreachable() }
        )
        guard case .refused = outcome else { Issue.record("expected a refusal, got \(outcome)"); return }
        #expect(store.pendingSpend == pending, "the unanswered spend may still have landed, so its ordinal stays held")
    }

    @Test("A walk priced from a leg the avatar has left pays nothing, and the next card is priced from where it stands",
          arguments: [
            (8, 8, 2), // Knocked out since, and this phone has not heard: it still has the avatar at the den.
            (7, 8, 8)  // Walked on since the card was shown: the card's price is too high now.
          ])
    func walkPricedFromALegTheAvatarHasLeft(pricedFrom: Int, known: Int, real: Int) async throws {
        let store = MemoryPendingStore()
        let truth = state(position: real, spendable: 9, lastSpendOrdinal: 6)
        var sent: [JourneySpendRequest] = []
        // The server takes a walk only from the leg the avatar stands on, or
        // from a phone that does not say.
        func answer(_ request: JourneySpendRequest) -> JourneySpendReply {
            sent.append(request)
            return (request.fromLeg ?? real) == real ? spent(position: request.toLeg) : .wrongOrdinal
        }

        let outcome = await JourneySpender.walk(
            JourneyWalkPlan(fromLeg: pricedFrom, destination: try node(9), cost: 9 - pricedFrom),
            state: state(position: known, spendable: 9, lastSpendOrdinal: 6), region: region, store: store,
            send: { answer($0) }, read: { truth }
        )
        guard case .alreadySettled(let landed, let after, let steps) = outcome else {
            Issue.record("expected nothing paid, got \(outcome)"); return
        }
        #expect(!landed)
        #expect(after == truth)
        #expect(steps.isEmpty)
        #expect(store.pendingSpend == nil)

        guard case .walk(let next) = JourneyWalkPlanner.decide(
            tapped: try node(real + 1), state: after, region: region
        ) else { Issue.record("the road from leg \(real) should be walkable"); return }
        #expect(next.cost == 1)
        guard case .walked = await JourneySpender.walk(
            next, state: after, region: region, store: store, send: { answer($0) }, read: { truth }
        ) else { Issue.record("a walk from where the avatar stands should be taken"); return }
        #expect(sent == [
            JourneySpendRequest(regionID: "lowlands", fromLeg: pricedFrom, toLeg: 9, ordinal: 7),
            JourneySpendRequest(regionID: "lowlands", fromLeg: real, toLeg: real + 1, ordinal: 7)
        ])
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

    @Test("Arrivals come back in leg order: waypoints pass, a den stops for its encounter, a campfire for its page, outcomes are notices")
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
        #expect(steps[3].show == .camp)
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

    // MARK: Met on the road (fi-wild-encounters)

    @Test("A creature on the road is met before what its leg ends at, and a leg with nothing at its end stops for it alone")
    func wildEncountersComeFirst() {
        let steps = JourneyArrivalSteps.steps(for: [
            JourneyArrivalPayload(leg: 9, kind: "campfire", outcome: .rest, wildSpeciesID: "moor_bandit"),
            JourneyArrivalPayload(leg: 7, kind: "waypoint", wildSpeciesID: "moor_bandit")
        ], region: region)
        #expect(steps == [
            JourneyArrivalStep(leg: 7, show: .encounter(speciesID: "moor_bandit")),
            JourneyArrivalStep(leg: 9, show: .encounter(speciesID: "moor_bandit")),
            JourneyArrivalStep(leg: 9, show: .camp)
        ])
    }

    @Test("A walk whose answer was lost still meets what the read says it met, and nothing from legs it did not cross")
    func lostAnswerStillMeetsThem() async throws {
        let met = [2, 7].map { JourneyRecentEncounterPayload(leg: $0, speciesID: "moor_bandit", spendOrdinal: 7) }
        let outcome = await JourneySpender.walk(
            JourneyWalkPlan(fromLeg: 5, destination: try node(7), cost: 2),
            state: state(position: 5, spendable: 9, lastSpendOrdinal: 6), region: region,
            store: MemoryPendingStore(JourneyPendingSpend(ordinal: 7, toLeg: 7)),
            send: { _ in .wrongOrdinal },
            read: {
                JourneyStatePayload(
                    balance: 7, position: 7, regionID: "lowlands", spendable: 7,
                    lastSpendOrdinal: 7, recentEncounters: met
                )
            }
        )
        guard case .alreadySettled(_, _, let steps) = outcome else {
            Issue.record("expected a settled spend, got \(outcome)"); return
        }
        #expect(steps == [
            JourneyArrivalStep(leg: 6, show: nil),
            JourneyArrivalStep(leg: 7, show: .encounter(speciesID: "moor_bandit"))
        ])
    }

    // MARK: What a lost fight left (fi-death)

    private static let dropped = Date(timeIntervalSince1970: 1_788_270_000)

    private func fallen(
        onLeg leg: Int, _ items: [ItemStack] = [ItemStack(itemID: "bread", quantity: 1)], isHeld: Bool? = nil
    ) -> PilePayload {
        PilePayload(FallenPilePayload(
            fightID: 1, speciesID: "reeve", regionID: "lowlands", leg: leg, isReached: false,
            droppedAt: Self.dropped, nextLossAt: Self.dropped.addingTimeInterval(86_400), isHeld: isHeld, items: items
        ))
    }

    @Test("The map tells how far on the pile is, and that one behind the traveller is in reach")
    func whereThePileIs() throws {
        let payload = fallen(onLeg: 4, isHeld: true)
        let ahead = try #require(JourneyPile(in: payload, regionID: "lowlands", position: 2))
        #expect(ahead.leg == 4 && ahead.legsAhead == 2 && !ahead.isInReach && ahead.isHeld)
        #expect(ahead.items == payload.remaining)
        for position in [4, 6] {
            #expect(JourneyPile(in: payload, regionID: "lowlands", position: position)?.isInReach == true)
        }
        #expect(JourneyPile(in: payload, regionID: "elsewhere", position: 6) == nil)
        #expect(JourneyPile(in: .empty, regionID: "lowlands", position: 6) == nil)
    }

    @Test("A walk stops at the pile it comes to, before anything waiting there")
    func walkStopsAtThePile() throws {
        let steps = JourneyArrivalSteps.passThrough(from: 6, to: 9, region: region)
        func stopping(_ payload: PilePayload?) -> [JourneyArrivalStep] {
            JourneyArrivalSteps.stopping(steps, atPileIn: payload, regionID: region.id)
        }
        let atTheDen = stopping(fallen(onLeg: 8))
        #expect(atTheDen.map(\.leg) == [7, 8, 8, 9])
        guard case .pile(let pile) = atTheDen[1].show else { Issue.record("expected the pile, got \(atTheDen[1])"); return }
        #expect(pile.isInReach && pile.items == [ItemStack(itemID: "bread", quantity: 1)])
        #expect(atTheDen[2].show == .encounter(speciesID: "moor_bandit"))
        #expect(atTheDen[3].show == nil)

        #expect(stopping(fallen(onLeg: 7)).map(\.leg) == [7, 8, 9], "a leg with nothing else on it is not stood on twice")
        // Left behind before, or still further on: the walk does not stop.
        #expect(stopping(fallen(onLeg: 5)) == steps)
        #expect(stopping(fallen(onLeg: 11)) == steps)
        #expect(stopping(nil) == steps)
    }

    @Test("The words before a fight name all of the pile, and the dearest thing in it goes next")
    func whatIsAtStake() throws {
        let payload = fallen(onLeg: 4, [ItemStack(itemID: "bread", quantity: 1), ItemStack(itemID: "iron_maul", quantity: 2)])
        let pile = try #require(JourneyPile(in: payload, regionID: "lowlands", position: 2))
        let maul = ItemCatalog.name(of: "iron_maul"), bread = ItemCatalog.name(of: "bread")
        #expect(JourneyPileCopy.atStake(pile, place: "The Orchard")
            == "You left \(bread), 2 × \(maul) at The Orchard. Fall here and it is gone for good.")
        #expect(JourneyPileCopy.nextLoss(pile, now: Self.dropped.addingTimeInterval(-86_400)) == "The road takes \(maul) in 2 days.")
        #expect(JourneyPileCopy.nextLoss(pile, now: Self.dropped) == "The road takes \(maul) within a day.")
    }

    // MARK: A beaten boss stays dead (fi-bosses)

    @Test("Only a beaten boss's own node stops offering its fight, and only once the server has said it is beaten")
    func beatenBossOffersNoFight() throws {
        let boss = try node(11)
        #expect(boss.speciesToFight(bossDefeated: nil) == "anvil", "an older server says nothing")
        #expect(boss.speciesToFight(bossDefeated: false) == "anvil")
        #expect(boss.speciesToFight(bossDefeated: true) == nil)
        #expect(try node(8).speciesToFight(bossDefeated: true) == "moor_bandit")
        #expect(try node(9).speciesToFight(bossDefeated: false) == nil)
    }

    /// What the answer says about the boss, what the phone last read, and
    /// whether the walk still stops for the boss's encounter.
    @Test("Walking to the boss stops for its fight until it is beaten, and always reaches its node",
          arguments: [
            (answer: false, known: nil, offered: true),
            (answer: true, known: false, offered: false),
            (answer: nil, known: true, offered: false),
            (answer: nil, known: nil, offered: true)
          ] as [(answer: Bool?, known: Bool?, offered: Bool)])
    func walkingToTheBoss(answer: Bool?, known: Bool?, offered: Bool) async throws {
        let arrivals = [("den", 8), ("campfire", 9), ("gather", 10), ("boss", 11)]
            .map { JourneyArrivalPayload(leg: $0.1, kind: $0.0) }
        let outcome = await JourneySpender.walk(
            JourneyWalkPlan(fromLeg: 7, destination: try node(11), cost: 4),
            state: state(position: 7, spendable: 9, lastSpendOrdinal: 6, bossDefeated: known),
            region: region, store: MemoryPendingStore(),
            send: { _ in self.spent(position: 11, arrivals: arrivals, bossDefeated: answer) },
            read: { Issue.record("a successful spend needs no read"); throw Unreachable() }
        )
        guard case .walked(let after, let steps) = outcome else { Issue.record("expected a walk, got \(outcome)"); return }
        #expect(after.position == 11)
        #expect(after.bossDefeated == answer ?? known)
        #expect(steps.map(\.leg) == [8, 9, 10, 11])
        #expect(steps.map(\.show) == [
            .encounter(speciesID: "moor_bandit"), nil, nil, offered ? .encounter(speciesID: "anvil") : nil
        ])
    }

    @Test("A walk to the boss whose answer was lost learns from the read whether it is beaten",
          arguments: [nil, false, true] as [Bool?])
    func lostAnswerAtTheBoss(bossDefeated: Bool?) async throws {
        let outcome = await JourneySpender.walk(
            JourneyWalkPlan(fromLeg: 7, destination: try node(11), cost: 4),
            state: state(position: 7, spendable: 9, lastSpendOrdinal: 6), region: region,
            store: MemoryPendingStore(JourneyPendingSpend(ordinal: 7, toLeg: 11)),
            send: { _ in .wrongOrdinal },
            read: { self.state(position: 11, spendable: 5, lastSpendOrdinal: 7, bossDefeated: bossDefeated) }
        )
        guard case .alreadySettled(let landed, let after, let steps) = outcome else {
            Issue.record("expected a settled spend, got \(outcome)"); return
        }
        #expect(landed && after.position == 11)
        #expect(steps.map(\.leg) == [8, 9, 10, 11])
        #expect(steps.map(\.show) == [
            .encounter(speciesID: "moor_bandit"), nil, nil,
            bossDefeated == true ? nil : .encounter(speciesID: "anvil")
        ])
    }

    // MARK: Another region (`wd-region-tiers`)

    /// What `GET /journey` says once the Anvil is beaten and a region has opened.
    private func openedJourney(index: Int = 1) throws -> JourneyStatePayload {
        let made = try WorldRegionOpening.region(index: index, for: .owner, levels: [:])
        let opened = try OpenedRegion(document: made.document)
        return JourneyStatePayload(
            balance: 40, position: 0, regionID: opened.id, spendable: 40 / opened.movePointsPerLeg,
            lastSpendOrdinal: 7, movePointsPerLeg: opened.movePointsPerLeg, bossDefeated: false, region: opened.payload,
            furthestLeg: 0, archive: [JourneyArchivedRegionPayload(
                index: 0, regionID: "lowlands", name: nil, bossSpeciesID: "anvil", endedAt: Self.dropped, legs: 11, lost: [])],
            regionDocument: made.documentKey
        )
    }

    @Test("A region a beaten boss opened becomes a road the phone can walk, with the names the server gave it",
          arguments: 1...6)
    func anOpenedRegionIsWalkable(index: Int) throws {
        let journey = try openedJourney(index: index)
        let sent = try #require(journey.region)
        let road = try #require(WorldMapRegion(opened: journey))
        #expect(road.id == journey.regionID && road.name == sent.name && road.legCount == sent.stops.count)
        let chart = ParchmentMapProjection(region: road, avatarLegIndex: 0)
        #expect(road.nodes.map { chart.title(for: $0) } == sent.stops.map(\.name))
        #expect(road.nodes.last?.speciesToFight(bossDefeated: false) == sent.stops.last?.speciesID)

        guard case .walk(let plan) = JourneyWalkPlanner.decide(
            tapped: try #require(road.node(atLegIndex: 2)), state: journey, region: road
        ) else { Issue.record("the second stop should be walkable"); return }
        #expect(plan.cost == journey.movePointsPerLeg.map { $0 * 2 })
        #expect(WorldMapRegion(opened: state(position: 0, spendable: 1)) == nil, "the Lowlands come with the app")
    }

    @Test("While the road drawn is not the one the server has the player on, no tap is a walk")
    func theOldRoadIsNotWalkable() throws {
        #expect(JourneyWalkPlanner.decide(tapped: try node(1), state: try openedJourney(), region: region) == .notRevealed)
    }

    @Test("A walk in an opened region keeps what the server said the region looks like")
    func aWalkKeepsTheRegion() async throws {
        let journey = try openedJourney()
        let road = try #require(WorldMapRegion(opened: journey))
        let outcome = await JourneySpender.walk(
            JourneyWalkPlan(fromLeg: 0, destination: try #require(road.node(atLegIndex: 1)), cost: 2),
            state: journey, region: road, store: MemoryPendingStore(),
            send: { sent in
                .spent(JourneySpendResponsePayload(
                    balance: 38, position: sent.toLeg, regionID: sent.regionID, spendable: 19,
                    respawnLeg: nil, nodeKind: "waypoint", arrivals: []))
            },
            read: { journey }
        )
        guard case .walked(let after, _) = outcome else { Issue.record("expected a walk, got \(outcome)"); return }
        #expect(after.position == 1 && after.region == journey.region)
        #expect(after.archive == journey.archive && after.furthestLeg == 1)
        #expect(after.regionDocument == journey.regionDocument)
    }

    @Test("A knock-out says what it cost: where the traveller wakes, how far back, and the price of the way up again")
    func whatAKnockOutCost() {
        func wakes(on leg: Int?, at campfire: Int?, price: Int? = 2, paidTo: Int? = nil) -> String {
            JourneyWalkCopy.wakes(fellOn: leg, paidTo: paidTo, state: JourneyStatePayload(
                balance: 0, position: campfire ?? 0, regionID: region.id, spendable: 0, respawnLeg: campfire,
                movePointsPerLeg: price), region: region)
        }
        #expect(wakes(on: 8, at: 2) == "You wake at The Hearth. You lose 6 legs: 12 Move Points to walk again.")
        #expect(wakes(on: 1, at: nil, price: 1)
            == "You have rested at no campfire, so you wake at The Gate. You lose 1 leg: 1 Move Point to walk again.")
        #expect(wakes(on: 3, at: 2, price: nil) == "You wake at The Hearth. You lose 1 leg.")
        // The walk it broke off was paid for whole.
        #expect(wakes(on: 3, at: 2, paidTo: 5) == "You wake at The Hearth. You lose 1 leg: 2 Move Points to walk again. "
            + "The 2 legs you had paid for beyond that are lost.")
        #expect(wakes(on: 7, at: 9, paidTo: 10) == "You wake at The Shallows. The 1 leg you had paid for beyond that is lost.")
        #expect(wakes(on: 8, at: 2, paidTo: 8) == wakes(on: 8, at: 2))
        // Woken further up a walk already paid for, or a fight taken up again.
        #expect(wakes(on: 7, at: 9) == "You wake at The Shallows.")
        #expect(wakes(on: nil, at: 9) == "You wake at The Shallows.")
        #expect(JourneyWalkCopy.wakes(fellOn: 3, state: nil, region: region) == "You wake at the last campfire.")
    }

    // MARK: Short cuts (`wd-shortcuts`)

    /// A nine-stop road at 4 Move Points a leg, with a short cut from the
    /// campfire to the third stop after it, for 5.
    private func journeyWithAShortcut(balance: Int, isOpen: Bool) throws -> (JourneyStatePayload, WorldMapRegion) {
        let kinds = ["waypoint", "waypoint", "campfire", "waypoint", "waypoint", "event", "waypoint", "merchant", "boss"]
        let stops = kinds.enumerated().map { leg, kind in
            JourneyRegionPayload.Stop(
                id: "stop\(leg)", name: "Stop \(leg)", kind: kind, x: 50, y: 90 - leg * 10,
                speciesID: kind == "boss" ? "moss_witch" : nil)
        }
        let shortcut = JourneyRegionPayload.Shortcut(
            id: "beam", fromLeg: 2, toLeg: 5, cost: 5, skill: .core, level: 60, bestLevel: isOpen ? 60 : 54)
        let journey = JourneyStatePayload(
            balance: balance, position: 1, regionID: "moor", spendable: balance / 4, lastSpendOrdinal: 3,
            movePointsPerLeg: 4, bossDefeated: false,
            region: JourneyRegionPayload(
                index: 1, name: "The Moor", width: 100, height: 100, stops: stops, shortcuts: [shortcut]))
        return (journey, try #require(WorldMapRegion(opened: journey)))
    }

    @Test("A walk takes an open short cut, for less than the road costs, and tells the server which one")
    func anOpenShortcut() throws {
        let (journey, road) = try journeyWithAShortcut(balance: 9, isOpen: true)
        guard case .walk(let plan) = JourneyWalkPlanner.decide(
            tapped: try #require(road.node(atLegIndex: 5)), state: journey, region: road
        ) else { Issue.record("nine Move Points reach the event by the short cut"); return }
        #expect(plan.cost == 9)
        #expect(JourneyWalkCopy.confirmLines(plan) == ["2 legs · 9 Move Points · Balance"])
        #expect(JourneySpendOrdinal.request(for: plan, state: journey, pending: nil)
            == JourneySpendRequest(regionID: "moor", fromLeg: 1, toLeg: 5, ordinal: 4, shortcuts: ["beam"]))
    }

    @Test("Chosen on the chart, the road is walked past an open short cut, at the road's price")
    func byTheRoadPastAnOpenShortcut() throws {
        let (journey, road) = try journeyWithAShortcut(balance: 16, isOpen: true)
        func decide(balance: Int, _ chosen: Set<String>) throws -> JourneyTapDecision {
            JourneyWalkPlanner.decide(
                tapped: try #require(road.node(atLegIndex: 5)), state: balance == 16 ? journey : try journeyWithAShortcut(balance: balance, isOpen: true).0,
                region: road, taking: chosen)
        }
        guard case .walk(let plan) = try decide(balance: 16, []) else { Issue.record("sixteen reach it by the road"); return }
        #expect(plan.cost == 16 && plan.legs == 4)
        #expect(JourneySpendOrdinal.request(for: plan, state: journey, pending: nil)?.shortcuts == nil)
        guard case .cannotAfford(_, let affordable) = try decide(balance: 9, []) else { Issue.record("nine do not"); return }
        #expect(affordable == 2)
        guard case .walk = try decide(balance: 9, ["beam"]) else { Issue.record("nine reach it by the short cut"); return }
    }

    @Test("After a walk the chart still knows the scores, and which stops nobody has stood on", arguments: [true, false])
    func whatAWalkLeavesOnTheChart(byShortcut: Bool) async throws {
        let (opened, road) = try journeyWithAShortcut(balance: 16, isOpen: true)
        let scores = [JourneyStopRecordPayload(leg: 8, lost: 2, won: 0)]
        let journey = JourneyStatePayload(
            balance: 16, position: 1, regionID: "moor", spendable: 4, lastSpendOrdinal: 3, movePointsPerLeg: 4,
            region: opened.region, furthestLeg: byShortcut ? 1 : 5, stopRecords: scores, goneRoundLegs: byShortcut ? [] : [3, 4])
        guard case .walk(let plan) = JourneyWalkPlanner.decide(
            tapped: try #require(road.node(atLegIndex: 5)), state: journey, region: road, taking: byShortcut ? ["beam"] : []
        ) else { Issue.record("sixteen reach it either way"); return }
        let outcome = await JourneySpender.walk(
            plan, state: journey, region: road, store: MemoryPendingStore(),
            send: { .spent(JourneySpendResponsePayload(
                balance: 0, position: $0.toLeg, regionID: $0.regionID, spendable: 0, respawnLeg: 2, nodeKind: "event", arrivals: [])) },
            read: { journey })
        guard case .walked(let after, _) = outcome else { Issue.record("expected a walk, got \(outcome)"); return }
        #expect(after.stopRecords == scores && after.goneRoundLegs == (byShortcut ? [3, 4] : []))
    }

    @Test("A locked short cut says what opens it, and the walk goes by the road")
    func aLockedShortcut() throws {
        let (journey, road) = try journeyWithAShortcut(balance: 16, isOpen: false)
        guard case .walk(let plan) = JourneyWalkPlanner.decide(
            tapped: try #require(road.node(atLegIndex: 5)), state: journey, region: road
        ) else { Issue.record("sixteen Move Points reach the event by the road"); return }
        #expect(plan.cost == 16)
        #expect(JourneyWalkCopy.confirmLines(plan) == ["4 legs · 16 Move Points", "Locked short cut: Core 60, you have 54"])
        #expect(JourneySpendOrdinal.request(for: plan, state: journey, pending: nil)?.shortcuts == nil)
    }

    @Test("A Move Point short of the short cut, the card says how far the road can be walked")
    func shortOfAShortcut() throws {
        let (journey, road) = try journeyWithAShortcut(balance: 8, isOpen: true)
        guard case .cannotAfford(let plan, let affordable) = JourneyWalkPlanner.decide(
            tapped: try #require(road.node(atLegIndex: 5)), state: journey, region: road
        ) else { Issue.record("eight Move Points are one too few"); return }
        #expect(plan.cost == 9 && affordable == 2)
    }

    @Test("A knock-out counts the way back by a short cut that is open", arguments: [true, false])
    func wokenBeforeAShortcut(isOpen: Bool) throws {
        let (_, road) = try journeyWithAShortcut(balance: 9, isOpen: isOpen)
        let woken = JourneyStatePayload(
            balance: 0, position: 2, regionID: "moor", spendable: 0, respawnLeg: 2, movePointsPerLeg: 4)
        #expect(JourneyWalkCopy.wakes(fellOn: 6, state: woken, region: road) == (isOpen
            ? "You wake at Stop 2. You lose 2 legs: 9 Move Points to walk again."
            : "You wake at Stop 2. You lose 4 legs: 16 Move Points to walk again."))
    }

    @Test("A short cut counts as one leg of what the player can see, locked or open", arguments: [true, false])
    func aShortcutIsSeenAsOneLeg(isOpen: Bool) throws {
        let (_, road) = try journeyWithAShortcut(balance: 9, isOpen: isOpen)
        func furthest(from leg: Int) -> Int? { WorldMapReveal.revealedNodes(in: road, atLegIndex: leg).last?.legIndex }
        #expect(furthest(from: 1) == 6)
        #expect(furthest(from: 2) == 7)
        #expect(furthest(from: 3) == 6, "it starts behind")
    }

    // MARK: Forks (`wd-route-forks`)

    /// The journey at the third stop of `game/tests/Fixtures/world/forked-road.json`, where the road divides: by the mill or by the
    /// cave, and one road again at the sixth stop. It divides once more at the seventh.
    static func journeyAtAFork(at leg: Int = 3) throws -> (JourneyStatePayload, WorldMapRegion) {
        let file = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Fixtures/world/forked-road.json")
        let opened = try OpenedRegion(document: WorldJSON.parse(String(contentsOf: file, encoding: .utf8)))
        let journey = JourneyStatePayload(
            balance: 40, position: leg, regionID: opened.id, spendable: 20, lastSpendOrdinal: 1,
            movePointsPerLeg: opened.movePointsPerLeg, bossDefeated: false, region: opened.payload, furthestLeg: leg)
        return (journey, try #require(WorldMapRegion(opened: journey)))
    }

    @Test("Past a fork nobody is taken down a way they have not named; named, it is on the card and on what is sent")
    func aWalkIntoAFork() throws {
        let (journey, road) = try Self.journeyAtAFork()
        func decide(_ id: String, _ ways: [String]) throws -> JourneyTapDecision {
            JourneyWalkPlanner.decide(tapped: try #require(road.stop(id)), state: journey, region: road, through: ways)
        }
        #expect(try decide("mill", []) == .divides && decide("ford", []) == .divides)
        #expect(try decide("cave", ["mill"]) == .notRevealed && decide("ford", ["elsewhere"]) == .notRevealed)
        guard case .walk(let plan) = try decide("garden", ["cave"]) else { Issue.record("the cave's way is open"); return }
        #expect(plan.cost == 4 && plan.toLeg == 5 && plan.destination.name == "The Garden")
        #expect(JourneyWalkCopy.confirmLines(plan) == ["2 legs · 4 Move Points", "The way not taken closes for good."])
        #expect(JourneySpendOrdinal.request(for: plan, state: journey, pending: nil)
            == JourneySpendRequest(regionID: "forked_road", fromLeg: 3, toLeg: 5, ordinal: 2, ways: ["cave"]))
        // Up to the fork there is one road.
        let (before, _) = try Self.journeyAtAFork(at: 1)
        guard case .walk(let short) = JourneyWalkPlanner.decide(tapped: try #require(road.stop("hearth")), state: before, region: road)
        else { Issue.record("the fork itself can be walked to"); return }
        #expect(short.ways.isEmpty && JourneySpendOrdinal.request(for: short, state: before, pending: nil)?.ways == nil)
    }

    @Test("Walked, the way taken is the road the phone has: it stops for what lives there, and the other is gone")
    func aWayWalked() async throws {
        let (journey, road) = try Self.journeyAtAFork()
        guard case .walk(let plan) = JourneyWalkPlanner.decide(
            tapped: try #require(road.stop("garden")), state: journey, region: road, through: ["cave"]
        ) else { Issue.record("the cave's way is open"); return }
        for answerIsLost in [false, true] {
            let there = try #require(journey.region?.taking(["cave"], to: 5))
            let outcome = await JourneySpender.walk(
                plan, state: journey, region: road, store: MemoryPendingStore(),
                send: { sent in
                    if answerIsLost { return .wrongOrdinal }
                    return .spent(JourneySpendResponsePayload(
                        balance: 36, position: sent.toLeg, regionID: sent.regionID, spendable: 18, respawnLeg: 3, nodeKind: "gather",
                        arrivals: [.init(leg: 4, kind: "den"), .init(leg: 5, kind: "gather")]))
                },
                read: {
                    JourneyStatePayload(
                        balance: 36, position: 5, regionID: journey.regionID, spendable: 18, lastSpendOrdinal: 2, movePointsPerLeg: 2,
                        bossDefeated: false, region: there, furthestLeg: 5)
                })
            let (after, steps): (JourneyStatePayload, [JourneyArrivalStep])
            switch outcome {
            case .walked(let state, let taken): (after, steps) = (state, taken)
            case .alreadySettled(_, let state, let taken): (after, steps) = (state, taken)
            default: Issue.record("expected a walk, got \(outcome)"); return
            }
            #expect(steps.first?.show == .encounter(speciesID: "moor_bandit"))
            #expect(after.region == there)
            let known = try #require(WorldMapRegion(opened: after))
            #expect(known.stop("mill") == nil && known.node(atLegIndex: 4)?.id == "cave")
            #expect(known.nextFork(from: 5) == 7 && road.nextFork(from: 3) == 3 && road.nextFork(from: 8) == nil)
        }
    }

    // MARK: Words

    @Test("Every line the walk can show passes the display vocabulary scan")
    func copyPassesTheVocabularyScan() throws {
        let plan = JourneyWalkPlan(fromLeg: 0, destination: try node(3), cost: 3)
        let gates = Skill.allCases.enumerated().flatMap { index, skill in
            [true, false].map { isOpen in
                JourneyRegionPayload.Shortcut(
                    id: "\(skill)", fromLeg: index * 2, toLeg: index * 2 + 2, cost: 1, skill: skill, level: 60,
                    bestLevel: isOpen ? 60 : 54)
            }
        }
        let gated = JourneyWalkPlan(fromLeg: 0, destination: WorldMapNode(
            id: "far", kind: .waypoint, legIndex: 30, position: MapPoint(x: 0, y: 0)), cost: 9, shortcuts: gates)
        let far = JourneyPile(leg: 8, legsAhead: 6, items: [], nextLossAt: Self.dropped)
        let next = JourneyPile(leg: 8, legsAhead: 1, items: [ItemStack(itemID: "bread", quantity: 2)],
                               nextLossAt: Self.dropped, isHeld: true)
        let samples = JourneyWalkCopy.staticCopy + JourneyPileCopy.staticCopy + [
            JourneyPileCopy.place(far, name: "The Moor"),
            JourneyPileCopy.place(next, name: "The Moor"),
            JourneyPileCopy.nextLoss(far, now: Self.dropped),
            JourneyPileCopy.nextLoss(next, now: Self.dropped),
            JourneyPileCopy.atStake(next, place: "The Moor"),
            JourneyPileCopy.nextLoss(far, now: Self.dropped.addingTimeInterval(-200_000)),
            JourneyWalkCopy.confirmTitle(destination: "The Pedlar"),
            JourneyWalkCopy.cannotAfford(affordableLegs: 2, destination: "The Pedlar"),
            JourneyPileCopy.lostWithTheRoad(boss: "The Anvil"),
            JourneyWalkCopy.regionOpened(region, after: region, movePointsPerLeg: 2),
            "Found 2 × Bread."
        ]
        // What a knock-out cost is read on the page of the fight itself.
        let woken = JourneyStatePayload(
            balance: 0, position: 2, regionID: region.id, spendable: 0, respawnLeg: 2, movePointsPerLeg: 2)
        let unrested = JourneyStatePayload(balance: 0, position: 0, regionID: region.id, spendable: 0)
        let knockOuts: [String] = [
            JourneyWalkCopy.wakes(fellOn: 3, paidTo: 5, state: woken, region: region),
            JourneyWalkCopy.wakes(fellOn: 3, state: unrested, region: region),
            JourneyWalkCopy.wakes(fellOn: 3, state: nil, region: region)
        ]
        for sample in samples + knockOuts + JourneyWalkCopy.confirmLines(plan) {
            #expect(DisplayCopyPolicy.violations(in: sample).isEmpty, "\(sample)")
            #expect(FightSurfaceStyle.violations(in: sample).isEmpty, "\(sample)")
        }
        // A gate is a requirement, so it may name its skill.
        let chart = RouteChart(of: region, at: 0, state: nil)
        let atTheGates: [String] = gates.flatMap { shortcut in
            let gate = RouteGraph.Leg.Gate(shortcut)
            return gate.lines + [chart.detail(of: gate, price: shortcut.cost)]
        }
        for sample in JourneyWalkCopy.confirmLines(gated) + atTheGates {
            #expect(DisplayCopyPolicy.violations(in: sample).isEmpty, "\(sample)")
            #expect(FightSurfaceStyle.violations(lockLabel: sample).isEmpty, "\(sample)")
        }
    }
}
