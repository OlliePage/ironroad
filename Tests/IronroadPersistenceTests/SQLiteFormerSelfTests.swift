import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing

@testable import IronroadPersistence

/// `fi-former-self`: the traveller of 90 days ago waits on the last leg before
/// the boss, wearing what was worn then, for a player who has grown since.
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

        // The card before it says the same, and a closed app resumes the same fight.
        let card = try await fights.preview(
            speciesID: "former_self", levelsBySkill: SQLiteFightStoreTests.uniform(99), for: .owner)
        #expect(card?.formerSelf == former && card?.species == ticket.species)
        #expect(try await fights.openEncounter(for: .owner) == ticket)
    }

    /// Why there is nobody there. Each differs from `met` in one thing.
    enum Absence: CaseIterable, Sendable {
        case nothingGained, tooNew, gearUnknown, stoppedShort
    }

    @Test("Nobody is there for a player who has not grown, is too new, dressed before the record or stopped short",
          arguments: Absence.allCases)
    func nobody(because absence: Absence) async throws {
        // Sixty days sooner, the day 90 days before the walk comes before the record.
        let shift: Double = absence == .gearUnknown ? -60 : 0
        if absence != .tooNew { try await award("then", xp: 20_000, at: shift - 91) }
        // With nothing fed since, Endurance has only faded. Enough here for the walk.
        if absence != .nothingGained { try await award("since", xp: 40_000, at: shift - 1) }
        let leg = absence == .stoppedShort ? Self.leg - 1 : Self.leg
        let arrival = try await walk(to: leg, ordinal: 1, at: shift)
        #expect(!arrival.arrivals.contains { $0.wildSpeciesID == "former_self" })
        #expect(try await open(at: shift + 1) == .unknownSpecies)
        #expect(try await fights.preview(
            speciesID: "former_self", levelsBySkill: SQLiteFightStoreTests.uniform(99), for: .owner) == nil)
        #expect(try await SQLiteFightStoreTests.fightRowCount(fights) == 0)
    }

    @Test("Lost to, it is there again on the way back; beaten once in a region, it stays beaten, and the margin is kept")
    func onceBeaten() async throws {
        try await grow()
        try await walk(to: Self.leg, ordinal: 1, at: 0)
        try await knockOut(at: 1)
        let again = try await walk(to: Self.leg, ordinal: 2, at: 2)
        #expect(again.arrivals.map(\.wildSpeciesID) == ["former_self"])

        let ticket = try await openedTicket(at: 3)
        try await finish(ticket, at: 3)
        let former = try #require(ticket.input.formerSelf)
        #expect(try await fights.formerSelves(for: .owner) == [FormerSelfRecordPayload(
            totalLevel: former.totalLevel, totalLevelNow: former.totalLevelNow, beatenAt: Self.day(3))])
        #expect(try await fights.formerSelves(for: try UserID("friend")).isEmpty)
        #expect(try await open(at: 4) == .bossDefeated)
        // The walk that met it still says so: that is what it met.
        #expect(try await journey.state(for: .owner).recentEncounters?.last?.speciesID == "former_self")

        try await knockOut(at: 5)
        let past = try await walk(to: Self.leg, ordinal: 3, at: 6)
        #expect(!past.arrivals.contains { $0.wildSpeciesID == "former_self" })
        #expect(try await open(at: 7) == .bossDefeated)
        // It was never the region's own boss.
        #expect(try await journey.state(for: .owner).bossDefeated == false)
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
        let submission = try await fights.submit(fightID: ticket.fightID, plays: state.plays,
                                                 fingerprint: try log.fingerprint(), at: Self.day(days), for: .owner)
        guard case .accepted = submission else { throw UnexpectedAnswer(answer: "\(submission)") }
        let outcome = try await database.writer.read {
            try String.fetchOne($0, sql: "SELECT outcome FROM fight WHERE id = ?", arguments: [ticket.fightID])
        }
        #expect(outcome == ending)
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
