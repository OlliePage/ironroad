import Foundation
import IronroadCore
import Testing
@testable import Ironroad

/// The walk on the phone, stopped by what is met on the road and by what a
/// lost fight left there. The rules are `JourneyWalk`'s and `JourneyPile`'s;
/// this is what the store does when one of them closes.
@MainActor
@Suite("Phone journey store")
struct PhoneJourneyStoreTests {
    private static let fell = Date(timeIntervalSince1970: 1_788_270_000)

    /// Who is signed in on the phone.
    private final class SignedIn {
        var name = "owner"
    }

    private func freshDefaults() throws -> UserDefaults {
        try #require(UserDefaults(suiteName: "journey-store-\(UUID().uuidString)"))
    }

    private func store(
        _ stub: FightServerStub, for player: SignedIn = SignedIn(), defaults: UserDefaults? = nil
    ) throws -> PhoneJourneyStore {
        let defaults = try defaults ?? freshDefaults()
        return PhoneJourneyStore(region: .lowlands, defaults: defaults, player: { player.name }, makeClient: {
            SkillsAPIClient(baseURL: URL(string: "https://example.invalid")!, readKey: "read",
                            appWriteKey: "write", transport: { try await stub.send($0) })
        })
    }

    private func state(
        position: Int, ordinal: Int64, met: [Int] = [], openFight: JourneyOpenFightPayload? = nil,
        lostFight: JourneyLostFightPayload? = nil
    ) -> JourneyStatePayload {
        JourneyStatePayload(
            balance: 9, position: position, regionID: "lowlands", spendable: 9, lastSpendOrdinal: ordinal,
            movePointsPerLeg: 1,
            recentEncounters: met.map { JourneyRecentEncounterPayload(leg: $0, speciesID: "moor_bandit", spendOrdinal: ordinal) },
            openFight: openFight, lostFight: lostFight
        )
    }

    private func coordinator(_ stub: FightServerStub) -> PhoneFightCoordinator {
        PhoneFightCoordinator(makeClient: {
            SkillsAPIClient(baseURL: URL(string: "https://example.invalid")!, readKey: "read",
                            appWriteKey: "write", transport: { try await stub.send($0) })
        })
    }

    private func pile(onLeg leg: Int) -> PilePayload {
        let items = [ItemStack(itemID: "bread", quantity: 1)]
        return PilePayload(fightID: 3, speciesID: "reeve", droppedAt: Self.fell, remaining: items, piles: [
            FallenPilePayload(fightID: 3, speciesID: "reeve", regionID: "lowlands", leg: leg, isReached: false,
                              droppedAt: Self.fell, nextLossAt: Self.fell.addingTimeInterval(86_400), items: items)
        ])
    }

    /// A store that has walked from leg 2 to leg 5 and met a bandit on leg 3.
    private func stoppedOnLegThree(
        _ stub: FightServerStub, defaults: UserDefaults? = nil
    ) async throws -> PhoneJourneyStore {
        await stub.reply("GET", "/journey", status: 200, body: try APIJSONCoding.encode(state(position: 2, ordinal: 1)))
        let answer = JourneySpendResponsePayload(state: state(position: 5, ordinal: 2), arrivals: [
            JourneyArrivalPayload(leg: 3, kind: "merchant", wildSpeciesID: "moor_bandit"),
            JourneyArrivalPayload(leg: 4, kind: "gather"),
            JourneyArrivalPayload(leg: 5, kind: "treasure")
        ])
        await stub.reply("POST", "/journey/spend", status: 200, body: try APIJSONCoding.encode(answer))
        let journey = try store(stub, defaults: defaults)
        await journey.refresh()
        let cache = try #require(WorldMapRegion.lowlands.node(atLegIndex: 5))
        await journey.tap(cache)
        await journey.confirm()
        return journey
    }

    // MARK: No way past what waits

    @Test("A walk whose answer was lost, and that a new launch finds landed, still stops at what it met")
    func aLostAnswerIsToldAfterARelaunch() async throws {
        let stub = FightServerStub(), defaults = try freshDefaults()
        await stub.reply("GET", "/journey", status: 200, body: try APIJSONCoding.encode(state(position: 2, ordinal: 1)))
        await stub.reply("POST", "/journey/spend", status: 503)
        let before = try store(stub, defaults: defaults)
        await before.refresh()
        await before.tap(try #require(WorldMapRegion.lowlands.node(atLegIndex: 5)))
        await before.confirm()
        guard case .failed = before.phase else { Issue.record("\(before.phase)"); return }

        let next = FightServerStub()
        await next.reply("GET", "/journey", status: 200,
                         body: try APIJSONCoding.encode(state(position: 5, ordinal: 2, met: [3])))
        let after = try store(next, defaults: defaults)
        await after.refresh()
        #expect(after.waitingEncounter == PhoneJourneyStore.WaitingEncounter(speciesID: "moor_bandit", leg: 3))
        await after.encounterClosed()
        #expect(after.phase == .idle)
        #expect(after.displayedLeg == 5)
        await after.refresh()
        #expect(after.phase == .idle, "walked past once, it is not met again")
        #expect(await next.requests("POST", "/journey/spend").isEmpty)
    }

    @Test("Closing the app in front of a creature is no way past it; a fight lost there ends the walk for good")
    func closingTheAppPassesNothing() async throws {
        let defaults = try freshDefaults()
        _ = try await stoppedOnLegThree(FightServerStub(), defaults: defaults)

        let next = FightServerStub()
        await next.reply("GET", "/journey", status: 200,
                         body: try APIJSONCoding.encode(state(position: 5, ordinal: 2, met: [3])))
        await next.reply("GET", "/journey", status: 200, body: try APIJSONCoding.encode(state(position: 2, ordinal: 2)))
        let again = try store(next, defaults: defaults)
        await again.refresh()
        #expect(again.waitingEncounter?.leg == 3)

        await again.encounterClosed(knockedOut: true)
        await again.refresh()
        #expect(again.phase == .idle)
        #expect(again.displayedLeg == 2)
    }

    @Test("A fight left open is the first thing on the road, and a tap further on leads back to it")
    func theOpenFightComesFirst() async throws {
        let stub = FightServerStub()
        let open = FightFixtures.ticket(fightID: 11, species: "reeve", seed: 99)
        let onTheRoad = JourneyOpenFightPayload(speciesID: "reeve", leg: 3)
        await stub.reply("GET", "/journey", status: 200,
                         body: try APIJSONCoding.encode(state(position: 5, ordinal: 2, openFight: onTheRoad)))
        await stub.reply("GET", "/fights/open", status: 200, body: try APIJSONCoding.encode(open))
        let journey = try store(stub), fight = coordinator(stub)
        journey.fight = fight
        await journey.refresh()
        #expect(fight.phase == .encounter(.resuming(open), .undiscovered))
        #expect(journey.displayedLeg == 3, "at the fight, not at the walk's end")

        // As if bringing it up had failed: the road still leads nowhere else.
        fight.leave()
        await journey.tap(try #require(WorldMapRegion.lowlands.node(atLegIndex: 6)))
        #expect(journey.phase == .idle)
        #expect(fight.phase == .encounter(.resuming(open), .undiscovered))
        #expect(await stub.requests("POST", "/journey/spend").isEmpty)
    }

    @Test("A fight that failed to open and is open on the server all the same stops the walk where it is")
    func aFightThatOpenedUnheardStopsTheWalk() async throws {
        let stub = FightServerStub()
        let journey = try await stoppedOnLegThree(stub)
        await stub.reply("GET", "/journey", status: 200, body: try APIJSONCoding.encode(
            state(position: 5, ordinal: 2, openFight: JourneyOpenFightPayload(speciesID: "moor_bandit", leg: 3))))
        // The stub gives its older answer once more before the newer one.
        await journey.refresh()
        #expect(journey.waitingEncounter?.leg == 3)
        await journey.fightClosed(.failed("No answer."))
        #expect(journey.phase == .idle)
        #expect(journey.displayedLeg == 3)
    }

    @Test("A fight lost by leaving it open is shown on the road until its ending has been read, and then never again")
    func aFightLeftTooLongIsToldOnce() async throws {
        let stub = FightServerStub(), defaults = try freshDefaults()
        let result = FightResultPayload(fightID: 11, outcome: .knockedOut, turns: 1, fingerprint: "a", kept: [], dropped: [],
                                        bag: .init(stacks: [], worn: [], coins: 0), leftOpen: true)
        let lost = JourneyLostFightPayload(ticket: FightFixtures.ticket(fightID: 11, species: "reeve", seed: 99), result: result)
        await stub.reply("GET", "/journey", status: 200,
                         body: try APIJSONCoding.encode(state(position: 2, ordinal: 2, lostFight: lost)))
        for hasBeenRead in [false, false, true] {
            // A new launch each time. The first is closed with the ending still on the screen.
            let journey = try store(stub, defaults: defaults), fight = coordinator(stub)
            journey.fight = fight
            await journey.refresh()
            #expect(journey.displayedLeg == 2)
            #expect(fight.phase.isKnockOut == !hasBeenRead)
            if hasBeenRead { #expect(fight.phase == .idle) }
            guard fight.phase != .idle, defaults.bool(forKey: "closed once") else {
                defaults.set(true, forKey: "closed once")
                continue
            }
            let closed = fight.phase
            fight.dismissEnding()
            await journey.fightClosed(closed)
            await journey.refresh()
            #expect(fight.phase == .idle)
        }
    }

    // MARK: Walking on, and what was dropped

    @Test("Walking on from what was met goes on up the road; being knocked out by it does not")
    func aKnockOutEndsTheWalk() async throws {
        let walkedOn = try await stoppedOnLegThree(FightServerStub())
        #expect(walkedOn.waitingEncounter == PhoneJourneyStore.WaitingEncounter(speciesID: "moor_bandit", leg: 3))
        await walkedOn.encounterClosed()
        #expect(walkedOn.phase == .idle)
        #expect(walkedOn.displayedLeg == 5)

        let stub = FightServerStub()
        let fell = try await stoppedOnLegThree(stub)
        await fell.encounterClosed(knockedOut: true)
        #expect(fell.phase == .idle)
        #expect(fell.displayedLeg == 3, "not up the road, where the last read still has the traveller")
    }

    @Test("A pile come to on a walk is offered, picked up once and gone; a failure keeps the card and says so")
    func aPileIsPickedUp() async throws {
        let stub = FightServerStub()
        await stub.reply("GET", "/journey", status: 200, body: try APIJSONCoding.encode(state(position: 4, ordinal: 1)))
        await stub.reply("GET", "/pile", status: 200, body: try APIJSONCoding.encode(pile(onLeg: 5)))
        await stub.reply("GET", "/pile", status: 200, body: try APIJSONCoding.encode(PilePayload.empty))
        await stub.reply("POST", "/journey/spend", status: 200, body: try APIJSONCoding.encode(
            JourneySpendResponsePayload(state: state(position: 5, ordinal: 2),
                                        arrivals: [JourneyArrivalPayload(leg: 5, kind: "treasure")])))
        await stub.reply("POST", "/pile/recover", status: 503)
        await stub.reply("POST", "/pile/recover", status: 200, body: try APIJSONCoding.encode(pile(onLeg: 5)))
        let journey = try store(stub)
        await journey.refresh()
        #expect(journey.pile?.legsAhead == 1)

        // Seen from the map, it cannot be picked up from here.
        journey.openPile()
        await journey.pickUpPile()
        #expect(await stub.requests("POST", "/pile/recover").isEmpty)
        await journey.leavePile()
        #expect(journey.phase == .idle)

        let cache = try #require(WorldMapRegion.lowlands.node(atLegIndex: 5))
        await journey.tap(cache)
        await journey.confirm()
        guard case .pile(let found, failure: nil) = journey.phase else { Issue.record("expected the pile, got \(journey.phase)"); return }
        #expect(found.isInReach)
        await journey.pickUpPile()
        #expect(journey.phase == .pile(found, failure: JourneyPileCopy.failed))
        await journey.pickUpPile()
        #expect(journey.phase == .idle)
        #expect(journey.pile == nil)
    }

    @Test("What one player dropped is not the next one's to pick up, though the card was open when they signed in")
    func aPileIsOnePlayers() async throws {
        let stub = FightServerStub()
        await stub.reply("GET", "/journey", status: 200, body: try APIJSONCoding.encode(state(position: 5, ordinal: 1)))
        await stub.reply("GET", "/pile", status: 200, body: try APIJSONCoding.encode(pile(onLeg: 5)))
        await stub.reply("GET", "/pile", status: 200, body: try APIJSONCoding.encode(PilePayload.empty))
        let phone = SignedIn()
        let journey = try store(stub, for: phone)
        await journey.refresh()
        journey.openPile()
        phone.name = "friend"
        await journey.pickUpPile()
        #expect(await stub.requests("POST", "/pile/recover").isEmpty)
        #expect(journey.phase == .idle)
        #expect(journey.pile == nil)
    }
}
