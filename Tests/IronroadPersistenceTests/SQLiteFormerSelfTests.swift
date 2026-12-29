import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing

@testable import IronroadPersistence

/// `fi-former-self`: the traveller of 90 days ago waits on the last leg before
/// the boss, wearing what was worn then, whether the player has grown or not.
@Suite("A former self on the road")
struct SQLiteFormerSelfTests {
    /// 1 May 2027. Ninety days earlier is 31 January.
    private static let walked = Date(timeIntervalSince1970: 1_809_172_800)
    private static func day(_ days: Double) -> Date { walked.addingTimeInterval(days * 86_400) }
    private static let leg = 10

    private struct UnexpectedAnswer: Error { let answer: String }

    private let database: IronroadDatabase
    private let journey: SQLiteJourneyStore
    private let fights: SQLiteFightStore

    init() throws {
        database = try IronroadDatabase.inMemory()
        journey = SQLiteJourneyStore(database: database, bodyMassResolver: { _, _, _ in 90 })
        fights = SQLiteFightStore(database: database, equipment: SQLiteEquipmentStore(database: database),
                                  bodyMassResolver: { _, _, _ in 90 })
    }

    @Test("It is met in what was worn then, with the levels held then")
    func met() async throws {
        try await grow()
        try await dress()
        let arrival = try await walk(to: Self.leg, ordinal: 1, at: 0)
        #expect(arrival.arrivals.first { $0.leg == Self.leg }?.wildSpeciesID == "former_self")
        #expect(arrival.arrivals.filter { $0.wildSpeciesID == "former_self" }.count == 1)
        // A phone whose answer was lost reads the same.
        let read = try await journey.state(for: .owner).recentEncounters ?? []
        #expect(read.contains(JourneyRecentEncounterPayload(leg: Self.leg, speciesID: "former_self", spendOrdinal: 1)))

        let ticket = try await openedTicket(at: 1)
        let former = try #require(ticket.input.formerSelf)
        #expect(former.weapon == "iron_maul", "not the blade put on since")
        #expect(former.armourDefence == ItemCatalog.item("chain_hauberk")?.defence)
        #expect(former.totalLevel < former.totalLevelNow)
        // Only Endurance has ever been fed, so it says which level is which.
        let endurance = former.totalLevel - (Skill.allCases.count - 1)
        #expect(former.character == CombatStatistics.project(
            levelsBySkill: [.endurance: endurance], weapon: "iron_maul", bodyMassKilograms: 90))
        #expect(ticket.species == former.species(rules: .default))
        // It is drawn as it was too: that day's hauberk and that day's body.
        #expect(former.armour == ["body": "chain_hauberk"])
        #expect(former.kit == ["chain_hauberk", "iron_maul"])
        #expect(former.levels?["endurance"] == endurance)
        #expect(former.body == AvatarChannels(levels: [.endurance: endurance]))

        // The card before it says the same, and a closed app resumes the same fight.
        let card = try await fights.preview(
            speciesID: "former_self", levelsBySkill: SQLiteFightStoreTests.uniform(99), for: .owner)
        #expect(card?.formerSelf == former && card?.species == ticket.species)
        #expect(try await fights.openEncounter(for: .owner) == ticket)
    }

    /// Why there is nobody there. Each differs from `met` in one thing.
    enum Absence: CaseIterable, Sendable {
        case tooNew, gearUnknown, stoppedShort
    }

    @Test("Nobody is there for a player who is too new, dressed before the record or stopped short",
          arguments: Absence.allCases)
    func nobody(because absence: Absence) async throws {
        // Sixty days sooner, the day 90 days before the walk comes before the record.
        let shift: Double = absence == .gearUnknown ? -60 : 0
        if absence != .tooNew { try await award("then", xp: 20_000, at: shift - 91) }
        try await award("since", xp: 40_000, at: shift - 1)
        let leg = absence == .stoppedShort ? Self.leg - 1 : Self.leg
        let arrival = try await walk(to: leg, ordinal: 1, at: shift)
        #expect(!arrival.arrivals.contains { $0.wildSpeciesID == "former_self" })
        #expect(try await open(at: shift + 1) == .unknownSpecies)
        #expect(try await fights.preview(
            speciesID: "former_self", levelsBySkill: SQLiteFightStoreTests.uniform(99), for: .owner) == nil)
        #expect(try await SQLiteFightStoreTests.fightRowCount(fights) == 0)
    }

    /// Endurance is fed 91 days before the walk and never again, so it has only
    /// faded since. Ollie, 28 December 2026: "If you're weaker than you were 90
    /// days ago, then you should be shown that."
    @Test("A weaker player meets it too, at its full strength; losing costs what any boss does, and it stands on the road again")
    func weaker() async throws {
        try await award("then", xp: 20_000, at: -91)
        try await database.writer.write { db in
            for item: ItemID in ["iron_maul", "chain_hauberk", "quarry_blade", "stew", "bread"] {
                try bagAdjust(db, item: item, by: 1, at: Self.day(-1), for: .owner)
            }
        }
        let met = try await walk(to: Self.leg, ordinal: 1, at: 0)
        #expect(met.arrivals.last?.wildSpeciesID == "former_self")
        let ticket = try await openedTicket(level: 1, at: 1)
        let former = try #require(ticket.input.formerSelf)
        #expect(former.totalLevelNow < former.totalLevel)
        #expect(former.character.defence > ticket.input.character.defence)
        #expect(ticket.species == former.species(rules: .default))

        let bag = try await fights.bag(for: .owner).stacks
        let cost = DeathResolver.resolve(bag: bag, protectItem: false)
        let result = try await lose(ticket, at: 1)
        #expect(result.kept == cost.kept && result.dropped == cost.dropped && !cost.dropped.isEmpty)
        #expect(result.formerSelfLeg == Self.leg)
        #expect(try await fights.formerSelves(for: .owner) == [FormerSelfRecordPayload(
            ending: .lost, totalLevel: former.totalLevel, totalLevelNow: former.totalLevelNow, date: Self.day(1))])

        // The second try is against the one of a day later, and no easier.
        let again = try await walk(to: Self.leg, ordinal: 2, at: 2)
        #expect(again.arrivals.map(\.wildSpeciesID) == ["former_self"])
        let second = try await openedTicket(level: 1, at: 3)
        #expect(second.input.formerSelf?.character == former.character)
        #expect(second.species == ticket.species)
        #expect(try await fights.formerSelves(for: .owner).count == 1, "a fight still open has no ending")
    }

    @Test("Beaten once in a region it stays beaten, and the bestiary keeps the one walked past before it")
    func onceBeaten() async throws {
        try await grow()
        try await walk(to: Self.leg, ordinal: 1, at: 0)
        try await knockOut(at: 1)
        let again = try await walk(to: Self.leg, ordinal: 2, at: 2)
        #expect(again.arrivals.map(\.wildSpeciesID) == ["former_self"])

        let ticket = try await openedTicket(at: 3)
        try await finish(ticket, at: 3)
        let former = try #require(ticket.input.formerSelf)
        let records = try await fights.formerSelves(for: .owner)
        #expect(records.map(\.ending) == [.walkedPast, .won])
        #expect(records.map(\.date) == [Self.day(0), Self.day(3)])
        #expect(records.last?.totalLevel == former.totalLevel && records.last?.totalLevelNow == former.totalLevelNow)
        #expect(try await fights.formerSelves(for: try UserID("friend")).isEmpty)
        #expect(try await open(at: 4) == .bossDefeated)
        // Fought out, it is not met again on the walk that met it.
        let left = try await journey.state(for: .owner).recentEncounters ?? []
        #expect(!left.contains { $0.speciesID == "former_self" })

        try await knockOut(at: 5)
        let past = try await walk(to: Self.leg, ordinal: 3, at: 6)
        #expect(!past.arrivals.contains { $0.wildSpeciesID == "former_self" })
        #expect(try await open(at: 7) == .bossDefeated)
        // It was never the region's own boss.
        #expect(try await journey.state(for: .owner).bossDefeated == false)
    }

    @Test("Walked past, it is written down as the next walk sets off, and stands on the next leg that can hold it")
    func walkedPast() async throws {
        let road = Journey.Constants(
            regionLegCounts: ["lowlands": 12, "next": 6],
            regionNodeKinds: [
                "lowlands": Journey.Constants.default.regionNodeKinds["lowlands"] ?? [:],
                "next": [0: .waypoint, 1: .den, 2: .waypoint, 3: .waypoint, 4: .waypoint, 5: .boss]
            ]
        )
        let journey = SQLiteJourneyStore(database: database, constants: road, bodyMassResolver: { _, _, _ in 90 })
        try await grow()
        func walk(_ regionID: String, to leg: Int, ordinal: Int64, at days: Double) async throws -> [Int] {
            let answer = try await journey.spend(
                regionID: regionID, toLeg: leg, ordinal: ordinal, at: Self.day(days), for: .owner)
            guard case .spent(let arrived) = answer else { throw UnexpectedAnswer(answer: "\(answer)") }
            return arrived.arrivals.filter { $0.wildSpeciesID == "former_self" }.map(\.leg)
        }
        #expect(try await walk("lowlands", to: Self.leg, ordinal: 1, at: 0) == [Self.leg])
        #expect(try await fights.formerSelves(for: .owner).isEmpty, "it can still be fought")

        // On to the boss, where nothing else can stand.
        #expect(try await walk("lowlands", to: 11, ordinal: 2, at: 1) == [])
        let records = try await fights.formerSelves(for: .owner)
        #expect(records.map(\.ending) == [.walkedPast] && records.first?.date == Self.day(0))
        #expect(try await fights.hasOpenFight(for: .owner) == false)
        #expect(try await fights.records(for: .owner).allSatisfy { $0.fought == 0 }, "it is no fight fought")
        #expect(try await open(at: 1.5) == .unknownSpecies)

        // Not on the last leg of the next region, where a new one would wait,
        // but on the first that can hold it; and then on the one after that.
        #expect(try await walk("next", to: 2, ordinal: 3, at: 2) == [2])
        #expect(try await walk("next", to: 4, ordinal: 4, at: 3) == [3])
        #expect(try await fights.formerSelves(for: .owner).map(\.ending) == [.walkedPast, .walkedPast])
    }

    @Test("Meeting it writes nothing, and beating it pays no XP and no loot")
    func paysNothing() async throws {
        try await grow()
        try await walk(to: Self.leg, ordinal: 1, at: 0)
        #expect(try await SQLiteFightStoreTests.fightRowCount(fights) == 0)
        let before = try await ledgers()
        try await finish(try await openedTicket(at: 1), at: 1)
        #expect(try await ledgers() == before)
    }

    // MARK: Fixtures

    /// Endurance 91 days ago, and three times as much of it the day before the walk.
    private func grow() async throws {
        try await award("then", xp: 20_000, at: -91)
        try await award("since", xp: 40_000, at: -1)
    }

    /// The maul and the hauberk before the day it looks back to, and a blade
    /// and no armour since.
    private func dress() async throws {
        try await database.writer.write { db in
            for item: ItemID in ["iron_maul", "chain_hauberk", "quarry_blade"] {
                try bagAdjust(db, item: item, by: 1, at: Self.day(-100), for: .owner)
            }
        }
        let changes: [(ItemID?, WornSlot, Double)] = [
            ("iron_maul", .weapon, -99), ("chain_hauberk", .body, -99), ("quarry_blade", .weapon, -40), (nil, .body, -40)
        ]
        for (item, slot, days) in changes {
            let answer = try await fights.wear(itemID: item, slot: slot, levelsBySkill: SQLiteFightStoreTests.uniform(99),
                                               at: Self.day(days), for: .owner)
            guard case .updated = answer else { throw UnexpectedAnswer(answer: "\(answer)") }
        }
    }

    private func award(_ id: String, xp: Double, at days: Double) async throws {
        let source = try #require(DerivedAwardSources.source(id: "healthkit.workout.endurance"))
        let answer = try await SQLiteDerivedAwardStore(
            database: database, dropRoll: { 0.999 }, gearRoll: { _ in 0.999 }, pilotDropRoll: { 0.999 }
        ).record(
            DerivedAwardRequest(awardID: "derived-\(id)", source: source.id, skill: .endurance, xp: xp,
                                occurredAt: Self.day(days), formulaVersion: 1),
            source: source, receivedAt: Self.day(days), for: .owner)
        guard case .recorded = answer else { throw UnexpectedAnswer(answer: "\(answer)") }
    }

    @discardableResult
    private func walk(to leg: Int, ordinal: Int64, at days: Double) async throws -> JourneySpendResponsePayload {
        let answer = try await journey.spend(
            regionID: "lowlands", toLeg: leg, ordinal: ordinal, at: Self.day(days), for: .owner)
        guard case .spent(let arrived) = answer else { throw UnexpectedAnswer(answer: "\(answer)") }
        return arrived
    }

    private func open(_ species: SpeciesID = "former_self", level: Int = 99, at days: Double) async throws -> FightOpening {
        try await fights.open(speciesID: species, levelsBySkill: SQLiteFightStoreTests.uniform(level), seed: 8,
                              at: Self.day(days), for: .owner)
    }

    private func openedTicket(
        _ species: SpeciesID = "former_self", level: Int = 99, at days: Double
    ) async throws -> FightTicket {
        let opening = try await open(species, level: level, at: days)
        guard case .opened(let ticket) = opening else { throw UnexpectedAnswer(answer: "\(opening)") }
        return ticket
    }

    private func finish(_ ticket: FightTicket, as ending: String = "won", at days: Double) async throws {
        var state = try FightState(input: ticket.input)
        try SQLiteFightStoreTests.fightOn(&state)
        let log = try FightEngine.run(input: ticket.input, plays: state.plays)
        let submission = try await fights.finish(fightID: ticket.fightID, plays: state.plays,
                                                 fingerprint: try log.fingerprint(), at: Self.day(days), for: .owner)
        guard case .accepted = submission else { throw UnexpectedAnswer(answer: "\(submission)") }
        let outcome = try await database.writer.read {
            try String.fetchOne($0, sql: "SELECT outcome FROM fight WHERE id = ?", arguments: [ticket.fightID])
        }
        #expect(outcome == ending)
    }

    /// The player never lifts a hand, so there is only one way it can end.
    private func lose(_ ticket: FightTicket, at days: Double) async throws -> FightResultPayload {
        var state = try FightState(input: ticket.input)
        while !state.isOver { try state.apply(.endTurn) }
        #expect(state.outcome == .knockedOut)
        let log = try FightEngine.run(input: ticket.input, plays: state.plays)
        let submission = try await fights.finish(fightID: ticket.fightID, plays: state.plays,
                                                 fingerprint: try log.fingerprint(), at: Self.day(days), for: .owner)
        guard case .accepted(let result) = submission else { throw UnexpectedAnswer(answer: "\(submission)") }
        return result
    }

    /// A real fight nobody survives at level 1: back to the campfire on leg 9.
    private func knockOut(at days: Double) async throws {
        try await finish(try await openedTicket("reeve", level: 1, at: days), as: "knocked_out", at: days)
    }

    /// Every row but the fight's own.
    private func ledgers() async throws -> [String: [SQLiteTestRowSnapshot]] {
        let rows = try await database.writer.read { try SQLiteTestRowSnapshot.fetchEveryTable($0) }
        return rows.filter { $0.key != "fight" && $0.key != "sqlite_sequence" }
    }
}
