import Foundation
import GRDB
import Hummingbird
import HummingbirdTesting
import IronroadCore
@testable import IronroadServer
import Testing

@testable import IronroadPersistence

/// `qa-session-recovery`: the server commits a change, the answer is lost, and
/// the phone sends the identical request again. Each request here is sent three
/// times: the one whose answer is lost, the retry, and one more after the
/// server has restarted on the same file. What the player holds must be what
/// one success leaves. What the later answers say is pinned as it is today,
/// including where it tells the player less than the lost answer did.
@Suite("A lost answer, tried again")
struct LostAnswerRetryTests {
    private static let start = Date(timeIntervalSince1970: 1_788_270_000)

    @Test("A walk is paid for once; the retry is refused as already recorded, and the read shows where it reached")
    func journeySpend() async throws {
        let server = try Server()
        defer { server.deleteFiles() }
        try await server.logWorkout()

        let sent = try await sendThreeTimes(
            PhoneRequest(.post, "/journey/spend", JourneySpendRequest(regionID: "lowlands", toLeg: 5, ordinal: 1)),
            to: server)

        // Leg 4 is an orchard and leg 5 a chest: what they gave is in the bag once.
        let walk = try sent.lost.decoded(as: JourneySpendResponsePayload.self)
        #expect(walk.arrivals.last?.outcome?.item != nil)
        let given = walk.arrivals.compactMap(\.outcome).flatMap { [$0.item].compactMap(\.self) + ($0.gather?.items ?? []) }
        #expect(Dictionary(uniqueKeysWithValues: sent.after.bag.map { ($0.itemID.rawValue, $0.quantity) })
            == Dictionary(given.map { ($0.itemID, $0.quantity) }, uniquingKeysWith: +))
        #expect(sent.before.journey.balance == 50)
        #expect(sent.after.journey.balance == 45 && sent.after.journey.position == 5)
        #expect(sent.after.totals == sent.before.totals)

        for answer in [sent.retry, sent.afterRestart] {
            #expect(answer.status == .conflict)
            #expect(try answer.errorCode() == "wrong_ordinal")
        }
        // How the phone learns the spend landed, and what the orchard gave.
        // What the chest gave is only in the bag: nothing names it again.
        #expect(sent.after.journey.lastSpendOrdinal == 1)
        #expect(sent.after.journey.recentGathers?.map(\.spendOrdinal) == [1])
    }

    @Test("A finished fight pays once, and every retry carries the first answer byte for byte",
          arguments: SQLiteFightStoreTests.Ending.allCases)
    func fightSubmission(ending: SQLiteFightStoreTests.Ending) async throws {
        let server = try Server()
        defer { server.deleteFiles() }
        let fight = try await SQLiteFightStoreTests.playFight(to: ending, in: server.fights)

        let sent = try await sendThreeTimes(
            PhoneRequest(.post, "/fights/\(fight.fightID)/plays",
                         FightSubmitRequest(plays: fight.plays, fingerprint: fight.fingerprint)),
            to: server)

        let result = try sent.lost.decoded(as: FightResultPayload.self)
        #expect(sent.after.bag == Set(result.bag.stacks))
        #expect(sent.after.pile.remaining == result.dropped)
        #expect(sent.after.records.map(\.fought) == [1])
        #expect(sent.after.totals == sent.before.totals)

        #expect(sent.lost.status == .ok)
        #expect(sent.retry == sent.lost)
        #expect(sent.afterRestart == sent.lost)
    }

    @Test("A win over a boss is still answered after its answer was lost, and that boss opens no new fight")
    func bossWin() async throws {
        let server = try Server()
        defer { server.deleteFiles() }
        guard case .opened(let ticket) = try await server.fights.open(
            speciesID: "anvil", levelsBySkill: SQLiteFightStoreTests.uniform(99), seed: 8, at: Self.start, for: .owner
        ) else { Issue.record("expected the fight to open"); return }
        let win = try SQLiteBeatenBossTests.play(ticket, to: .won)
        _ = try await server.fights.keepPlays(fightID: ticket.fightID, plays: win.plays, at: Self.start, for: .owner)

        let sent = try await sendThreeTimes(
            PhoneRequest(.post, "/fights/\(ticket.fightID)/plays",
                         FightSubmitRequest(plays: win.plays, fingerprint: win.fingerprint)),
            to: server)

        #expect(sent.lost.status == .ok)
        #expect(sent.retry == sent.lost && sent.afterRestart == sent.lost)
        #expect(sent.before.journey.bossDefeated == false)
        #expect(sent.after.journey.bossDefeated == true)
        #expect(sent.after.records.map(\.killed) == [1])

        let again = try await Server(path: server.path).answer(
            to: PhoneRequest(.post, "/fights", FightOpenRequest(speciesID: "anvil")),
            at: Self.start.addingTimeInterval(600))
        #expect(again.status == .gone)
        #expect(try again.errorCode() == "boss_defeated")
    }

    @Test("Session loot reaches the bag once; the retry names the same items as a duplicate, none marked new")
    func sessionLoot() async throws {
        let server = try Server()
        defer { server.deleteFiles() }
        try await server.logWorkout()

        let sent = try await sendThreeTimes(PhoneRequest(.post, "/drops/session/open"), to: server)

        #expect(sent.before.loot.bundles.map(\.state) == [.unopened])
        #expect(sent.after.loot.bundles.map(\.state) == [.opened])
        #expect(sent.after.bag == [ItemStack(itemID: "lamp_lesser", quantity: 1)])

        let opened = try sent.lost.decoded(as: OpenDropsResponse.self)
        #expect(!opened.duplicate && opened.newItemIDs == ["lamp_lesser"])
        for answer in [sent.retry, sent.afterRestart] {
            #expect(answer.status == .ok)
            #expect(try answer.decoded(as: OpenDropsResponse.self) == OpenDropsResponse(
                workoutID: "session", items: opened.items, opened: true, duplicate: true, newItemIDs: []))
        }
    }

    @Test("Wearing an item again is the same choice again: the same kit is worn and nothing is lost")
    func wearing() async throws {
        let server = try Server()
        defer { server.deleteFiles() }
        for item in ["rusted_dirk", "moor_cudgel", "wayfarer_shield"] as [ItemID] { try await server.give(item, 1) }
        for (slot, item) in [("weapon", "rusted_dirk"), ("shield", "wayfarer_shield")] {
            let worn = try await server.answer(
                to: PhoneRequest(.put, "/bag/worn/\(slot)", WornSlotUpdateRequest(itemID: item)), at: Self.start)
            #expect(worn.status == .ok)
        }

        // Unlike the others, a repeat is written again: it moves the item's
        // `updated_at`, and with it the item to the end of the bag's order.
        let sent = try await sendThreeTimes(
            PhoneRequest(.put, "/bag/worn/weapon", WornSlotUpdateRequest(itemID: "moor_cudgel")),
            to: server, rewriting: ["bag_item"])

        #expect(sent.before.worn == ["weapon": "rusted_dirk", "shield": "wayfarer_shield"])
        #expect(sent.after.worn == ["weapon": "moor_cudgel", "shield": "wayfarer_shield"])
        #expect(sent.after.bag == sent.before.bag)
        for answer in [sent.lost, sent.retry, sent.afterRestart] {
            #expect(answer.status == .ok)
            let bag = try answer.decoded(as: BagPayload.self)
            #expect(Set(bag.stacks) == sent.after.bag)
            #expect(Server.wornItems(bag) == sent.after.worn)
        }
    }

    @Test("A pile is picked up once; the retry finds nothing left on the ground and says so")
    func pileRecovery() async throws {
        let server = try Server()
        defer { server.deleteFiles() }
        let fight = try await SQLiteFightStoreTests.playFight(to: .knockedOut, in: server.fights)
        _ = try await SQLiteFightStoreTests.submit(fight, to: server.fights, at: Self.start)

        let sent = try await sendThreeTimes(PhoneRequest(.post, "/pile/recover"), to: server)

        #expect(sent.before.bag == [ItemStack(itemID: "bread", quantity: 3)])
        #expect(sent.before.pile.remaining == [ItemStack(itemID: "bread", quantity: 3)])
        #expect(sent.after.bag == [ItemStack(itemID: "bread", quantity: 6)])
        #expect(sent.after.pile == .empty)

        #expect(try sent.lost.decoded(as: PilePayload.self) == sent.before.pile)
        for answer in [sent.retry, sent.afterRestart] {
            #expect(answer.status == .ok)
            #expect(try answer.decoded(as: PilePayload.self) == .empty)
        }
    }

    @Test("A lamp is rubbed once and pays its XP once; the retry repeats the award as a duplicate")
    func lampSpend() async throws {
        let server = try Server()
        defer { server.deleteFiles() }
        try await server.give("lamp_standard", 2)

        let sent = try await sendThreeTimes(
            PhoneRequest(.post, "/bag/lamps/spend", LampSpendRequest(
                requestID: "lamp-11111111-1111-4111-8111-111111111111", itemID: "lamp_standard", skill: .chest, quantity: 1)),
            to: server)

        let rubbed = try sent.lost.decoded(as: LampSpendResponse.self)
        #expect(sent.after.bag == [ItemStack(itemID: "lamp_standard", quantity: 1)])
        #expect(rubbed.xp > 0 && !rubbed.duplicate)
        #expect(sent.after.totals.first { $0.skill == .chest }?.granted == Double(rubbed.xp))

        for answer in [sent.retry, sent.afterRestart] {
            #expect(answer.status == .ok)
            #expect(try answer.decoded(as: LampSpendResponse.self) == LampSpendResponse(
                requestID: rubbed.requestID, itemID: rubbed.itemID, skill: rubbed.skill, quantity: rubbed.quantity,
                xpByLamp: rubbed.xpByLamp, levelBefore: rubbed.levelBefore, levelAfter: rubbed.levelAfter,
                bag: rubbed.bag, duplicate: true))
        }
    }

    @Test("A mix uses its ingredients once and makes one shake; the retry repeats the result as a duplicate")
    func mixing() async throws {
        let server = try Server()
        defer { server.deleteFiles() }
        try await server.give("creatine_salts", 2)
        try await server.give("whey_shake", 2)

        let sent = try await sendThreeTimes(
            PhoneRequest(.post, "/bag/mix", ItemMixRequest(
                requestID: "22222222-2222-4222-8222-222222222222", firstItemID: "creatine_salts",
                secondItemID: "whey_shake")),
            to: server)

        let mixed = try sent.lost.decoded(as: ItemMixResponse.self)
        #expect(sent.after.bag == [
            ItemStack(itemID: "creatine_salts", quantity: 1), ItemStack(itemID: "whey_shake", quantity: 1),
            ItemStack(itemID: "creatine_shake", quantity: 1)
        ])
        #expect(mixed.output == ItemStack(itemID: "creatine_shake", quantity: 1) && !mixed.duplicate)

        for answer in [sent.retry, sent.afterRestart] {
            #expect(answer.status == .ok)
            #expect(try answer.decoded(as: ItemMixResponse.self) == ItemMixResponse(
                bag: mixed.bag, recipeID: mixed.recipeID, output: mixed.output, message: mixed.message, duplicate: true))
        }
    }

    @Test("A shake is drunk once and leaves one boost waiting; the retry repeats the answer as a duplicate")
    func drinking() async throws {
        let server = try Server()
        defer { server.deleteFiles() }
        try await server.give("creatine_shake", 3)

        let sent = try await sendThreeTimes(
            PhoneRequest(.post, "/bag/drink", ItemDrinkRequest(
                requestID: "33333333-3333-4333-8333-333333333333", itemID: "creatine_shake")),
            to: server)

        let drunk = try sent.lost.decoded(as: ItemDrinkResponse.self)
        #expect(sent.after.bag == [ItemStack(itemID: "creatine_shake", quantity: 2)])
        #expect(sent.after.totals == sent.before.totals)
        #expect(drunk.itemID == "creatine_shake" && !drunk.duplicate)

        for answer in [sent.retry, sent.afterRestart] {
            #expect(answer.status == .ok)
            #expect(try answer.decoded(as: ItemDrinkResponse.self) == ItemDrinkResponse(
                bag: drunk.bag, itemID: drunk.itemID, message: drunk.message, duplicate: true))
        }
    }

    // MARK: Sending a request, losing its answer and sending it again

    private struct PhoneRequest: Sendable {
        let method: HTTPRequest.Method
        let uri: String
        let body: ByteBuffer?

        init(_ method: HTTPRequest.Method, _ uri: String) {
            self.method = method
            self.uri = uri
            body = nil
        }

        init<Body: Encodable>(_ method: HTTPRequest.Method, _ uri: String, _ body: Body) throws {
            self.method = method
            self.uri = uri
            self.body = ByteBuffer(data: try APIJSONCoding.encode(body))
        }
    }

    private struct Answer: Sendable, Equatable {
        let status: HTTPResponse.Status
        let body: Data

        func decoded<Value: Decodable>(as type: Value.Type) throws -> Value {
            try APIJSONCoding.decode(type, from: body)
        }

        func errorCode() throws -> String {
            struct ErrorBody: Decodable {
                struct Detail: Decodable { let code: String }
                let error: Detail
            }
            return try decoded(as: ErrorBody.self).error.code
        }
    }

    /// Everything a repeat could double or lose, as the app reads it: the
    /// bag, what is worn by slot, the pile, Move Points and position, loot,
    /// the compendium's counts and XP.
    private struct Holdings: Sendable, Equatable {
        let bag: Set<ItemStack>
        let worn: [String: String]
        let pile: PilePayload
        let journey: JourneyStatePayload
        let loot: SessionDropsPayload
        let records: [SpeciesRecordCounts]
        let totals: [SkillTotals]
    }

    private struct Attempts {
        let before: Holdings
        let lost: Answer
        let after: Holdings
        let retry: Answer
        let afterRestart: Answer
    }

    /// `rewriting` names the tables a repeat may write to without changing
    /// anything the player holds.
    private func sendThreeTimes(
        _ request: PhoneRequest, to server: Server, rewriting: Set<String> = []
    ) async throws -> Attempts {
        let before = try await server.holdings()
        let lost = try await server.answer(to: request, at: Self.start)
        let after = try await server.holdings()
        let rows = try await server.everyRow()
        #expect(after != before, "the first attempt must have done something")

        let retry = try await server.answer(to: request, at: Self.start.addingTimeInterval(30))
        #expect(try await server.holdings() == after)
        #expect(try await server.tablesChanged(since: rows).isSubset(of: rewriting))

        let restarted = try server.restarted()
        let afterRestart = try await restarted.answer(to: request, at: Self.start.addingTimeInterval(300))
        #expect(try await restarted.holdings() == after)
        #expect(try await restarted.tablesChanged(since: rows).isSubset(of: rewriting))
        return Attempts(before: before, lost: lost, after: after, retry: retry, afterRestart: afterRestart)
    }

    /// The real stores behind the real routes, over one database file.
    private struct Server: Sendable {
        let path: String
        let database: IronroadDatabase

        init(path: String = NSTemporaryDirectory() + "lost-answer-\(UUID().uuidString).sqlite") throws {
            self.path = path
            database = try IronroadDatabase(path: path)
        }

        /// A new process over the same file, as after a crash or a deploy.
        func restarted() throws -> Server {
            try database.writer.close()
            return try Server(path: path)
        }

        func deleteFiles() {
            for suffix in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: path + suffix) }
        }

        var fights: SQLiteFightStore {
            SQLiteFightStore(database: database, equipment: SQLiteEquipmentStore(database: database))
        }

        func answer(to request: PhoneRequest, at date: Date) async throws -> Answer {
            let ingest = WebhookIngestService(
                authenticator: WebhookAuthenticator(expectedHeader: "secret"), ledger: InMemoryIngestLedger(),
                processor: NoProcessor(), archive: InMemoryRawBodyArchive(), runner: ImmediateBackgroundRunner())
            let router = WebhookRouter.build(
                ingest: ingest, webhookPath: "/webhooks/hevy", xpStore: SQLiteSkillXPStore(database: database),
                readAPIKey: "read", appWriteAPIKey: "write",
                sessionDrops: SQLiteSessionDropStore(database: database),
                fights: fights, bag: fights,
                mixing: SQLiteItemMixStore(database: database), mixingEnabled: true,
                mixingWorkoutItemIDs: ["creatine_salts", "whey_shake", "whey_lump"],
                drinking: SQLiteItemDrinkStore(database: database),
                lamps: SQLiteLampStore(database: database), journey: SQLiteJourneyStore(database: database),
                now: { date })
            return try await Application(router: router).test(.router) { client in
                try await client.execute(
                    uri: request.uri, method: request.method,
                    headers: [.authorization: "write", .contentType: "application/json"], body: request.body
                ) { Answer(status: $0.status, body: Data($0.body.readableBytesView)) }
            }
        }

        static func wornItems(_ bag: BagPayload) -> [String: String] {
            Dictionary(uniqueKeysWithValues: bag.worn.map { ($0.slot, $0.itemID) })
        }

        func holdings() async throws -> Holdings {
            let bag = try await fights.bag(for: .owner)
            return Holdings(
                bag: Set(bag.stacks),
                worn: Self.wornItems(bag),
                pile: try await fights.pile(at: LostAnswerRetryTests.start, for: .owner),
                journey: try await SQLiteJourneyStore(database: database).state(for: .owner),
                loot: try await SQLiteSessionDropStore(database: database).list(for: .owner),
                records: try await fights.records(for: .owner),
                totals: try await SQLiteSkillXPStore(database: database).totals(for: .owner))
        }

        func everyRow() async throws -> [String: [SQLiteTestRowSnapshot]] {
            try await database.writer.read { try SQLiteTestRowSnapshot.fetchEveryTable($0) }
        }

        func tablesChanged(since earlier: [String: [SQLiteTestRowSnapshot]]) async throws -> Set<String> {
            let now = try await everyRow()
            return Set(earlier.keys).union(now.keys).filter { earlier[$0] != now[$0] }
        }

        func give(_ item: ItemID, _ quantity: Int) async throws {
            try await database.writer.write { db in
                try bagAdjust(db, item: item, by: quantity, at: LostAnswerRetryTests.start, for: .owner)
            }
        }

        /// One session of 50,000 chest XP, worth 50 Move Points, holding an
        /// unopened Lesser Lamp.
        func logWorkout() async throws {
            let ended = LostAnswerRetryTests.start.addingTimeInterval(-3_600)
            let debit = RecoveryEnergyWorkoutDebit(
                workoutID: "session", startedAt: ended.addingTimeInterval(-3_600), occurredAt: ended,
                title: "Session", cost: 20, formulaVersion: 1)
            let chest = [WorkoutXPAttributionPayload(skill: .chest, xp: 50_000)]
            let workout = WorkoutDetailPayload(
                id: "session", title: "Session", startedAt: ended.addingTimeInterval(-3_600), endedAt: ended,
                attributions: chest,
                exercises: [WorkoutExercisePayload(index: 0, title: "Exercise", templateID: "template", sets: [
                    WorkoutSetPayload(index: 0, type: "normal", weightKilograms: 100, repetitions: 5,
                                      distanceMetres: nil, durationSeconds: nil, rpe: nil, attributions: chest,
                                      isScored: true, message: nil)
                ])],
                detailsAvailable: true, detailMessage: nil, recoveryEnergyDebit: debit)
            _ = try await SQLiteWorkoutScoreStore(
                database: database, now: { ended }, user: .owner, pilotDropRoll: { 0.999 }
            ).commit(
                workoutID: "session", xpBySkill: [.chest: 50_000], kind: .earned, occurredAt: ended,
                rollingBests: [:], workout: workout, recoveryEnergyDebit: debit, equipmentDrops: [], petRolls: [:],
                sessionDrops: [SessionDropRoll(itemID: "lamp_lesser", quantity: 1, roll: 0, chance: 0.2)],
                clueScrollRoll: nil, clueScrollChance: nil, scoringVersion: ScoringVersion.v1.id,
                attribution: [:], unitRolls: [])
        }
    }

    private struct NoProcessor: WorkoutProcessor {
        func process(workoutID: String) async throws {}
    }
}
