import Foundation
import Hummingbird
import HummingbirdTesting
import IronroadCore
import Testing

@testable import IronroadServer

@Suite("Fight routes")
struct FightRouteTests {
    private static let readKey = "read-key-8f2b41c07e9d4a6583ba1e7c9d05f3a2"
    private static let writeKey = "write-key-4f9c61a3e28d47b6a05e2c7d91f84b30"
    private static let webhookSecret = "Bearer 6f2a9c31d84b47e5af0c8b1e5d3746a29e7c05b8"
    private static let instant = Date(timeIntervalSince1970: 1_788_270_000)

    private struct NoProcessor: WorkoutProcessor {
        func process(workoutID: String) async throws {}
    }

    private actor RecordingFightStore: FightStore {
        private(set) var opened: [(SpeciesID, UInt64, Date)] = []
        private(set) var submitted: [(Int64, [FightPlay], String)] = []
        var submission: FightSubmission = .rejected(.notFound)
        var openState: Bool?
        func setOpenState(_ value: Bool?) { openState = value }
        func hasOpenFight(for user: UserID) async throws -> Bool? { openState }

        func setSubmission(_ value: FightSubmission) { submission = value }

        func open(speciesID: SpeciesID, levelsBySkill: [Skill: Int], seed: UInt64,
                  at date: Date, for user: UserID) async throws -> FightTicket? {
            guard let species = SpeciesRegistry.species(speciesID) else { return nil }
            opened.append((speciesID, seed, date))
            let input = FightInput(
                character: CombatStatistics.project(levelsBySkill: levelsBySkill), weapon: nil,
                armourDefence: 0, prayersUnlocked: [], bag: [], speciesID: speciesID,
                seed: seed, rulesVersion: CombatRules.default.schemaVersion
            )
            return FightTicket(fightID: 7, input: input, species: species)
        }

        func submit(fightID: Int64, plays: [FightPlay], fingerprint: String,
                    at date: Date, for user: UserID) async throws -> FightSubmission {
            submitted.append((fightID, plays, fingerprint))
            return submission
        }

        var recordCounts = [
            SpeciesRecordCounts(speciesID: "anvil", fought: 2, killed: 1, killedYou: 1, dropsSeen: ["coins"])
        ]
        func setRecordCounts(_ value: [SpeciesRecordCounts]) { recordCounts = value }

        func records(for user: UserID) async throws -> [SpeciesRecordCounts] {
            recordCounts
        }
    }

    private func makeApplication(fights: (any FightStore)?) -> some ApplicationProtocol {
        let ingest = WebhookIngestService(
            authenticator: WebhookAuthenticator(expectedHeader: Self.webhookSecret),
            ledger: InMemoryIngestLedger(),
            processor: NoProcessor(),
            archive: InMemoryRawBodyArchive(),
            runner: ImmediateBackgroundRunner()
        )
        return Application(router: WebhookRouter.build(
            ingest: ingest,
            webhookPath: "/webhooks/hevy",
            xpStore: InMemorySkillXPStore(),
            readAPIKey: Self.readKey,
            appWriteAPIKey: Self.writeKey,
            fights: fights,
            seedGenerator: { 0xDEAD_BEEF },
            now: { Self.instant }
        ))
    }

    private static func decode<Value: Decodable>(_ buffer: ByteBuffer, as type: Value.Type) throws -> Value {
        try APIJSONCoding.decode(type, from: Data(buffer.readableBytesView))
    }

    @Test("Watch character read authenticates and never guesses HP during an unresolved fight")
    func watchCharacter() async throws {
        let store = RecordingFightStore()
        try await makeApplication(fights: store).test(.router) { client in
            try await client.execute(uri: "/watch/character", method: .get) { response in
                #expect(response.status == .unauthorized)
            }
            for state in [Optional(false), Optional(true), nil] {
                await store.setOpenState(state)
                try await client.execute(uri: "/watch/character", method: .get,
                    headers: [.authorization: Self.readKey]) { response in
                    #expect(response.status == .ok)
                    let value = try Self.decode(response.body, as: WatchCharacterPayload.self)
                    #expect(value.combatLevel == 1)
                    #expect(value.maximumHitPoints == CombatStatistics.project(levelsBySkill: [:]).hitPoints)
                    #expect(value.currentHitPoints == (state == false ? value.maximumHitPoints : nil))
                    #expect(value.sampledAt == Self.instant)
                }
            }
        }
    }

    @Test("Opening needs the write key, issues the seed and snapshots the inputs")
    func open() async throws {
        let store = RecordingFightStore()
        try await makeApplication(fights: store).test(.router) { client in
            try await client.execute(
                uri: "/fights", method: .post,
                headers: [.authorization: Self.readKey, .contentType: "application/json"],
                body: ByteBuffer(string: #"{"speciesID":"anvil"}"#)
            ) { response in
                #expect(response.status == .unauthorized)
            }
            try await client.execute(
                uri: "/fights", method: .post,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                body: ByteBuffer(string: #"{"speciesID":"anvil"}"#)
            ) { response in
                #expect(response.status == .created)
                let ticket = try Self.decode(response.body, as: FightTicketPayload.self)
                #expect(ticket.fightID == 7)
                #expect(ticket.seed == "00000000deadbeef")
                #expect(ticket.input.seed == 0xDEAD_BEEF)
                #expect(ticket.species.id == "anvil")
            }
            try await client.execute(
                uri: "/fights", method: .post,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                body: ByteBuffer(string: #"{"speciesID":"nobody"}"#)
            ) { response in
                #expect(response.status == .notFound)
            }
            try await client.execute(
                uri: "/fights", method: .post,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                body: ByteBuffer(string: #"{"speciesID":"anvil","extra":1}"#)
            ) { response in
                #expect(response.status == .badRequest)
            }
        }
        let opened = await store.opened
        #expect(opened.count == 1)
        #expect(opened.first?.1 == 0xDEAD_BEEF)
        #expect(opened.first?.2 == Self.instant)
    }

    @Test("Submitting maps every store answer to a status",
          arguments: [
            (FightSubmission.rejected(.notFound), HTTPResponse.Status.notFound),
            (.rejected(.alreadySubmitted), .conflict),
            (.rejected(.invalidPlays), .badRequest),
            (.rejected(.replayMismatch), .unprocessableContent),
            (.rejected(.staleRules), .gone)
          ])
    func submitRejections(submission: FightSubmission, status: HTTPResponse.Status) async throws {
        let store = RecordingFightStore()
        await store.setSubmission(submission)
        try await makeApplication(fights: store).test(.router) { client in
            try await client.execute(
                uri: "/fights/7/plays", method: .post,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                body: ByteBuffer(string: #"{"plays":[{"play":{"_0":{"attack":{"_0":0}}}}],"fingerprint":"0123456789abcdef"}"#)
            ) { response in
                #expect(response.status == status)
            }
        }
    }

    @Test("An accepted submission returns the result")
    func submitAccepted() async throws {
        let store = RecordingFightStore()
        let result = FightResultPayload(
            fightID: 7, outcome: .fled, turns: 3, fingerprint: "0123456789abcdef",
            kept: [], dropped: [], bag: .empty
        )
        await store.setSubmission(.accepted(result))
        try await makeApplication(fights: store).test(.router) { client in
            try await client.execute(
                uri: "/fights/7/plays", method: .post,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                body: ByteBuffer(string: #"{"plays":[{"endTurn":{}},{"run":{}}],"fingerprint":"0123456789abcdef"}"#)
            ) { response in
                #expect(response.status == .ok)
                let decoded = try Self.decode(response.body, as: FightResultPayload.self)
                #expect(decoded == result)
            }
            try await client.execute(
                uri: "/fights/not-a-number/plays", method: .post,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                body: ByteBuffer(string: #"{"plays":[],"fingerprint":"0"}"#)
            ) { response in
                #expect(response.status == .notFound)
            }
            try await client.execute(
                uri: "/fights/7/plays", method: .post,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                body: ByteBuffer(string: #"{"plays":[{"play":{"_0":{"attack":{"_0":0}}}},{"play":{"_0":{"attack":{"_0":1}}}}],"fingerprint":"0123456789abcdef"}"#)
            ) { response in
                #expect(response.status == .ok)
            }
            try await client.execute(
                uri: "/fights/7/plays", method: .post,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                body: ByteBuffer(string: #"{"plays":["#)
            ) { response in
                #expect(response.status == .badRequest)
            }
        }
        let submitted = await store.submitted
        #expect(submitted.first?.0 == 7)
        #expect(submitted.first?.1 == [.endTurn, .run])
        #expect(submitted.last?.1 == [.play(.attack(0)), .play(.attack(1))])
    }

    @Test("Records need only the read key and come back as the compendium")
    func records() async throws {
        try await makeApplication(fights: RecordingFightStore()).test(.router) { client in
            try await client.execute(uri: "/fights/records", method: .get,
                                     headers: [.authorization: Self.readKey]) { response in
                #expect(response.status == .ok)
                let compendium = try Self.decode(response.body, as: CompendiumPayload.self)
                #expect(compendium.encounteredCount == 1)
                #expect(compendium.records.first { $0.speciesID == "anvil" }?.revealState == .killed)
            }
        }
    }

    @Test("Records carry the engine's Max Hit for the creature, and for each move only once it is learned")
    func recordsCarryMaxHit() async throws {
        let anvil = try #require(SpeciesRegistry.species("anvil"))
        let store = RecordingFightStore()
        try await makeApplication(fights: store).test(.router) { client in
            try await client.execute(uri: "/fights/records", method: .get,
                                     headers: [.authorization: Self.readKey]) { response in
                #expect(response.status == .ok)
                let compendium = try Self.decode(response.body, as: CompendiumPayload.self)
                let card = try #require(compendium.records.first { $0.speciesID == "anvil" }?.card)
                #expect(card.ceiling == MaxHit.ceiling(of: anvil))
                #expect(card.moves.allSatisfy { $0.ceiling == nil })
            }
            await store.setRecordCounts([SpeciesRecordCounts(
                speciesID: "anvil", fought: 9, killed: CombatRules.default.killedRepeatedlyThreshold,
                killedYou: 0, dropsSeen: []
            )])
            try await client.execute(uri: "/fights/records", method: .get,
                                     headers: [.authorization: Self.readKey]) { response in
                #expect(response.status == .ok)
                let compendium = try Self.decode(response.body, as: CompendiumPayload.self)
                let card = try #require(compendium.records.first { $0.speciesID == "anvil" }?.card)
                #expect(card.moves.map(\.ceiling) == anvil.moves.map { MaxHit.ceiling(of: $0, species: anvil) })
            }
        }
    }

    @Test("Without a fight store every fight route is unavailable")
    func unavailable() async throws {
        try await makeApplication(fights: nil).test(.router) { client in
            try await client.execute(uri: "/fights", method: .post,
                                     headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                                     body: ByteBuffer(string: #"{"speciesID":"anvil"}"#)) { response in
                #expect(response.status == .serviceUnavailable)
            }
            try await client.execute(uri: "/fights/records", method: .get,
                                     headers: [.authorization: Self.readKey]) { response in
                #expect(response.status == .serviceUnavailable)
            }
        }
    }
}
