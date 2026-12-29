import Foundation
import Hummingbird
import HummingbirdTesting
import IronroadCore
import IronroadPersistence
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
        private(set) var openedRules: [Int] = []
        private(set) var previewedRules: [Int] = []
        private(set) var openedBodyMass: [Double?] = []
        private(set) var previewedBodyMass: [Double?] = []
        private(set) var submitted: [(Int64, [FightPlay], String)] = []
        var submission: FightSubmission = .rejected(.notFound)
        var openState: Bool?
        var openedLegs: [Int?] = []
        /// When set, every open is refused as this encounter still being open.
        var stillOpen: FightTicket?
        /// When set, every open is refused as a boss this player has beaten.
        var bossBeaten = false
        func setBossBeaten(_ value: Bool) { bossBeaten = value }
        /// When set, every open throws as a snapshot the engine would refuse.
        var unplayable = false
        func setUnplayable(_ value: Bool) { unplayable = value }
        func setOpenState(_ value: Bool?) { openState = value }
        func hasOpenFight(for user: UserID) async throws -> Bool? { openState }
        func setStillOpen(_ ticket: FightTicket?) { stillOpen = ticket }

        func setSubmission(_ value: FightSubmission) { submission = value }

        static func ticket(fightID: Int64 = 7, species speciesID: SpeciesID = "anvil", seed: UInt64 = 0xDEAD_BEEF,
                           levelsBySkill: [Skill: Int] = [:], rules: CombatRules = .default) -> FightTicket {
            let input = FightInput(
                character: CombatStatistics.project(levelsBySkill: levelsBySkill, weapon: nil, rules: rules), weapon: nil,
                armourDefence: 0, prayersUnlocked: [], bag: [], speciesID: speciesID,
                seed: seed, rulesVersion: rules.schemaVersion
            )
            return FightTicket(fightID: fightID, input: input, species: SpeciesRegistry.species(speciesID)!)
        }

        func open(speciesID: SpeciesID, onLeg leg: Int?, levelsBySkill: [Skill: Int], bodyMassKilograms: Double?, rules: CombatRules, seed: UInt64,
                  at date: Date, for user: UserID) async throws -> FightOpening {
            guard SpeciesRegistry.species(speciesID) != nil else { return .unknownSpecies }
            if let stillOpen { return .encounterOpen(stillOpen) }
            if bossBeaten { return .bossDefeated }
            if unplayable { throw FightOpenError.unplayable(.missingMaxHitByAttack) }
            opened.append((speciesID, seed, date))
            openedLegs.append(leg)
            openedBodyMass.append(bodyMassKilograms)
            openedRules.append(rules.schemaVersion)
            return .opened(Self.ticket(species: speciesID, seed: seed, levelsBySkill: levelsBySkill, rules: rules))
        }

        func openEncounter(for user: UserID) async throws -> FightTicket? { stillOpen }

        func preview(speciesID: SpeciesID, levelsBySkill: [Skill: Int], bodyMassKilograms: Double?, rules: CombatRules,
                     for user: UserID) async throws -> FightPreviewPayload? {
            guard let species = SpeciesRegistry.species(speciesID) else { return nil }
            previewedRules.append(rules.schemaVersion)
            previewedBodyMass.append(bodyMassKilograms)
            return FightPreviewPayload(species: species,
                                       character: CombatStatistics.project(levelsBySkill: levelsBySkill, weapon: nil, rules: rules),
                                       weapon: nil, rulesVersion: rules.schemaVersion)
        }

        private(set) var sentToKeep: [(Int64, [FightPlay])] = []
        var keeping: FightKeeping = .rejected(.notFound)
        func setKeeping(_ value: FightKeeping) { keeping = value }
        func keepPlays(fightID: Int64, plays: [FightPlay], at date: Date, for user: UserID) async throws -> FightKeeping {
            sentToKeep.append((fightID, plays))
            return keeping
        }

        /// When each request asked whether a fight had been left open too long.
        private(set) var clockReads: [Date] = []
        func loseFightLeftOpen(at date: Date, for user: UserID) async throws { clockReads.append(date) }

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

        static let formerSelf = FormerSelfRecordPayload(
            ending: .lost, totalLevel: 553, totalLevelNow: 512, date: Date(timeIntervalSince1970: 1_809_172_800))

        func formerSelves(for user: UserID) async throws -> [FormerSelfRecordPayload] { [Self.formerSelf] }
    }

    /// Every player weighs `kilograms`, as the seven-day average reports it.
    private struct FixedBodyMass: BodyMassStore {
        let kilograms: Double
        func state(at date: Date, for user: UserID) -> BodyMassStatePayload {
            .init(asOf: date, averageKilograms: kilograms, latest: nil, source: .configured)
        }
        func record(_ request: BodyMassReadingRequest, receivedAt: Date, for user: UserID) -> BodyMassRecordResult {
            Issue.record("no fight route records a weigh-in")
            return .conflict
        }
    }

    /// Every player has walked `biomes`, and nothing more is asked.
    private struct WalkedJourney: JourneyStore {
        let biomes: Set<String>
        func walkedBiomes(for user: UserID) async throws -> Set<String> { biomes }
        func openNextRegion(for user: UserID) async throws {}
        func state(for user: UserID) async throws -> JourneyStatePayload {
            JourneyStatePayload(balance: 0, position: 0, regionID: "lowlands", spendable: 0)
        }
        func regionDocument(for user: UserID) async throws -> String { "{}" }
        func spend(regionID: String, fromLeg: Int?, toLeg: Int, by shortcuts: [String], through ways: [String], ordinal: Int64, at date: Date,
                   for user: UserID) async throws -> JourneySpendResult {
            Issue.record("no fight route walks")
            return .unknownRegion
        }
    }

    private func makeApplication(
        fights: (any FightStore)?, bodyMass: (any BodyMassStore)? = nil, journey: (any JourneyStore)? = nil,
        xpStore: any SkillXPStore = InMemorySkillXPStore()
    ) -> some ApplicationProtocol {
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
            xpStore: xpStore,
            readAPIKey: Self.readKey,
            appWriteAPIKey: Self.writeKey,
            bodyMass: bodyMass,
            fights: fights,
            journey: journey,
            seedGenerator: { 0xDEAD_BEEF },
            now: { Self.instant }
        ))
    }

    private static func decode<Value: Decodable>(_ buffer: ByteBuffer, as type: Value.Type) throws -> Value {
        try APIJSONCoding.decode(type, from: Data(buffer.readableBytesView))
    }

    private struct ErrorBody: Decodable {
        struct Detail: Decodable { let code: String }
        let error: Detail
    }

    private static func errorCode(_ buffer: ByteBuffer) throws -> String {
        try JSONDecoder().decode(ErrorBody.self, from: Data(buffer.readableBytesView)).error.code
    }

    private static let encounterAware: HTTPFields = [
        .authorization: writeKey, .contentType: "application/json", .init("X-Ironroad-Encounters")!: "1"
    ]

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
                    #expect(value.maximumHitPoints == CombatStatistics.project(levelsBySkill: [:], weapon: nil).hitPoints)
                    #expect(value.currentHitPoints == (state == false ? value.maximumHitPoints : nil))
                    #expect(value.sampledAt == Self.instant)
                }
            }
        }
    }

    @Test("Hit points read the player's body-mass average: the resource bar's maximum, fight open and preview (decision 19)")
    func hitPointsReadBodyMass() async throws {
        let store = RecordingFightStore()
        await store.setOpenState(false)
        try await makeApplication(fights: store, bodyMass: FixedBodyMass(kilograms: 160)).test(.router) { client in
            try await client.execute(uri: "/watch/character", method: .get,
                headers: [.authorization: Self.readKey]) { response in
                #expect(response.status == .ok)
                let value = try Self.decode(response.body, as: WatchCharacterPayload.self)
                // Every skill at level 1: 20 + floor(4 × 1 × √(160 / 80)) = 25, one more than at 80 kg.
                #expect(value.maximumHitPoints == 25)
                #expect(value.currentHitPoints == 25)
            }
            try await client.execute(
                uri: "/fights", method: .post, headers: Self.encounterAware,
                body: ByteBuffer(string: #"{"speciesID":"anvil"}"#)
            ) { response in
                #expect(response.status == .created)
            }
            try await client.execute(uri: "/fights/preview/anvil", method: .get,
                headers: [.authorization: Self.readKey]) { _ in }
        }
        #expect(await store.openedBodyMass == [160])
        #expect(await store.previewedBodyMass == [160])
    }

    @Test("The leg the phone names reaches the store, and an older phone names none")
    func openOnALeg() async throws {
        let store = RecordingFightStore()
        try await makeApplication(fights: store).test(.router) { client in
            for body in [#"{"speciesID":"anvil","leg":7}"#, #"{"speciesID":"anvil"}"#] {
                try await client.execute(
                    uri: "/fights", method: .post, headers: Self.encounterAware, body: ByteBuffer(string: body)
                ) { response in
                    #expect(response.status == .created)
                }
            }
        }
        #expect(await store.openedLegs == [7, nil])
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
            (.rejected(.turnsMissing), .preconditionFailed),
            (.rejected(.replayMismatch), .unprocessableContent),
            (.rejected(.staleRules), .gone),
            (.rejected(.abandoned), .gone)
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

    @Test("The plays of an open fight go to the store as they are made, and the answer is what it holds")
    func turnsKept() async throws {
        let store = RecordingFightStore()
        await store.setKeeping(.kept([.endTurn, .run]))
        try await makeApplication(fights: store).test(.router) { client in
            func send(_ body: String, to path: String = "/fights/7/turns", key: String = Self.writeKey) async throws
                -> (HTTPResponse.Status, ByteBuffer) {
                try await client.execute(
                    uri: path, method: .put, headers: [.authorization: key, .contentType: "application/json"],
                    body: ByteBuffer(string: body)
                ) { ($0.status, $0.body) }
            }
            let kept = try await send(#"{"plays":[{"endTurn":{}}]}"#)
            #expect(kept.0 == .ok)
            #expect(try Self.decode(kept.1, as: FightTurnsPayload.self).plays == [.endTurn, .run])

            #expect(try await send(#"{"plays":[]}"#, key: Self.readKey).0 == .unauthorized)
            #expect(try await send(#"{"plays":[]}"#, to: "/fights/seven/turns").0 == .notFound)
            #expect(try await send(#"{"plays":"#).0 == .badRequest)
            #expect(try await send(#"{"plays":[],"fingerprint":"0"}"#).0 == .badRequest)
            #expect(await store.sentToKeep.map(\.0) == [7])
            #expect(await store.sentToKeep.map(\.1) == [[.endTurn]])

            let refusals: [(FightRejection, HTTPResponse.Status)] = [
                (.notFound, .notFound), (.alreadySubmitted, .conflict), (.invalidPlays, .badRequest),
                (.staleRules, .gone), (.abandoned, .gone)
            ]
            for (rejection, status) in refusals {
                await store.setKeeping(.rejected(rejection))
                #expect(try await send(#"{"plays":[{"endTurn":{}}]}"#).0 == status, "\(rejection)")
            }
        }
    }

    @Test("Everything that asks about the road or a fight first asks whether a fight was left open too long")
    func theClockIsReadFirst() async throws {
        let store = RecordingFightStore()
        try await makeApplication(fights: store, journey: WalkedJourney(biomes: [])).test(.router) { client in
            for path in ["/watch/character", "/fights/records", "/journey"] {
                try await client.execute(uri: path, method: .get, headers: [.authorization: Self.readKey]) { _ in }
            }
            try await client.execute(uri: "/fights/open", method: .get, headers: [.authorization: Self.writeKey]) { _ in }
            let writes: [(HTTPRequest.Method, String, String)] = [
                (.post, "/fights", #"{"speciesID":"anvil"}"#), (.put, "/fights/7/turns", #"{"plays":[]}"#),
                (.post, "/fights/7/plays", #"{"plays":[],"fingerprint":"0"}"#)
            ]
            for (method, path, body) in writes {
                try await client.execute(uri: path, method: method, headers: Self.encounterAware, body: ByteBuffer(string: body)) { _ in }
            }
        }
        #expect(await store.clockReads == Array(repeating: Self.instant, count: 7))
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
                #expect(compendium.records.first { $0.speciesID == "anvil" }?.revealState == .killedRepeatedly)
                #expect(compendium.formerSelves == [RecordingFightStore.formerSelf])
            }
        }
    }

    @Test("The records say what a land follows once it has been walked, and not a word before",
          arguments: [[], ["lowland_moor"]] as [Set<String>])
    func recordsExplainWalkedLand(biomes: Set<String>) async throws {
        let application = makeApplication(fights: RecordingFightStore(), journey: WalkedJourney(biomes: biomes))
        try await application.test(.router) { client in
            try await client.execute(uri: "/fights/records", method: .get,
                                     headers: [.authorization: Self.readKey]) { response in
                let compendium = try Self.decode(response.body, as: CompendiumPayload.self)
                #expect(compendium.biomes?.map(\.name) == (biomes.isEmpty ? [] : ["Lowland moor"]))
            }
        }
    }

    @Test("Records carry the engine's Max Hit for the creature, and for each move only once it is learned",
          arguments: [
            (id: "moor_bandit", killed: 4, learned: false),
            (id: "moor_bandit", killed: 5, learned: true),
            (id: "anvil", killed: 0, learned: false),
            (id: "anvil", killed: 1, learned: true)
          ] as [(id: SpeciesID, killed: Int, learned: Bool)])
    func recordsCarryMaxHit(id: SpeciesID, killed: Int, learned: Bool) async throws {
        let species = try #require(SpeciesRegistry.species(id))
        let store = RecordingFightStore()
        let counts = SpeciesRecordCounts(speciesID: id, fought: 9, killed: killed, killedYou: 0, dropsSeen: [])
        await store.setRecordCounts([counts])
        try await makeApplication(fights: store).test(.router) { client in
            try await client.execute(uri: "/fights/records", method: .get,
                                     headers: [.authorization: Self.readKey]) { response in
                #expect(response.status == .ok)
                let compendium = try Self.decode(response.body, as: CompendiumPayload.self)
                let card = try #require(compendium.records.first { $0.speciesID == id.rawValue }?.card)
                // The creature this player, at level 1 in everything, would meet.
                let met = try #require(Compendium.build(records: [counts]).records.first { $0.speciesID == id.rawValue }?.card)
                #expect(card.ceiling != nil && card.ceiling == met.ceiling)
                #expect(card.moves.count == species.moves.count && card.moves.map(\.ceiling) == met.moves.map(\.ceiling))
                #expect(card.moves.allSatisfy { ($0.ceiling != nil) == learned })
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
            try await client.execute(uri: "/fights/open", method: .get,
                                     headers: [.authorization: Self.writeKey]) { response in
                #expect(response.status == .serviceUnavailable)
            }
            try await client.execute(uri: "/fights/preview/anvil", method: .get,
                                     headers: [.authorization: Self.readKey]) { response in
                #expect(response.status == .serviceUnavailable)
            }
        }
    }

    // MARK: Open encounters (decision 10)

    @Test("While an encounter is open a second open answers 409 to this build and the open ticket to an older one")
    func openEncounterRefusesASecond() async throws {
        let store = RecordingFightStore()
        let stillOpen = RecordingFightStore.ticket(fightID: 3, species: "moor_bandit", seed: 42, rules: .v5)
        await store.setStillOpen(stillOpen)
        try await makeApplication(fights: store).test(.router) { client in
            try await client.execute(uri: "/fights", method: .post, headers: Self.encounterAware,
                                     body: ByteBuffer(string: #"{"speciesID":"anvil"}"#)) { response in
                #expect(response.status == .conflict)
                let actual = try Self.errorCode(response.body)
                #expect(actual == "encounter_open")
            }
            // No header: a phone from before this rule. It gets the open
            // encounter back, never a new seed, so it is not stranded.
            try await client.execute(
                uri: "/fights", method: .post,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                body: ByteBuffer(string: #"{"speciesID":"anvil"}"#)
            ) { response in
                #expect(response.status == .ok)
                let ticket = try Self.decode(response.body, as: FightTicketPayload.self)
                #expect(ticket.fightID == 3)
                #expect(ticket.seed == "000000000000002a")
                #expect(ticket.species.id == "moor_bandit")
            }
            // An unknown species is refused as unknown, open encounter or not.
            try await client.execute(uri: "/fights", method: .post, headers: Self.encounterAware,
                                     body: ByteBuffer(string: #"{"speciesID":"nobody"}"#)) { response in
                #expect(response.status == .notFound)
            }
        }
        #expect(await store.opened.isEmpty, "a refused open issues no seed")
    }

    @Test("A boss already beaten answers 410 to every phone build and opens nothing; 409 stays an open encounter")
    func beatenBossIsRefused() async throws {
        let store = RecordingFightStore()
        await store.setBossBeaten(true)
        let olderBuild: HTTPFields = [.authorization: Self.writeKey, .contentType: "application/json"]
        try await makeApplication(fights: store).test(.router) { client in
            for headers in [Self.encounterAware, olderBuild] {
                try await client.execute(uri: "/fights", method: .post, headers: headers,
                                         body: ByteBuffer(string: #"{"speciesID":"anvil"}"#)) { response in
                    #expect(response.status == .gone)
                    let actual = try Self.errorCode(response.body)
                    #expect(actual == "boss_defeated")
                }
            }
        }
        #expect(await store.opened.isEmpty, "a refused open issues no seed")
    }

    @Test("The open encounter is read with the write key, and 404 means nothing is open")
    func openEncounterRoute() async throws {
        let store = RecordingFightStore()
        try await makeApplication(fights: store).test(.router) { client in
            try await client.execute(uri: "/fights/open", method: .get,
                                     headers: [.authorization: Self.readKey]) { response in
                #expect(response.status == .unauthorized)
            }
            try await client.execute(uri: "/fights/open", method: .get,
                                     headers: [.authorization: Self.writeKey]) { response in
                #expect(response.status == .notFound)
                let actual = try Self.errorCode(response.body)
                #expect(actual == "no_open_encounter")
            }
            await store.setStillOpen(RecordingFightStore.ticket(fightID: 3, species: "moor_bandit", seed: 42, rules: .v5))
            try await client.execute(uri: "/fights/open", method: .get,
                                     headers: [.authorization: Self.writeKey]) { response in
                #expect(response.status == .ok)
                let ticket = try Self.decode(response.body, as: FightTicketPayload.self)
                #expect(ticket.fightID == 3 && ticket.seed == "000000000000002a" && ticket.input.seed == 42)
            }
        }
    }

    /// Every build before rules v6 leaves the header off the open read, so a
    /// phone that is silent there still gets anything up to v5.
    @Test("An open encounter goes only to a phone that can play its rules: the open read, and a second open by an older build",
          arguments: [
            (rules: CombatRules.v5, header: String?.none, playable: true),
            (rules: .v5, header: "5", playable: true),
            (rules: .v5, header: "6", playable: true),
            (rules: .v5, header: "9", playable: true),
            (rules: .v5, header: "4", playable: false),
            (rules: .v2, header: nil, playable: true),
            (rules: .v6, header: nil, playable: false),
            (rules: .v6, header: "5", playable: false),
            (rules: .v6, header: "six", playable: false),
            (rules: .v6, header: "6", playable: true),
            (rules: .v6, header: "9", playable: true)
          ])
    func openEncounterNeedsItsRules(rules: CombatRules, header: String?, playable: Bool) async throws {
        let store = RecordingFightStore()
        let open = RecordingFightStore.ticket(fightID: 3, species: "moor_bandit", seed: 42, rules: rules)
        await store.setStillOpen(open)
        try await makeApplication(fights: store).test(.router) { client in
            var headers: HTTPFields = [.authorization: Self.writeKey, .contentType: "application/json"]
            if let header { headers[.init(CombatRules.clientVersionHeader)!] = header }
            let read = try await client.execute(uri: "/fights/open", method: .get, headers: headers)
            let second = try await client.execute(uri: "/fights", method: .post, headers: headers,
                                                  body: ByteBuffer(string: #"{"speciesID":"anvil"}"#))
            for response in [read, second] {
                if playable {
                    #expect(response.status == .ok)
                    #expect(try Self.decode(response.body, as: FightTicketPayload.self).input == open.input)
                } else {
                    // The answer `POST /fights` gives a phone too old to play any rules.
                    #expect(response.status == .badRequest)
                    #expect(try Self.errorCode(response.body) == "rules_unsupported")
                }
            }
        }
        #expect(await store.opened.isEmpty)
    }

    @Test("The preview needs only the read key and carries no seed")
    func previewRoute() async throws {
        try await makeApplication(fights: RecordingFightStore()).test(.router) { client in
            try await client.execute(uri: "/fights/preview/anvil", method: .get) { response in
                #expect(response.status == .unauthorized)
            }
            try await client.execute(uri: "/fights/preview/anvil", method: .get,
                                     headers: [.authorization: Self.readKey]) { response in
                #expect(response.status == .ok)
                let preview = try Self.decode(response.body, as: FightPreviewPayload.self)
                #expect(preview.species.id == "anvil")
                #expect(preview.character == CombatStatistics.project(levelsBySkill: [:], weapon: nil, rules: .v2))
                let object = try JSONSerialization.jsonObject(with: Data(response.body.readableBytesView)) as? [String: Any]
                #expect(object?["seed"] == nil && object?["fightID"] == nil)
            }
            try await client.execute(uri: "/fights/preview/nobody", method: .get,
                                     headers: [.authorization: Self.readKey]) { response in
                #expect(response.status == .notFound)
            }
        }
    }

    @Test("A fight opens under the newest rules the phone names: v2 for a phone that names none, the version named up to v7, and v7 for any later one")
    func rulesNegotiation() async throws {
        let store = RecordingFightStore()
        try await makeApplication(fights: store).test(.router) { client in
            let cases: [(header: String?, expected: Int)] = [
                (nil, 2), ("2", 2), ("3", 3), ("4", 4), ("5", 5), ("6", 6), ("7", 7), ("9", 7), ("three", 2)
            ]
            for (header, expected) in cases {
                var headers: HTTPFields = [.authorization: Self.writeKey, .contentType: "application/json"]
                if let header { headers[.init(CombatRules.clientVersionHeader)!] = header }
                try await client.execute(uri: "/fights", method: .post, headers: headers,
                                         body: ByteBuffer(string: #"{"speciesID":"anvil"}"#)) { response in
                    #expect(response.status == .created)
                    let ticket = try Self.decode(response.body, as: FightTicketPayload.self)
                    #expect(ticket.input.rulesVersion == expected, "header \(header ?? "none")")
                }
            }
            try await client.execute(
                uri: "/fights", method: .post,
                headers: [.authorization: Self.writeKey, .contentType: "application/json",
                          .init(CombatRules.clientVersionHeader)!: "1"],
                body: ByteBuffer(string: #"{"speciesID":"anvil"}"#)
            ) { response in
                #expect(response.status == .badRequest)
                let code = try Self.errorCode(response.body)
                #expect(code == "rules_unsupported")
            }
            for (header, expected) in [(String?.none, 2), ("3", 3), ("4", 4), ("5", 5), ("6", 6), ("7", 7), ("9", 7)] {
                var headers: HTTPFields = [.authorization: Self.readKey]
                if let header { headers[.init(CombatRules.clientVersionHeader)!] = header }
                try await client.execute(uri: "/fights/preview/anvil", method: .get, headers: headers) { response in
                    #expect(response.status == .ok)
                    let preview = try Self.decode(response.body, as: FightPreviewPayload.self)
                    // v3 and v4 both read damage from the weapon's lifting skills.
                    #expect((preview.character.maxHitByAttack != nil) == (expected >= 3))
                    #expect((preview.character.highestLifting != nil) == (expected >= 6))
                    #expect(preview.rulesVersion == expected)
                }
            }
        }
        #expect(await store.openedRules == [2, 2, 3, 4, 5, 6, 7, 7, 2])
        #expect(await store.previewedRules == [2, 3, 4, 5, 6, 7, 7])
    }

    @Test("A fight the engine would refuse to start answers a clear error and issues no seed")
    func unplayableOpen() async throws {
        let store = RecordingFightStore()
        await store.setUnplayable(true)
        try await makeApplication(fights: store).test(.router) { client in
            try await client.execute(uri: "/fights", method: .post, headers: Self.encounterAware,
                                     body: ByteBuffer(string: #"{"speciesID":"anvil"}"#)) { response in
                #expect(response.status == .internalServerError)
                let code = try Self.errorCode(response.body)
                #expect(code == "fight_unplayable")
            }
        }
        #expect(await store.opened.isEmpty)
    }

    // MARK: End to end over the real store

    private static func sqliteFights(opensOnlyWhatWasMet: Bool = false) throws -> SQLiteFightStore {
        let database = try IronroadDatabase.inMemory()
        return SQLiteFightStore(
            database: database, equipment: SQLiteEquipmentStore(database: database), opensOnlyWhatWasMet: opensOnlyWhatWasMet
        )
    }

    @Test("What was not met on the road answers 404 and opens nothing")
    func whatWasNotMetIsRefused() async throws {
        try await makeApplication(fights: try Self.sqliteFights(opensOnlyWhatWasMet: true)).test(.router) { client in
            try await client.execute(uri: "/fights", method: .post, headers: Self.encounterAware,
                                     body: ByteBuffer(string: #"{"speciesID":"moor_bandit","leg":7}"#)) { response in
                #expect(response.status == .notFound)
                let code = try Self.errorCode(response.body)
                #expect(code == "species_not_met")
            }
            try await client.execute(uri: "/fights/open", method: .get, headers: Self.encounterAware) { response in
                #expect(response.status == .notFound)
            }
        }
    }

    /// The first attack while Stamina allows, after every prayer that would do something.
    private static func submitBody(for ticket: FightTicketPayload) throws -> ByteBuffer {
        var state = try FightState(input: ticket.input)
        while !state.isOver {
            if let prayer = state.hand.first(where: { $0.kind == .chi && state.prayerRefusal($0.id) == nil }) {
                try state.apply(.play(prayer.id))
            } else if state.stamina >= state.attackMoves[0].staminaCost {
                try state.apply(.play(.attack(0)))
            } else {
                try state.apply(.endTurn)
            }
        }
        let log = try FightEngine.run(input: ticket.input, plays: state.plays)
        return ByteBuffer(data: try APIJSONCoding.encode(
            FightSubmitRequest(plays: state.plays, fingerprint: try log.fingerprint())))
    }

    /// Sends the plays of a fight ahead of its end, as a phone does.
    private static func keepPlays(
        of submission: ByteBuffer, in ticket: FightTicketPayload, _ client: some TestClientProtocol
    ) async throws {
        let turns = FightTurnsPayload(plays: try decode(submission, as: FightSubmitRequest.self).plays)
        try await client.execute(
            uri: "/fights/\(ticket.fightID)/turns", method: .put,
            headers: [.authorization: writeKey, .contentType: "application/json"],
            body: ByteBuffer(data: try APIJSONCoding.encode(turns))
        ) { response in
            let kept = try decode(response.body, as: FightTurnsPayload.self)
            #expect(response.status == .ok)
            #expect(kept == turns)
        }
    }

    @Test("secondOpenIs409: a second open answers 409 until the first ends, then opens")
    func secondOpenIs409() async throws {
        try await makeApplication(fights: try Self.sqliteFights()).test(.router) { client in
            let first = try await client.execute(uri: "/fights", method: .post, headers: Self.encounterAware,
                                                 body: ByteBuffer(string: #"{"speciesID":"moor_bandit"}"#))
            #expect(first.status == .created)
            let ticket = try Self.decode(first.body, as: FightTicketPayload.self)

            try await client.execute(uri: "/fights", method: .post, headers: Self.encounterAware,
                                     body: ByteBuffer(string: #"{"speciesID":"reeve"}"#)) { response in
                #expect(response.status == .conflict)
                let actual = try Self.errorCode(response.body)
                #expect(actual == "encounter_open")
            }

            // A win, a death or a Flee ends it; whichever this level-one
            // character earns, the next open then succeeds.
            let submission = try Self.submitBody(for: ticket)
            try await Self.keepPlays(of: submission, in: ticket, client)
            try await client.execute(uri: "/fights/\(ticket.fightID)/plays", method: .post,
                                     headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                                     body: submission) { response in
                #expect(response.status == .ok)
            }
            try await client.execute(uri: "/fights", method: .post, headers: Self.encounterAware,
                                     body: ByteBuffer(string: #"{"speciesID":"reeve"}"#)) { response in
                #expect(response.status == .created)
                let actual = try Self.decode(response.body, as: FightTicketPayload.self).fightID
                #expect(actual != ticket.fightID)
            }
        }
    }

    @Test("The same submission again answers 200 with the first answer byte for byte; a different one answers 409")
    func repeatedSubmission() async throws {
        try await makeApplication(fights: try Self.sqliteFights()).test(.router) { client in
            let opened = try await client.execute(uri: "/fights", method: .post, headers: Self.encounterAware,
                                                  body: ByteBuffer(string: #"{"speciesID":"moor_bandit"}"#))
            let ticket = try Self.decode(opened.body, as: FightTicketPayload.self)
            let submission = try Self.submitBody(for: ticket)
            func submit(_ body: ByteBuffer) async throws -> TestResponse {
                try await client.execute(uri: "/fights/\(ticket.fightID)/plays", method: .post,
                                         headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                                         body: body)
            }

            let early = try await submit(submission)
            #expect(early.status == .preconditionFailed)
            #expect(try Self.errorCode(early.body) == "turns_missing")
            try await Self.keepPlays(of: submission, in: ticket, client)
            let first = try await submit(submission)
            #expect(first.status == .ok)
            let again = try await submit(submission)
            #expect(again.status == .ok)
            #expect(again.body == first.body)

            let fingerprint = try Self.decode(first.body, as: FightResultPayload.self).fingerprint
            let other = try await submit(ByteBuffer(data: try APIJSONCoding.encode(
                FightSubmitRequest(plays: [.run], fingerprint: fingerprint))))
            #expect(other.status == .conflict)
            let code = try Self.errorCode(other.body)
            #expect(code == "fight_already_submitted")
        }
    }

    @Test("resumeReturnsSameSeed: the open read returns the ticket exactly as it was issued")
    func resumeReturnsSameSeed() async throws {
        try await makeApplication(fights: try Self.sqliteFights()).test(.router) { client in
            try await client.execute(uri: "/fights/open", method: .get,
                                     headers: [.authorization: Self.writeKey]) { response in
                #expect(response.status == .notFound)
            }
            let opened = try await client.execute(uri: "/fights", method: .post, headers: Self.encounterAware,
                                                  body: ByteBuffer(string: #"{"speciesID":"moor_bandit"}"#))
            let issued = try Self.decode(opened.body, as: FightTicketPayload.self)
            try await client.execute(uri: "/fights/open", method: .get,
                                     headers: [.authorization: Self.writeKey]) { response in
                #expect(response.status == .ok)
                let actual = try Self.decode(response.body, as: FightTicketPayload.self)
                #expect(actual == issued)
            }
            // An older build asking to open anything is handed the same ticket.
            try await client.execute(
                uri: "/fights", method: .post,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                body: ByteBuffer(string: #"{"speciesID":"reeve"}"#)
            ) { response in
                #expect(response.status == .ok)
                let actual = try Self.decode(response.body, as: FightTicketPayload.self)
                #expect(actual == issued)
            }
            let submission = try Self.submitBody(for: issued)
            try await Self.keepPlays(of: submission, in: issued, client)
            try await client.execute(uri: "/fights/\(issued.fightID)/plays", method: .post,
                                     headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                                     body: submission) { response in
                #expect(response.status == .ok)
            }
            try await client.execute(uri: "/fights/open", method: .get,
                                     headers: [.authorization: Self.writeKey]) { response in
                #expect(response.status == .notFound)
            }
        }
    }

    @Test("A v6 fight from open to result: the phone closes and gets the same one back, an older phone does not, and all five prayers replay")
    func prayersEndToEnd() async throws {
        // One lift far above the rest, so that Iron Grip has something to read.
        let levels = Dictionary(uniqueKeysWithValues: Skill.allCases.map { ($0, 45) })
            .merging([.back: 80, .prayer: 99]) { $1 }
        let xpStore = InMemorySkillXPStore()
        try await xpStore.append(workoutID: "levels", xpBySkill: levels.mapValues { Double(LevelCurve.xp(forLevel: $0)) },
                                 kind: .earned, occurredAt: Self.instant, for: .owner)
        try await makeApplication(fights: try Self.sqliteFights(), xpStore: xpStore).test(.router) { client in
            func send(_ method: HTTPRequest.Method, _ uri: String, rules: Int, body: ByteBuffer? = nil) async throws -> TestResponse {
                var headers = Self.encounterAware
                headers[.init(CombatRules.clientVersionHeader)!] = String(rules)
                return try await client.execute(uri: uri, method: method, headers: headers, body: body)
            }
            let opened = try await send(.post, "/fights", rules: 6, body: ByteBuffer(string: #"{"speciesID":"drowned_knight"}"#))
            #expect(opened.status == .created)
            let ticket = try Self.decode(opened.body, as: FightTicketPayload.self)
            #expect(ticket.input.rulesVersion == 6 && ticket.input.character.highestLifting == 80)
            #expect(ticket.input.prayersUnlocked == ["stone_skin", "iron_grip", "second_wind", "quickening", "temper"])

            #expect(try await send(.get, "/fights/open", rules: 5).status == .badRequest)
            let resumed = try await send(.get, "/fights/open", rules: 6)
            #expect(try Self.decode(resumed.body, as: FightTicketPayload.self) == ticket)

            let submission = try Self.submitBody(for: ticket)
            let sent = String(buffer: submission)
            for card in [#"{"prayer":{"_0":"stone_skin"}}"#, #"{"prayer":{"_0":"iron_grip"}}"#,
                         #"{"prayer":{"_0":"second_wind"}}"#, #"{"prayer":{"_0":"quickening"}}"#,
                         #"{"temper":{"_0":"staminaToChi"}}"#] {
                #expect(sent.contains(#"{"play":{"_0":\#(card)}}"#), "\(card)")
            }
            try await Self.keepPlays(of: submission, in: ticket, client)
            let first = try await send(.post, "/fights/\(ticket.fightID)/plays", rules: 6, body: submission)
            #expect(first.status == .ok)
            let again = try await send(.post, "/fights/\(ticket.fightID)/plays", rules: 6, body: submission)
            #expect(again.status == .ok && again.body == first.body)
            #expect(try await send(.get, "/fights/open", rules: 6).status == .notFound)
        }
    }
}
