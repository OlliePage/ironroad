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
    private func coordinator(_ stub: FightServerStub, finished: FinishedFightFile? = nil) -> PhoneFightCoordinator {
        PhoneFightCoordinator(makeClient: {
            SkillsAPIClient(baseURL: URL(string: "https://example.invalid")!, readKey: "read",
                            appWriteKey: "write", transport: { try await stub.send($0) })
        }, finished: finished)
    }

    private func newFile() throws -> FinishedFightFile {
        FinishedFightFile(defaults: try #require(UserDefaults(suiteName: "fight-\(UUID().uuidString)")), scope: { "one" })
    }

    private func wait(_ what: String, until isTrue: () async throws -> Bool) async throws {
        for _ in 0 ..< 1_000 {
            if try await isTrue() { return }
            try await Task.sleep(for: .milliseconds(2))
        }
        Issue.record("never happened: \(what)")
    }

    /// The lists of plays sent to be kept, in the order they went.
    private func sent(_ stub: FightServerStub) async throws -> [[FightPlay]] {
        try await stub.requests("PUT", "/fights/11/turns").map {
            try APIJSONCoding.decode(FightTurnsPayload.self, from: try #require($0.httpBody)).plays
        }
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

    @Test("A former self's card hides nothing, says whose it is, and does not ask for the bestiary")
    func formerSelfCard() async throws {
        let stub = FightServerStub()
        let former = FormerSelf(
            character: CombatStatistics.project(levelsBySkill: [:], weapon: nil), weapon: nil, armourDefence: 0,
            totalLevel: 512, totalLevelNow: 553
        )
        let preview = FightPreviewPayload(
            species: former.species(rules: .default),
            character: CombatStatistics.project(levelsBySkill: [:], weapon: nil), weapon: nil,
            rulesVersion: CombatRules.default.schemaVersion, formerSelf: former
        )
        await stub.reply("GET", "/fights/preview/former_self", status: 200, body: try APIJSONCoding.encode(preview))
        let fight = coordinator(stub)

        await fight.beginEncounter(speciesID: "former_self", leg: 10)
        #expect(fight.phase == .encounter(.preview(preview), .killedRepeatedly))
        #expect(FightEncounter.preview(preview).formerSelf == former)
        #expect(await stub.requests("GET", "/fights/records").isEmpty)
    }

    @Test("Fight on a fresh card issues the seed and starts from the issued ticket")
    func fightIssuesTheSeed() async throws {
        let stub = FightServerStub()
        let ticket = FightFixtures.ticket(fightID: 7, species: "moor_bandit", seed: 42)
        await stub.reply("GET", "/fights/preview/moor_bandit", status: 200,
                         body: try APIJSONCoding.encode(FightFixtures.preview(species: "moor_bandit")))
        await stub.reply("POST", "/fights", status: 201, body: try APIJSONCoding.encode(ticket))
        let fight = coordinator(stub)

        await fight.beginEncounter(speciesID: "moor_bandit", leg: 7)
        #expect(await stub.requests("POST", "/fights").isEmpty, "no seed before Fight")
        await fight.fight()
        #expect(fight.phase == .fighting(try FightSession(ticket: ticket, revealState: .undiscovered)))
        let posts = await stub.requests("POST", "/fights")
        #expect(posts.count == 1)
        let body = try #require(posts.first?.httpBody)
        #expect(try APIJSONCoding.decode(FightOpenRequest.self, from: body) == FightOpenRequest(speciesID: "moor_bandit", leg: 7))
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

    @Test("A fight that was over when the app closed is sent at the next den, and not fought again", arguments: [
        (503, true), (422, false),
    ])
    func finishedAndNotSent(status: Int, isKept: Bool) async throws {
        let stub = FightServerStub(), open = FightFixtures.ticket(fightID: 11, species: "reeve", seed: 99)
        let file = FinishedFightFile(defaults: try #require(UserDefaults(suiteName: "fight-\(UUID().uuidString)")), scope: { "one" })
        await stub.reply("GET", "/fights/open", status: 200, body: try APIJSONCoding.encode(open))
        await stub.reply("POST", "/fights/11/plays", status: status)
        var fight = coordinator(stub, finished: file)
        await fight.beginEncounter(speciesID: "reeve")
        await fight.fight()
        // Doing nothing at all is soon the end of it.
        while case .fighting(let now) = fight.phase, !now.isOver { fight.endTurn() }
        for _ in 0 ..< 1_000 {
            if case .submitFailed = fight.phase { break }
            try await Task.sleep(for: .milliseconds(2))
        }
        guard case .submitFailed(let over, _) = fight.phase else { Issue.record("\(fight.phase)"); return }
        #expect((file.load()?.fightID == 11) == isKept)

        // The app is opened again, and the server is there.
        let result = FightResultPayload(fightID: 11, outcome: .knockedOut, turns: over.turn, fingerprint: "a", kept: [], dropped: [],
                                        bag: .init(stacks: [], worn: [], coins: 0))
        let next = FightServerStub()
        await next.reply("GET", "/fights/open", status: 200, body: try APIJSONCoding.encode(open))
        await next.reply("POST", "/fights/11/plays", status: 200, body: try APIJSONCoding.encode(result))
        fight = coordinator(next, finished: file)
        await fight.beginEncounter(speciesID: "moor_bandit")
        #expect(fight.phase == (isKept ? .ended(over, result) : .encounter(.resuming(open), .undiscovered)))
        #expect(file.load() == nil)
        let first = await stub.requests("POST", "/fights/11/plays").map(\.httpBody)
        #expect(await next.requests("POST", "/fights/11/plays").map(\.httpBody) == (isKept ? first : []))
    }

    @Test("A fight left open is brought up by the road, cannot be walked away from, and goes on at the turn it was left")
    func anOpenFightGoesOnWhereItWasLeft() async throws {
        let stub = FightServerStub()
        let open = FightFixtures.ticket(fightID: 11, species: "moor_bandit", seed: 99, armour: FightFixtures.armour)
        let file = FinishedFightFile(defaults: try #require(UserDefaults(suiteName: "fight-\(UUID().uuidString)")), scope: { "one" })
        await stub.reply("GET", "/fights/open", status: 200, body: try APIJSONCoding.encode(open))
        let road = JourneyOpenFightPayload(speciesID: "moor_bandit", leg: 7)
        var fight = coordinator(stub, finished: file)
        await fight.resume(road)
        #expect(fight.phase == .encounter(.resuming(open), .undiscovered))
        fight.cancelEncounter()
        #expect(fight.phase == .encounter(.resuming(open), .undiscovered), "it ends by a win, a loss or a Flee")
        await fight.fight()
        fight.play(.block)
        fight.endTurn()
        guard case .fighting(let left) = fight.phase, !left.state.isOver else { Issue.record("\(fight.phase)"); return }
        #expect(left.state.plays == FightFixtures.turn)

        // The app is closed and opened again.
        fight = coordinator(stub, finished: file)
        await fight.resume(road)
        await fight.fight()
        #expect(fight.phase == .fighting(left), "closing the app gives back no turn")

        fight.leave()
        #expect(fight.phase == .idle, "somebody else has signed in")
    }

    @Test("A fight begun on another device goes on at the play the server holds, not from its start")
    func anotherDevicesFight() async throws {
        let stub = FightServerStub()
        let open = FightFixtures.ticket(fightID: 11, species: "moor_bandit", seed: 99, armour: FightFixtures.armour)
            .holding(FightFixtures.turn)
        await stub.reply("GET", "/fights/open", status: 200, body: try APIJSONCoding.encode(open))
        // This phone was at the start of it, or had played it otherwise.
        for here in [[], [.run, .endTurn]] as [[FightPlay]] {
            let file = try newFile()
            file.save(FinishedFight(fightID: 11, plays: here))
            let fight = coordinator(stub, finished: file)
            await fight.beginEncounter(speciesID: "reeve")
            await fight.fight()
            #expect(fight.phase == .fighting(try FightSession(ticket: open, revealState: .undiscovered, replaying: FightFixtures.turn)))
        }
        #expect(try await sent(stub).isEmpty, "the server has every play that counts")
    }

    @Test("Each play is sent as it is made; one made with no signal waits and goes with the next")
    func playsAreSentAsTheyAreMade() async throws {
        let stub = FightServerStub(), open = FightFixtures.ticket(fightID: 11, species: "moor_bandit", seed: 99)
        await stub.reply("GET", "/fights/open", status: 200, body: try APIJSONCoding.encode(open))
        await stub.reply("PUT", "/fights/11/turns", status: 503)
        await stub.reply("PUT", "/fights/11/turns", status: 200, body: try APIJSONCoding.encode(
            FightTurnsPayload(plays: [.play(.attack(0)), .play(.attack(0))])))
        let fight = coordinator(stub, finished: try newFile())
        await fight.beginEncounter(speciesID: "moor_bandit")
        await fight.fight()
        fight.play(.attack(0))
        try await wait("the first play is sent") { try await sent(stub).count == 1 }
        // The answer to the first has to be heard before the next is sent.
        try await Task.sleep(for: .milliseconds(50))
        guard case .fighting = fight.phase else { Issue.record("no signal stops no fight: \(fight.phase)"); return }
        fight.play(.attack(0))
        try await wait("the second goes with the first") { try await sent(stub).count == 2 }
        #expect(try await sent(stub) == [[.play(.attack(0))], [.play(.attack(0)), .play(.attack(0))]])
    }

    @Test("Where the server holds other plays, this phone's are given up and the fight says so")
    func theServersPlaysWin() async throws {
        let stub = FightServerStub()
        let open = FightFixtures.ticket(fightID: 11, species: "moor_bandit", seed: 99, armour: FightFixtures.armour)
        await stub.reply("GET", "/fights/open", status: 200, body: try APIJSONCoding.encode(open))
        await stub.reply("GET", "/fights/open", status: 200, body: try APIJSONCoding.encode(open.holding(FightFixtures.turn)))
        await stub.reply("PUT", "/fights/11/turns", status: 200,
                         body: try APIJSONCoding.encode(FightTurnsPayload(plays: FightFixtures.turn)))
        let file = try newFile(), fight = coordinator(stub, finished: file)
        await fight.beginEncounter(speciesID: "moor_bandit")
        await fight.fight()
        fight.play(.attack(0))
        try await wait("it is given up") { fight.phase == .failed(FightCopy.playsNotKept) }
        #expect(file.load() == nil)

        fight.cancelEncounter()
        await fight.beginEncounter(speciesID: "moor_bandit")
        await fight.fight()
        #expect(fight.phase == .fighting(try FightSession(ticket: open, revealState: .undiscovered, replaying: FightFixtures.turn)))
    }

    @Test("A fight lost by leaving it open has its ending, as far as it had got")
    func lostByLeavingItOpen() async throws {
        let ticket = FightFixtures.ticket(fightID: 11, species: "moor_bandit", seed: 99, armour: FightFixtures.armour)
            .holding(FightFixtures.turn)
        let result = FightResultPayload(fightID: 11, outcome: .knockedOut, turns: 2, fingerprint: "a", kept: [], dropped: [],
                                        bag: .init(stacks: [], worn: [], coins: 0), leftOpen: true)
        let fight = coordinator(FightServerStub())
        #expect(fight.show(JourneyLostFightPayload(ticket: ticket, result: result)))
        #expect(fight.phase.isKnockOut && fight.session?.state.plays == FightFixtures.turn)
        #expect(!fight.show(JourneyLostFightPayload(ticket: ticket, result: result)), "one ending at a time")
        fight.dismissEnding()
        #expect(fight.phase == .idle)
    }

    @Test("A fight the road thought open and that has ended leaves nothing on the screen")
    func endedMeanwhile() async throws {
        let stub = FightServerStub()
        await stub.reply("GET", "/fights/open", status: 404)
        let fight = coordinator(stub)
        await fight.resume(JourneyOpenFightPayload(speciesID: "reeve", leg: 7))
        #expect(fight.phase == .idle)
    }

    @Test("A 404 at Fight says that nothing waits there any more")
    func whatHasGoneSaysSo() async throws {
        let stub = FightServerStub()
        await stub.reply("GET", "/fights/preview/moor_bandit", status: 200,
                         body: try APIJSONCoding.encode(FightFixtures.preview(species: "moor_bandit")))
        let fight = coordinator(stub)
        await fight.beginEncounter(speciesID: "moor_bandit", leg: 7)
        await fight.fight()
        #expect(fight.phase == .failed("It is not on the road any more."))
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
