import Foundation
import IronroadCore
import Testing
@testable import Ironroad

/// Decision 10 on the phone: the card before Fight is a seedless preview, so
/// walking on opens nothing; Fight issues the seed; and an encounter already
/// open comes back, with its own seed and board, whichever den is tapped.
@MainActor
@Suite("Phone fight coordinator")
struct PhoneFightCoordinatorTests {
    private func coordinator(_ stub: FightServerStub) -> PhoneFightCoordinator {
        PhoneFightCoordinator(makeClient: {
            SkillsAPIClient(baseURL: URL(string: "https://example.invalid")!, readKey: "read",
                            appWriteKey: "write", transport: { try await stub.send($0) })
        })
    }

    @Test("Walking on from a fresh card opens nothing on the server")
    func walkOnWritesNothing() async throws {
        let stub = FightServerStub()
        let preview = FightFixtures.preview(species: "moor_bandit")
        await stub.reply("GET", "/fights/preview/moor_bandit", status: 200, body: try APIJSONCoding.encode(preview))
        let fight = coordinator(stub)

        await fight.beginEncounter(speciesID: "moor_bandit")
        #expect(fight.phase == .encounter(.preview(preview), .undiscovered))
        fight.cancelEncounter()
        #expect(fight.phase == .idle)
        #expect(await stub.allRequests.allSatisfy { ($0.httpMethod ?? "GET") == "GET" },
                "a preview and a walk on write nothing")
    }

    @Test("Fight on a fresh card issues the seed and starts from the issued ticket")
    func fightIssuesTheSeed() async throws {
        let stub = FightServerStub()
        let ticket = FightFixtures.ticket(fightID: 7, species: "moor_bandit", seed: 42)
        await stub.reply("GET", "/fights/preview/moor_bandit", status: 200,
                         body: try APIJSONCoding.encode(FightFixtures.preview(species: "moor_bandit")))
        await stub.reply("POST", "/fights", status: 201, body: try APIJSONCoding.encode(ticket))
        let fight = coordinator(stub)

        await fight.beginEncounter(speciesID: "moor_bandit")
        #expect(await stub.requests("POST", "/fights").isEmpty, "no seed before Fight")
        await fight.fight()
        #expect(fight.phase == .fighting(try FightSession(ticket: ticket, revealState: .undiscovered)))
        #expect(await stub.requests("POST", "/fights").count == 1)
    }

    @Test("An open encounter comes back on any den and resumes its own seed without a new one")
    func openEncounterResumes() async throws {
        let stub = FightServerStub()
        let open = FightFixtures.ticket(fightID: 11, species: "reeve", seed: 99)
        await stub.reply("GET", "/fights/open", status: 200, body: try APIJSONCoding.encode(open))
        let fight = coordinator(stub)

        await fight.beginEncounter(speciesID: "moor_bandit")
        #expect(fight.phase == .encounter(.resuming(open), .undiscovered))
        #expect(await stub.requests("GET", "/fights/preview/moor_bandit").isEmpty,
                "the tapped den is not previewed while another encounter is open")
        await fight.fight()
        #expect(fight.phase == .fighting(try FightSession(ticket: open, revealState: .undiscovered)))
        #expect(await stub.requests("POST", "/fights").isEmpty, "resuming issues no seed")
    }

    @Test("Later leaves the open encounter to come back on the next den")
    func laterKeepsItOpen() async throws {
        let stub = FightServerStub()
        let open = FightFixtures.ticket(fightID: 11, species: "reeve", seed: 99)
        await stub.reply("GET", "/fights/open", status: 200, body: try APIJSONCoding.encode(open))
        let fight = coordinator(stub)

        await fight.beginEncounter(speciesID: "moor_bandit")
        fight.cancelEncounter()
        #expect(fight.phase == .idle)
        await fight.beginEncounter(speciesID: "anvil")
        #expect(fight.phase == .encounter(.resuming(open), .undiscovered))
    }

    @Test("A 409 at Fight shows the encounter that is open instead")
    func conflictAtFightShowsTheOpenEncounter() async throws {
        let stub = FightServerStub()
        let open = FightFixtures.ticket(fightID: 11, species: "reeve", seed: 99)
        await stub.reply("GET", "/fights/open", status: 404)
        await stub.reply("GET", "/fights/open", status: 200, body: try APIJSONCoding.encode(open))
        await stub.reply("GET", "/fights/preview/moor_bandit", status: 200,
                         body: try APIJSONCoding.encode(FightFixtures.preview(species: "moor_bandit")))
        await stub.reply("POST", "/fights", status: 409)
        let fight = coordinator(stub)

        await fight.beginEncounter(speciesID: "moor_bandit")
        await fight.fight()
        #expect(fight.phase == .encounter(.resuming(open), .undiscovered))
    }

    @Test("The page that says what was lost waits until the traveller has been seen to fall")
    func theEndingIsSeenFirst() async throws {
        let fight = PhoneFightCoordinator.demo(species: "anvil")
        #expect(fight.shownPhase == fight.phase)
        for _ in 0..<60 where fight.session?.isOver == false { fight.endTurn() }
        let session = try #require(fight.session)
        #expect(session.outcome == .knockedOut)
        #expect(fight.isPlayingOut && fight.isInFight)
        #expect(fight.shownPhase == .fighting(session))
        // It is recorded meanwhile, and shown once they have fallen.
        for _ in 0..<200 where fight.isPlayingOut { try await Task.sleep(for: .milliseconds(50)) }
        #expect(fight.phase == .ended(session, nil))
        #expect(fight.shownPhase == fight.phase)
    }

    @Test("A 410 at Fight says the boss is beaten, and closes like any other failure")
    func aBeatenBossSaysSo() async throws {
        let stub = FightServerStub()
        await stub.reply("GET", "/fights/open", status: 404)
        await stub.reply("GET", "/fights/preview/anvil", status: 200,
                         body: try APIJSONCoding.encode(FightFixtures.preview(species: "anvil")))
        await stub.reply("POST", "/fights", status: 410)
        let fight = coordinator(stub)

        await fight.beginEncounter(speciesID: "anvil")
        await fight.fight()
        #expect(fight.phase == .failed("You have already beaten this boss."))
        fight.cancelEncounter()
        #expect(fight.phase == .idle)
    }

    @Test("An open fight this build is too old to play says to update the app, and closes like any other failure")
    func anOpenFightFromANewerAppSaysSo() async throws {
        let stub = FightServerStub()
        await stub.reply("GET", "/fights/open", status: 400)
        let fight = coordinator(stub)

        await fight.beginEncounter(speciesID: "moor_bandit")
        #expect(fight.phase == .failed(
            "Your open fight was started in a newer version of Ironroad. Update the app to finish it."
        ))
        fight.cancelEncounter()
        #expect(fight.phase == .idle)
    }
}
