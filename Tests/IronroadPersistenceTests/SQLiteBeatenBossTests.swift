import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing

@testable import IronroadPersistence

/// `fi-bosses`: a boss a player has beaten in a region cannot be fought there
/// again, and the journey says so. Nothing is stored for either: a win is read
/// from the fight log, and its region from the walk log.
@Suite("A beaten boss stays dead")
struct SQLiteBeatenBossTests {
    private typealias Ending = SQLiteFightStoreTests.Ending

    private static let start = Date(timeIntervalSince1970: 1_788_270_000)
    private static func minute(_ minutes: Double) -> Date { start.addingTimeInterval(minutes * 60) }

    private let database: IronroadDatabase
    private let fights: SQLiteFightStore
    private let journey: SQLiteJourneyStore

    init() throws {
        database = try IronroadDatabase.inMemory()
        fights = SQLiteFightStore(database: database, equipment: SQLiteEquipmentStore(database: database))
        journey = SQLiteJourneyStore(database: database)
    }

    @Test("A knock-out or a Flee changes nothing about a boss; the win after them ends it")
    func knockedOutThenFledThenWon() async throws {
        #expect(try await journey.state(for: .owner).bossDefeated == false)
        for (minute, ending) in [(0, .knockedOut), (10, .fled)] as [(Double, Ending)] {
            try await fight(to: ending, at: minute)
            #expect(try await journey.state(for: .owner).bossDefeated == false, "\(ending)")
        }
        try await fight(to: .won, at: 20)

        #expect(try await journey.state(for: .owner).bossDefeated == true)
        #expect(try await open(at: 30) == .bossDefeated)
        #expect(try await fights.openEncounter(for: .owner) == nil, "a refusal opens nothing")
        #expect(try await outcomes() == ["knocked_out", "fled", "won"])
    }

    @Test("One player's win leaves another player's boss standing")
    func winsAreScopedByPlayer() async throws {
        let other = try UserID("other-user")
        try await fight(to: .won, at: 0)

        #expect(try await journey.state(for: other).bossDefeated == false)
        try await fight(to: .won, at: 10, for: other)
        #expect(try await journey.state(for: other).bossDefeated == true)
        #expect(try await open(at: 20, for: other) == .bossDefeated)
    }

    @Test("Any other creature, and any other boss, can still be fought after a win")
    func onlyTheBeatenBossIsClosed() async throws {
        try await fight("moor_bandit", to: .won, at: 0)
        #expect(try await journey.state(for: .owner).bossDefeated == false, "a bandit is not the region's boss")
        try await fight("moor_bandit", to: .won, at: 10)
        try await fight(to: .won, at: 20)
        try await fight("moor_bandit", to: .won, at: 30)

        // An encounter still open is handed back before the boss is refused,
        // because it is the one the player has to finish.
        let warden = try await open("warden", at: 40)
        guard case .opened(let ticket) = warden else { Issue.record("expected the warden, got \(warden)"); return }
        #expect(try await open(at: 41) == .encounterOpen(ticket))
    }

    // MARK: Regions

    /// The Lowlands, and a second region whose road ends at the same boss.
    private static let twoRegions = Journey.Constants(
        regionLegCounts: ["lowlands": 12, "highlands": 24],
        regionBosses: ["lowlands": "anvil", "highlands": "anvil"]
    )

    @Test("The same boss in a second region is a boss of its own, and a fight counts where it was opened")
    func sameBossInTwoRegions() async throws {
        try await fundWalks()
        let lowlands = try await walk(to: 11, in: "lowlands", ordinal: 1, at: 0)
        #expect(lowlands.bossDefeated == false)

        // Opened in the Lowlands and won after walking on: the Lowlands' boss.
        let ticket = try await openedTicket(at: 1)
        #expect(try await walk(to: 12, in: "highlands", ordinal: 2, at: 2).bossDefeated == false)
        _ = try await submit(try Self.play(ticket, to: .won), at: 3)
        #expect(try await journey.state(for: .owner).bossDefeated == true)
        #expect(try await walk(to: 13, in: "highlands", ordinal: 3, at: 4).bossDefeated == false)

        // The Highlands' own Anvil still stands, and is beaten once as well.
        try await fight(to: .won, at: 5)
        #expect(try await walk(to: 14, in: "highlands", ordinal: 4, at: 20).bossDefeated == true)
        #expect(try await open(at: 21) == .bossDefeated)
    }

    @Test("A win in the second region, even at the moment of arriving there, leaves the first region's boss standing")
    func winElsewhereLeavesThisRegionsBoss() async throws {
        try await fundWalks()
        _ = try await walk(to: 1, in: "highlands", ordinal: 1, at: 0)
        try await fight(to: .won, at: 0)
        #expect(try await open(at: 10) == .bossDefeated)
        #expect(try await journey.state(for: .owner).bossDefeated == false)
    }

    // MARK: Fights opened before the win

    @Test("The encounter another device also holds ends with the win: only the winning plays hear the result")
    func sameEncounterOnTwoDevices() async throws {
        let ticket = try await openedTicket(at: 0)
        #expect(try await open(at: 1) == .encounterOpen(ticket), "a second device resumes; it opens nothing")
        let winning = try Self.play(ticket, to: .won)
        var hesitant = try FightState(input: ticket.input)
        try hesitant.apply(.endTurn)
        let late = try Self.finish(hesitant, of: ticket, as: .won)

        let first = try await submit(winning, at: 2)
        guard case .accepted(let result) = first else { Issue.record("expected acceptance, got \(first)"); return }
        #expect(try await submit(late, at: 3) == .rejected(.alreadySubmitted))
        #expect(try await submit(winning, at: 4) == first, "a lost answer is still answered")
        #expect(try await fights.bag(for: .owner) == result.bag, "the drops are paid once")
        #expect(try await open(at: 5) == .bossDefeated)
        #expect(try await outcomes() == ["won"])
    }

    @Test("A fight left open against a boss already beaten can still be finished, and none opens after it")
    func fightLeftOpenFromBeforeTheRule() async throws {
        let ticket = try await openedTicket(at: 10)
        // The log of a player who had already won, before results were kept
        // (v81) and before a beaten boss stayed dead.
        try await database.writer.write { db in
            try db.execute(sql: """
                INSERT INTO fight (user_id, species_id, seed, rules_version, input_json, opened_at,
                                   submitted_at, choices_json, outcome, fingerprint)
                SELECT user_id, species_id, seed, rules_version, input_json, opened_at - 600,
                       opened_at - 300, '[]', 'won', '0123456789abcdef'
                FROM fight WHERE id = ?
                """, arguments: [ticket.fightID])
        }
        #expect(try await journey.state(for: .owner).bossDefeated == true)
        #expect(try await open(at: 11) == .encounterOpen(ticket), "an encounter ends only by a win, a death or a Flee")

        guard case .accepted = try await submit(try Self.play(ticket, to: .won), at: 12) else {
            Issue.record("the fight should still be accepted"); return
        }
        #expect(try await open(at: 13) == .bossDefeated)
    }

    // MARK: Fixtures

    struct PlayedFight {
        let fightID: Int64
        let plays: [FightPlay]
        let fingerprint: String
    }

    /// Plays a ticket to `ending` as a phone would: attacking until it is
    /// over, after one attempt to flee when that is the ending wanted.
    static func play(_ ticket: FightTicket, to ending: SQLiteFightStoreTests.Ending) throws -> PlayedFight {
        var state = try FightState(input: ticket.input)
        if ending == .fled { try state.apply(.run) }
        return try finish(state, of: ticket, as: ending)
    }

    private static func finish(_ started: FightState, of ticket: FightTicket, as ending: Ending) throws -> PlayedFight {
        var state = started
        try SQLiteFightStoreTests.fightOn(&state)
        let log = try FightEngine.run(input: ticket.input, plays: state.plays)
        switch (ending, log.outcome) {
        case (.won, .won), (.knockedOut, .knockedOut), (.fled, .fled): break
        default: Issue.record("the fixture no longer ends as \(ending): \(log.outcome)")
        }
        return PlayedFight(fightID: ticket.fightID, plays: state.plays, fingerprint: try log.fingerprint())
    }

    private func open(
        _ species: SpeciesID = "anvil", level: Int = 99, at minute: Double, for user: UserID = .owner
    ) async throws -> FightOpening {
        try await fights.open(
            speciesID: species, levelsBySkill: SQLiteFightStoreTests.uniform(level), seed: 8,
            at: Self.minute(minute), for: user)
    }

    private func openedTicket(
        _ species: SpeciesID = "anvil", level: Int = 99, at minute: Double, for user: UserID = .owner
    ) async throws -> FightTicket {
        let opening = try await open(species, level: level, at: minute, for: user)
        guard case .opened(let ticket) = opening else {
            throw FixtureError(message: "expected \(species.rawValue) to open, got \(opening)")
        }
        return ticket
    }

    private func submit(_ fight: PlayedFight, at minute: Double, for user: UserID = .owner) async throws -> FightSubmission {
        try await fights.submit(
            fightID: fight.fightID, plays: fight.plays, fingerprint: fight.fingerprint, at: Self.minute(minute), for: user)
    }

    /// Opens a fight, plays it to `ending` and submits it a minute later.
    private func fight(
        _ species: SpeciesID = "anvil", to ending: Ending, at minute: Double, for user: UserID = .owner
    ) async throws {
        let ticket = try await openedTicket(species, level: ending == .knockedOut ? 1 : 99, at: minute, for: user)
        let answer = try await submit(try Self.play(ticket, to: ending), at: minute + 1, for: user)
        guard case .accepted = answer else { throw FixtureError(message: "expected acceptance, got \(answer)") }
    }

    private func outcomes() async throws -> [String?] {
        try await database.writer.read { try String?.fetchAll($0, sql: "SELECT outcome FROM fight ORDER BY id") }
    }

    private func walk(to leg: Int, in region: String, ordinal: Int64, at minute: Double) async throws -> JourneySpendResponsePayload {
        let answer = try await SQLiteJourneyStore(database: database, constants: Self.twoRegions).spend(
            regionID: region, toLeg: leg, ordinal: ordinal, at: Self.minute(minute), for: .owner)
        guard case .spent(let arrived) = answer else { throw FixtureError(message: "expected a walk, got \(answer)") }
        return arrived
    }

    /// One session worth 50 Move Points to the owner.
    private func fundWalks() async throws {
        let ended = Self.start.addingTimeInterval(-3_600)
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
        _ = try await SQLiteWorkoutScoreStore(database: database, now: { ended }, user: .owner, pilotDropRoll: { 0.999 }).commit(
            workoutID: "session", xpBySkill: [.chest: 50_000], kind: .earned, occurredAt: ended, rollingBests: [:],
            workout: workout, recoveryEnergyDebit: debit, equipmentDrops: [], petRolls: [:], sessionDrops: [],
            clueScrollRoll: nil, clueScrollChance: nil, scoringVersion: ScoringVersion.v1.id, attribution: [:], unitRolls: [])
    }

    private struct FixtureError: Error { let message: String }
}
