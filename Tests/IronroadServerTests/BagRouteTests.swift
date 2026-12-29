import Foundation
import Hummingbird
import HummingbirdTesting
import IronroadCore
import IronroadPersistence
import Testing

@testable import IronroadServer

@Suite("Bag routes")
struct BagRouteTests {
    private static let readKey = "read-key-8f2b41c07e9d4a6583ba1e7c9d05f3a2"
    private static let writeKey = "write-key-4f9c61a3e28d47b6a05e2c7d91f84b30"
    private static let webhookSecret = "Bearer 6f2a9c31d84b47e5af0c8b1e5d3746a29e7c05b8"
    private static let instant = Date(timeIntervalSince1970: 1_788_270_000)

    private struct NoProcessor: WorkoutProcessor {
        func process(workoutID: String) async throws {}
    }

    private actor RecordingBagStore: BagStore {
        private(set) var wears: [(ItemID?, WornSlot, Date)] = []
        private(set) var recoveries: [Date] = []
        var wearResult: BagUpdateResult = .updated(.empty)

        private(set) var repairs: [GearRepairRequest] = []
        var repairResult: GearRepairResult = .repaired(.empty)

        func setWearResult(_ value: BagUpdateResult) { wearResult = value }
        func setRepairResult(_ value: GearRepairResult) { repairResult = value }

        func bag(for user: UserID) async throws -> BagPayload {
            BagPayload(stacks: [ItemStack(itemID: "coins", quantity: 5)], worn: [], coins: 5)
        }

        func wear(itemID: ItemID?, slot: WornSlot, levelsBySkill: [Skill: Int],
                  at date: Date, for user: UserID) async throws -> BagUpdateResult {
            wears.append((itemID, slot, date))
            return wearResult
        }

        func repair(_ request: GearRepairRequest, at date: Date, for user: UserID) async throws -> GearRepairResult {
            repairs.append(request)
            return repairResult
        }

        func pile(at date: Date, for user: UserID) async throws -> PilePayload {
            PilePayload(fightID: 3, speciesID: "anvil", droppedAt: date,
                        remaining: [ItemStack(itemID: "stew", quantity: 1)])
        }

        func recoverPile(at date: Date, for user: UserID) async throws -> PilePayload {
            recoveries.append(date)
            return .empty
        }
    }

    private func makeApplication(
        bag: (any BagStore)?, xpStore: any SkillXPStore = InMemorySkillXPStore()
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
            bag: bag,
            now: { Self.instant }
        ))
    }

    private static func decode<Value: Decodable>(_ buffer: ByteBuffer, as type: Value.Type) throws -> Value {
        try APIJSONCoding.decode(type, from: Data(buffer.readableBytesView))
    }

    @Test("The bag reads with the read key")
    func readBag() async throws {
        try await makeApplication(bag: RecordingBagStore()).test(.router) { client in
            try await client.execute(uri: "/bag", method: .get, headers: [.authorization: Self.readKey]) { response in
                #expect(response.status == .ok)
                let bag = try Self.decode(response.body, as: BagPayload.self)
                #expect(bag.coins == 5)
            }
        }
    }

    @Test("Wearing maps every store answer to a status",
          arguments: [
            (BagUpdateResult.updated(.empty), HTTPResponse.Status.ok),
            (.unknownItem, .notFound),
            (.notOwned, .conflict),
            (.wrongSlot, .badRequest),
            (.requirementNotMet(EquipRequirement(skill: .back, level: 25)), .conflict),
            (.broken, .conflict)
          ])
    func wear(result: BagUpdateResult, status: HTTPResponse.Status) async throws {
        let store = RecordingBagStore()
        await store.setWearResult(result)
        try await makeApplication(bag: store).test(.router) { client in
            try await client.execute(
                uri: "/bag/worn/weapon", method: .put,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                body: ByteBuffer(string: #"{"itemID":"iron_maul"}"#)
            ) { response in
                #expect(response.status == status)
                if case .requirementNotMet = result {
                    let text = String(decoding: response.body.readableBytesView, as: UTF8.self)
                    #expect(text.contains("Back 25"))
                }
            }
        }
        let wears = await store.wears
        #expect(wears.first?.0 == "iron_maul" && wears.first?.1 == .weapon && wears.first?.2 == Self.instant)
    }

    @Test("Null unequips, a bad slot is 404, the read key cannot wear")
    func wearEdges() async throws {
        let store = RecordingBagStore()
        try await makeApplication(bag: store).test(.router) { client in
            try await client.execute(
                uri: "/bag/worn/weapon", method: .put,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                body: ByteBuffer(string: #"{"itemID":null}"#)
            ) { response in
                #expect(response.status == .ok)
            }
            try await client.execute(
                uri: "/bag/worn/tail", method: .put,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                body: ByteBuffer(string: #"{"itemID":null}"#)
            ) { response in
                #expect(response.status == .notFound)
            }
            try await client.execute(
                uri: "/bag/worn/weapon", method: .put,
                headers: [.authorization: Self.readKey, .contentType: "application/json"],
                body: ByteBuffer(string: #"{"itemID":null}"#)
            ) { response in
                #expect(response.status == .unauthorized)
            }
        }
        let wears = await store.wears
        #expect(wears.count == 1 && wears.first?.0 == nil)
    }

    // MARK: Repairs

    private static let repairAnswers: [(GearRepairResult, HTTPResponse.Status, String)] =
        [(.repaired(BagPayload(stacks: [ItemStack(itemID: "strongmans_harness", quantity: 1)], worn: [], coins: 0)), .ok, ""),
         (.conflict, .conflict, "gear_repair_conflict")]
            + GearRepairRefusal.allCases.map { (GearRepairResult.refused($0), HTTPResponse.Status.conflict, $0.rawValue) }

    @Test("A repair answers with the bag, or with why not in words the app shows", arguments: repairAnswers)
    func repairs(result: GearRepairResult, status: HTTPResponse.Status, code: String) async throws {
        let store = RecordingBagStore()
        await store.setRepairResult(result)
        let request = GearRepairRequest(transactionID: GearRepairRequest.newTransactionID(), itemID: "strongmans_harness", thousandths: 8_000)
        @Sendable func body(_ id: String, extra: String = "") -> ByteBuffer {
            ByteBuffer(string: #"{"transactionID":"\#(id)","itemID":"strongmans_harness","thousandths":8000\#(extra)}"#)
        }
        try await makeApplication(bag: store).test(.router) { client in
            func send(_ body: ByteBuffer, key: String = Self.writeKey) async throws -> (HTTPResponse.Status, String) {
                let answer = try await client.execute(uri: "/bag/repairs", method: .post,
                    headers: [.authorization: key, .contentType: "application/json"], body: body)
                return (answer.status, String(decoding: answer.body.readableBytesView, as: UTF8.self))
            }
            let answer = try await send(body(request.transactionID))
            #expect(answer.0 == status)
            if case .repaired(let bag) = result {
                #expect(try APIJSONCoding.decode(BagPayload.self, from: Data(answer.1.utf8)).stacks == bag.stacks)
            } else {
                #expect(answer.1.contains(code))
            }
            if case .refused(let refusal) = result { #expect(answer.1.contains(GearWearCopy.refusal(refusal))) }

            let readOnly = try await send(body(request.transactionID), key: Self.readKey)
            #expect(readOnly.0 == .unauthorized)
            for bad in [body("shop-11111111-1111-4111-8111-111111111111"), body(request.transactionID, extra: #","payWith":"spare""#)] {
                let refused = try await send(bad)
                #expect(refused.0 == .badRequest)
            }
        }
        #expect(await store.repairs == [request])
    }

    // MARK: Gear is worn by best-ever level (accepted rule EP13)

    /// Forearms with `earned` XP for `peak` and `decayed` XP removed so the
    /// current level sits at `current`, the state atrophy leaves behind.
    private struct ForearmsAtrophyStore: SkillXPStore {
        let peak: Int
        let current: Int

        func append(workoutID: String, xpBySkill: [Skill: Double], kind: XPKind,
                    occurredAt: Date, for user: UserID) async throws {}

        func totals(for user: UserID) async throws -> [SkillTotals] {
            Skill.allCases.map { skill in
                guard skill == .forearms else { return SkillTotals(skill: skill, earned: 0, granted: 0) }
                return SkillTotals(
                    skill: .forearms, earned: Double(LevelCurve.xp(forLevel: peak)), granted: 0,
                    decayed: Double(LevelCurve.xp(forLevel: peak) - LevelCurve.xp(forLevel: current)))
            }
        }
    }

    private func wearPlateFlail(peak: Int, current: Int) async throws -> (HTTPResponse.Status, String) {
        let database = try IronroadDatabase.inMemory()
        try await database.writer.write { db in
            try db.execute(sql: """
                INSERT INTO bag_item (user_id, item_id, quantity, worn_slot, updated_at)
                VALUES ('owner', 'plate_flail', 1, NULL, 1788270000)
                """)
        }
        let store = SQLiteFightStore(database: database, equipment: SQLiteEquipmentStore(database: database))
        let application = makeApplication(bag: store, xpStore: ForearmsAtrophyStore(peak: peak, current: current))
        return try await application.test(.router) { client in
            try await client.execute(
                uri: "/bag/worn/weapon", method: .put,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                body: ByteBuffer(string: #"{"itemID":"plate_flail"}"#)
            ) { response in
                (response.status, String(decoding: response.body.readableBytesView, as: UTF8.self))
            }
        }
    }

    @Test("A decayed skill still wears gear its best-ever level earned")
    func wearJudgedByPeakLevel() async throws {
        let (status, _) = try await wearPlateFlail(peak: 20, current: 12)
        #expect(status == .ok)
    }

    @Test("A skill whose best-ever level is too low still cannot wear the gear")
    func wearRefusedBelowPeakRequirement() async throws {
        let (status, body) = try await wearPlateFlail(peak: 14, current: 12)
        #expect(status == .conflict)
        #expect(body.contains("requirement_not_met"))
    }

    @Test("The pile reads and recovers")
    func pile() async throws {
        let store = RecordingBagStore()
        try await makeApplication(bag: store).test(.router) { client in
            try await client.execute(uri: "/pile", method: .get, headers: [.authorization: Self.readKey]) { response in
                #expect(response.status == .ok)
                let pile = try Self.decode(response.body, as: PilePayload.self)
                #expect(pile.speciesID == "anvil")
            }
            try await client.execute(uri: "/pile/recover", method: .post, headers: [.authorization: Self.readKey]) { response in
                #expect(response.status == .unauthorized)
            }
            try await client.execute(uri: "/pile/recover", method: .post, headers: [.authorization: Self.writeKey]) { response in
                #expect(response.status == .ok)
                let recovered = try Self.decode(response.body, as: PilePayload.self)
                #expect(recovered == .empty)
            }
        }
        #expect(await store.recoveries == [Self.instant])
    }

    @Test("Without a bag store every bag route is unavailable")
    func unavailable() async throws {
        try await makeApplication(bag: nil).test(.router) { client in
            for (uri, method, key) in [("/bag", HTTPRequest.Method.get, Self.readKey),
                                       ("/pile", .get, Self.readKey),
                                       ("/pile/recover", .post, Self.writeKey)] {
                try await client.execute(uri: uri, method: method, headers: [.authorization: key]) { response in
                    #expect(response.status == .serviceUnavailable, "\(uri)")
                }
            }
        }
    }
}
