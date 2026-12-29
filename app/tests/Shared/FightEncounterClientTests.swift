import Foundation
import IronroadCore
import Testing
@testable import Ironroad

/// The phone's side of open encounters (decision 10): `POST /fights` names
/// the capability and reads 409 as "one is open", `GET /fights/open` reads 404
/// as "nothing open", and the preview carries no seed.
@Suite("Fight encounter client")
struct FightEncounterClientTests {
    private static let base = URL(string: "https://example.invalid/api")!

    private func makeClient(_ stub: FightServerStub) -> SkillsAPIClient {
        SkillsAPIClient(baseURL: Self.base, readKey: "synthetic-read", appWriteKey: "synthetic-write",
                        transport: { try await stub.send($0) })
    }

    /// The rules the server opens for what this request says it can play.
    private func rulesOpened(for request: URLRequest) throws -> CombatRules? {
        let newest = try #require(request.value(forHTTPHeaderField: "X-Ironroad-Fight-Rules"))
        return CombatRules.forClient(maximumVersion: Int(newest))
    }

    @Test("Opening sends the capability header and reads 409 as an open encounter")
    func openFightNamesTheCapability() async throws {
        let stub = FightServerStub()
        let ticket = FightFixtures.ticket()
        await stub.reply("POST", "/api/fights", status: 201, body: try APIJSONCoding.encode(ticket))
        await stub.reply("POST", "/api/fights", status: 409)
        let client = makeClient(stub)

        #expect(try await client.openFight(speciesID: "moor_bandit") == .opened(ticket))
        #expect(try await client.openFight(speciesID: "reeve") == .encounterOpen)

        let posts = await stub.requests("POST", "/api/fights")
        #expect(posts.count == 2)
        for request in posts {
            #expect(request.value(forHTTPHeaderField: "X-Ironroad-Encounters") == "1")
            #expect(try rulesOpened(for: request) == .default)
            #expect(request.value(forHTTPHeaderField: "Authorization") == "synthetic-write")
        }
        let body = try #require(posts.first?.httpBody)
        #expect(try APIJSONCoding.decode(FightOpenRequest.self, from: body) == FightOpenRequest(speciesID: "moor_bandit"))
    }

    @Test("A 410 when opening is a boss already beaten, not a fight that cannot be finished")
    func openFightReadsABeatenBoss() async throws {
        let stub = FightServerStub()
        await stub.reply("POST", "/api/fights", status: 410)
        #expect(try await makeClient(stub).openFight(speciesID: "anvil") == .bossDefeated)
    }

    @Test("A 404 when opening is a creature that is not there to fight")
    func openFightReadsWhatWasNotMet() async throws {
        let stub = FightServerStub()
        await stub.reply("POST", "/api/fights", status: 404)
        #expect(try await makeClient(stub).openFight(speciesID: "reeve", leg: 7) == .notMet)
    }

    @Test("The open encounter is read with the write key; 404 is nothing open; other failures still throw")
    func openEncounterReadsNotFoundAsNothing() async throws {
        let stub = FightServerStub()
        let ticket = FightFixtures.ticket(fightID: 11, species: "reeve", seed: 99)
        await stub.reply("GET", "/api/fights/open", status: 200, body: try APIJSONCoding.encode(ticket))
        await stub.reply("GET", "/api/fights/open", status: 404)
        await stub.reply("GET", "/api/fights/open", status: 503)
        let client = makeClient(stub)

        #expect(try await client.openEncounter() == ticket)
        #expect(try await client.openEncounter() == nil)
        await #expect(throws: SkillsAPIError.server(status: 503)) {
            try await client.openEncounter()
        }
        let reads = await stub.requests("GET", "/api/fights/open")
        #expect(reads.allSatisfy { $0.value(forHTTPHeaderField: "Authorization") == "synthetic-write" })
        #expect(reads.allSatisfy { $0.httpBody == nil })
        #expect(reads.allSatisfy {
            $0.value(forHTTPHeaderField: "X-Ironroad-Fight-Rules") == String(CombatRules.default.schemaVersion)
        }, "a phone that names no rules is handed no fight past v5")
    }

    @Test("A 400 is an open fight this build is too old to play, not a refused Energy claim")
    func openEncounterNeedsANewerApp() async throws {
        let stub = FightServerStub()
        await stub.reply("GET", "/api/fights/open", status: 400)
        let client = makeClient(stub)
        await #expect(throws: FightNeedsNewerApp()) {
            try await client.openEncounter()
        }
    }

    @Test("A 400 to a finished fight says it was not recorded, not that an Energy claim was refused")
    func submittedFightTheServerCannotRead() async throws {
        let stub = FightServerStub()
        await stub.reply("POST", "/api/fights/7/plays", status: 400)
        let client = makeClient(stub)
        await #expect(throws: FightNotRecorded()) {
            try await client.submitFight(fightID: 7, plays: [.run], fingerprint: "synthetic")
        }
        #expect(FightNotRecorded().localizedDescription == FightCopy.notRecorded)
    }

    @Test("The plays of an open fight go up whole; an answer that differs, or a 400, says that they were not kept")
    func playsAreKept() async throws {
        let stub = FightServerStub(), client = makeClient(stub), path = "/api/fights/7/turns"
        try await client.keepFightPlays(fightID: 7, plays: [.endTurn, .run])
        let sent = try #require(await stub.requests("PUT", path).first)
        #expect(sent.value(forHTTPHeaderField: "Authorization") == "synthetic-write")
        #expect(try APIJSONCoding.decode(FightTurnsPayload.self, from: try #require(sent.httpBody)).plays == [.endTurn, .run])

        await stub.reply("PUT", path, status: 200, body: try APIJSONCoding.encode(FightTurnsPayload(plays: [.run])))
        await stub.reply("PUT", path, status: 400)
        for _ in 1...2 {
            await #expect(throws: FightPlaysNotKept()) { try await client.keepFightPlays(fightID: 7, plays: [.endTurn]) }
        }
        await stub.reply("PUT", path, status: 409)
        await #expect(throws: FightPlaysNotKept()) { try await client.keepFightPlays(fightID: 7, plays: [.endTurn]) }
        await #expect(throws: SkillsAPIError.conflict) { try await client.keepFightPlays(fightID: 7, plays: [.endTurn]) }
    }

    @Test("The preview is a read-key GET for one species")
    func previewIsARead() async throws {
        let stub = FightServerStub()
        let preview = FightFixtures.preview(species: "moor_bandit")
        await stub.reply("GET", "/api/fights/preview/moor_bandit", status: 200, body: try APIJSONCoding.encode(preview))

        #expect(try await makeClient(stub).fightPreview(speciesID: "moor_bandit") == preview)
        let request = try #require(await stub.requests("GET", "/api/fights/preview/moor_bandit").first)
        #expect(request.value(forHTTPHeaderField: "Authorization") == "synthetic-read")
        #expect(try rulesOpened(for: request) == .default)
    }
}

/// A fake server keyed by method and path. Each route answers its queued
/// replies in order and repeats the last; an unstubbed route is a 404, except
/// that an open fight's plays are kept: the answer is the list that was sent.
actor FightServerStub {
    private struct Reply { let status: Int; let body: Data }
    private var replies: [String: [Reply]] = [:]
    private var log: [URLRequest] = []

    func reply(_ method: String, _ path: String, status: Int, body: Data = Data()) {
        replies["\(method) \(path)", default: []].append(Reply(status: status, body: body))
    }

    func requests(_ method: String, _ path: String) -> [URLRequest] {
        log.filter { ($0.httpMethod ?? "GET") == method && $0.url?.path == path }
    }

    var allRequests: [URLRequest] { log }

    func send(_ request: URLRequest) throws -> (Data, URLResponse) {
        log.append(request)
        let key = "\(request.httpMethod ?? "GET") \(request.url?.path ?? "")"
        var queue = replies[key] ?? []
        let isTurns = request.httpMethod == "PUT" && request.url?.lastPathComponent == "turns"
        let unstubbed = isTurns ? Reply(status: 200, body: request.httpBody ?? Data()) : Reply(status: 404, body: Data())
        let reply = queue.isEmpty ? unstubbed : queue[0]
        if queue.count > 1 { queue.removeFirst() }
        replies[key] = queue
        let response = try #require(HTTPURLResponse(url: request.url!, statusCode: reply.status,
            httpVersion: "HTTP/2", headerFields: ["Content-Type": "application/json"]))
        return (reply.body, response)
    }
}

enum FightFixtures {
    /// A turn the traveller outlasts, with `armour` on. A creature opens with a
    /// blow that ends the fight for a traveller at level 1 who wears nothing.
    static let turn: [FightPlay] = [.play(.block), .endTurn]
    static let armour = 40

    static func ticket(
        fightID: Int64 = 7, species: SpeciesID = "moor_bandit", seed: UInt64 = 42, armour: Int = 0
    ) -> FightTicketPayload {
        let input = FightInput(
            character: CombatStatistics.project(levelsBySkill: [:], weapon: nil), weapon: nil, armourDefence: armour,
            prayersUnlocked: [], bag: [], speciesID: species, seed: seed,
            rulesVersion: CombatRules.default.schemaVersion
        )
        return FightTicketPayload(fightID: fightID, seed: SeedHex.encode(seed), input: input,
                                  species: SpeciesRegistry.species(species)!)
    }

    static func preview(species: SpeciesID) -> FightPreviewPayload {
        FightPreviewPayload(species: SpeciesRegistry.species(species)!,
                            character: CombatStatistics.project(levelsBySkill: [:], weapon: nil), weapon: nil,
                            rulesVersion: CombatRules.default.schemaVersion)
    }
}
