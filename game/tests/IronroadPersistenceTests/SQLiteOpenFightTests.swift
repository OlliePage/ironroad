import Foundation
import GRDB
import Hummingbird
import HummingbirdTesting
import IronroadCore
import IronroadServer
import Testing

@testable import IronroadPersistence

/// `fi-open-fight-kept`: every play of an open fight is kept as it is made, so
/// that nobody who is losing begins again on another device, and a fight left
/// open for seven days is lost.
@Suite("An open fight is kept as it is played")
struct SQLiteOpenFightTests {
    private typealias Played = SQLiteFightStoreTests

    private static let opened = Date(timeIntervalSince1970: 1_788_270_000)
    private static func day(_ days: Double) -> Date { opened.addingTimeInterval(days * 86_400) }

    private let fights: SQLiteFightStore

    init() throws {
        fights = try Played.makeStore()
    }

    @Test("Another device takes the fight up where it was, and it ends as it would have without the break")
    func anotherDevice() async throws {
        let ticket = try await open(level: 50)
        #expect(ticket.plays.isEmpty && ticket.lostAt == Self.day(7))
        let whole = try Played.play(ticket)
        let half = Array(whole.plays.prefix(whole.plays.count / 2))
        #expect(try await keep(half, of: ticket) == .kept(half))

        let resumed = try #require(try await fights.openEncounter(for: .owner))
        #expect(resumed.input == ticket.input && resumed.plays == half && resumed.lostAt == ticket.lostAt)
        var state = try FightState(input: resumed.input, replaying: resumed.plays)
        try Played.fightOn(&state)
        #expect(state.plays == whole.plays && state.outcome == whole.log.outcome)
        #expect(try await keep(state.plays, of: ticket) == .kept(whole.plays))
        guard case .accepted = try await submit(state.plays, of: ticket, whole.log) else {
            Issue.record("the end was refused"); return
        }
    }

    @Test("Plays that came before, came late or part from the server's change nothing, and hear what it holds")
    func onceAndInOrder() async throws {
        let ticket = try await open(level: 50)
        let plays = try Played.play(ticket).plays
        let kept = Array(plays.prefix(3))
        try #require(kept.first != .endTurn)
        #expect(try await keep(kept, of: ticket) == .kept(kept))
        let before = try await everyRow()

        for sent in [kept, Array(plays.prefix(1)), [], [.endTurn, .endTurn, .endTurn, .endTurn], [.endTurn] + plays] {
            #expect(try await keep(sent, of: ticket) == .kept(kept))
        }
        #expect(try await everyRow() == before)
    }

    @Test("The end is refused until every play before it is kept")
    func noEndWithTurnsMissing() async throws {
        let ticket = try await open()
        let whole = try Played.play(ticket)
        for held in [0, 1, whole.plays.count - 1] {
            #expect(try await keep(Array(whole.plays.prefix(held)), of: ticket) == .kept(Array(whole.plays.prefix(held))))
            #expect(try await submit(whole.plays, of: ticket, whole.log) == .rejected(.turnsMissing), "\(held)")
        }
        // Nor may the end leave out a play the server knows.
        #expect(try await submit([.run], of: ticket, whole.log) == .rejected(.turnsMissing))
        #expect(try await fights.hasOpenFight(for: .owner) == true)

        _ = try await keep(whole.plays, of: ticket)
        guard case .accepted = try await submit(whole.plays, of: ticket, whole.log) else {
            Issue.record("the end was refused"); return
        }
    }

    @Test("What is eaten leaves the bag as it is eaten, and once")
    func foodIsEatenOnce() async throws {
        try await giveBread()
        let ticket = try await open()
        let eaten: [FightPlay] = [.play(.eat("bread"))]
        for _ in 1...2 {
            #expect(try await keep(eaten, of: ticket) == .kept(eaten))
            #expect(try await bread() == 5)
        }
        // More than the bag has now is no play at all.
        try await fights.database.writer.write { db in
            try bagAdjust(db, item: "bread", by: -5, at: Self.opened, for: .owner)
        }
        #expect(try await keep(eaten + [.endTurn, .play(.eat("bread"))], of: ticket) == .rejected(.invalidPlays))
        #expect(try await fights.openEncounter(for: .owner)?.plays == eaten)
    }

    @Test("A fight left open for seven days is lost in full, on the day it was lost and only once")
    func lostAfterSevenDays() async throws {
        try await giveBread()
        let ticket = try await open("reeve", level: 1)
        try await fights.loseFightLeftOpen(at: Self.day(7).addingTimeInterval(-1), for: .owner)
        #expect(try await fights.hasOpenFight(for: .owner) == true)

        try await fights.loseFightLeftOpen(at: Self.day(9), for: .owner)
        #expect(try await fights.openEncounter(for: .owner) == nil)
        #expect(try await bread() == 3)
        let pile = try await fights.pile(at: Self.day(7), for: .owner)
        #expect(pile.fightID == ticket.fightID && pile.droppedAt == Self.day(7))
        #expect(pile.remaining == [ItemStack(itemID: "bread", quantity: 3)])
        let record = try #require(try await fights.records(for: .owner).first)
        #expect(record.fought == 1 && record.killedYou == 1 && record.killed == 0)

        let before = try await everyRow()
        try await fights.loseFightLeftOpen(at: Self.day(20), for: .owner)
        #expect(try await everyRow() == before)
        // A phone that was away plays on in vain.
        #expect(try await keep([.endTurn], of: ticket) == .rejected(.alreadySubmitted))
    }

    private struct NoProcessor: WorkoutProcessor {
        func process(workoutID: String) async throws {}
    }

    @Test("Opening the bag or selling settles only the caller’s expired fight before counting stock",
          arguments: ["/bag", "/shop/sell"])
    func inventoryAfterAbsence(firstRoute: String) async throws {
        // A hard-coded owner would settle the wrong fight, even on a valid request.
        let player = try UserID("second-player")
        try await giveBread(to: player)
        let mine = try await open("reeve", level: 1, for: player)
        let ownerFight = try await open()
        let keys = AppAuthenticator(readAPIKey: "read", appWriteAPIKey: "write", notificationWriteAPIKey: nil)
        let ingest = WebhookIngestService(
            authenticator: WebhookAuthenticator(expectedHeader: "fixture"),
            ledger: InMemoryIngestLedger(), processor: NoProcessor(),
            archive: InMemoryRawBodyArchive(), runner: ImmediateBackgroundRunner())
        let router = WebhookRouter.build(
            ingest: ingest, webhookPath: "/hook", xpStore: InMemorySkillXPStore(),
            readAPIKey: nil, callers: SharedKeyCallers(authenticator: keys, user: player),
            fights: fights, bag: fights,
            shop: SQLiteShopStore(database: fights.database, isOpen: true), now: { Self.day(9) })
        let price = try #require(KineticsPrices.sell("bread"))
        try await Application(router: router).test(.router) { client in
            func sell(_ id: String, expecting status: HTTPResponse.Status) async throws -> ByteBuffer {
                let sale = ShopTransactionRequest(transactionID: id, itemID: "bread", quantity: 1, thousandths: price)
                return try await client.execute(
                    uri: "/shop/sell", method: .post, headers: [.authorization: "write"],
                    body: ByteBuffer(bytes: APIJSONCoding.encode(sale))
                ) { response in
                    #expect(response.status == status)
                    return response.body
                }
            }

            _ = try await sell("bad", expecting: .badRequest)
            #expect(try await fights.hasOpenFight(for: player) == true)
            #expect(try await bread(for: player) == 6)
            // The loss puts three of the six loaves on the pile before the first valid request.
            if firstRoute == "/bag" {
                try await client.execute(uri: "/bag", method: .get, headers: [.authorization: "read"]) { response in
                    #expect(response.status == .ok)
                    let bag = try APIJSONCoding.decode(BagPayload.self, from: Data(response.body.readableBytesView))
                    #expect(bag.stacks.first { $0.itemID == "bread" }?.quantity == 3)
                }
            } else {
                let body = try await sell("shop-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2", expecting: .ok)
                let sale = try APIJSONCoding.decode(ShopTransactionResponse.self, from: Data(body.readableBytesView))
                #expect(sale.bag.stacks.first { $0.itemID == "bread" }?.quantity == 2)
            }
        }
        let pile = try await fights.pile(at: Self.day(7), for: player)
        #expect(pile.fightID == mine.fightID && pile.remaining == [ItemStack(itemID: "bread", quantity: 3)])
        #expect(try await fights.openEncounter(for: .owner) == ownerFight)
    }

    @Test("A fight left open wears the gear it was fought in, as any other does")
    func leavingWearsGear() async throws {
        try await fights.database.writer.write { try bagAdjust($0, item: "wood_axe", by: 1, at: Self.opened, for: .owner) }
        _ = try await fights.wear(itemID: "wood_axe", slot: .weapon, levelsBySkill: Played.uniform(99), at: Self.opened, for: .owner)
        _ = try await open()
        for days in [8.0, 9] { try await fights.loseFightLeftOpen(at: Self.day(days), for: .owner) }
        #expect(try await fights.database.writer.read { try readGearUses(in: $0, for: .owner) } == ["wood_axe": 1])
    }

    @Test("A fight won and never sent is still won, and can still be sent")
    func aWinStaysAWin() async throws {
        let ticket = try await open()
        let win = try Played.play(ticket)
        guard case .won = win.log.outcome else { Issue.record("the fixture no longer wins"); return }
        _ = try await keep(win.plays, of: ticket)

        try await fights.loseFightLeftOpen(at: Self.day(8), for: .owner)
        #expect(try await fights.records(for: .owner).map(\.killed) == [1])
        #expect(try await fights.pile(at: Self.day(8), for: .owner) == .empty)
        guard case .accepted(let result) = try await submit(win.plays, of: ticket, win.log) else {
            Issue.record("the win was not answered"); return
        }
        #expect(result.leftOpen == nil)
    }

    @Test("A fight opened before there was such a day is never lost by leaving it")
    func openedBeforeTheRule() async throws {
        let ticket = try await open()
        try await fights.database.writer.write { try $0.execute(sql: "UPDATE fight SET lost_if_open_at = NULL") }
        try await fights.loseFightLeftOpen(at: Self.day(400), for: .owner)
        let still = try #require(try await fights.openEncounter(for: .owner))
        #expect(still.fightID == ticket.fightID && still.lostAt == nil)
    }

    @Test("Another player's open fight is neither lost nor played by this one")
    func anotherPlayer() async throws {
        let other = try UserID("second-player")
        let mine = try await open()
        let theirs = try await open(for: other)
        #expect(try await fights.keepPlays(fightID: theirs.fightID, plays: [.endTurn], at: Self.opened, for: .owner)
            == .rejected(.notFound))
        try await fights.loseFightLeftOpen(at: Self.day(8), for: .owner)
        #expect(try await fights.openEncounter(for: .owner) == nil)
        #expect(try await fights.openEncounter(for: other) == theirs)
        #expect(mine.fightID != theirs.fightID)
    }

    @Test("Plays that no longer read close nobody's road", arguments: ["not json", #"[{"play":{"_0":{"attack":{"_0":9}}}}]"#])
    func unreadablePlays(stored: String) async throws {
        let ticket = try await open()
        try await fights.database.writer.write { db in
            try db.execute(sql: "UPDATE fight SET open_plays_json = ?", arguments: [stored])
        }
        try await fights.loseFightLeftOpen(at: Self.day(8), for: .owner)
        #expect(try await fights.openEncounter(for: .owner) == nil)
        await #expect(throws: SQLiteFightStoreError.corruptRow(ticket.fightID)) { try await keep([.endTurn], of: ticket) }
        #expect(try await open().fightID != ticket.fightID)
        let reason = try await fights.database.writer.read {
            try String.fetchOne($0, sql: "SELECT abandoned_reason FROM fight WHERE id = ?", arguments: [ticket.fightID])
        }
        #expect(reason == "unreadable")
    }

    // MARK: Helpers

    private struct UnexpectedAnswer: Error { let answer: String }

    private func open(
        _ species: SpeciesID = "moor_bandit", level: Int = 99, for user: UserID = .owner
    ) async throws -> FightTicket {
        let opening = try await fights.open(
            speciesID: species, levelsBySkill: Played.uniform(level), seed: 8, at: Self.opened, for: user)
        guard case .opened(let ticket) = opening else { throw UnexpectedAnswer(answer: "\(opening)") }
        return ticket
    }

    private func keep(_ plays: [FightPlay], of ticket: FightTicket) async throws -> FightKeeping {
        try await fights.keepPlays(fightID: ticket.fightID, plays: plays, at: Self.opened, for: .owner)
    }

    private func submit(_ plays: [FightPlay], of ticket: FightTicket, _ log: FightLog) async throws -> FightSubmission {
        try await fights.submit(fightID: ticket.fightID, plays: plays, fingerprint: try log.fingerprint(),
                                at: Self.opened, for: .owner)
    }

    private func giveBread(to user: UserID = .owner) async throws {
        try await fights.database.writer.write { db in
            try bagAdjust(db, item: "bread", by: 6, at: Self.opened, for: user)
        }
    }

    private func bread(for user: UserID = .owner) async throws -> Int? {
        try await fights.bag(for: user).stacks.first { $0.itemID == "bread" }?.quantity
    }

    private func everyRow() async throws -> [String: [SQLiteTestRowSnapshot]] {
        try await fights.database.writer.read { try SQLiteTestRowSnapshot.fetchEveryTable($0) }
    }
}
