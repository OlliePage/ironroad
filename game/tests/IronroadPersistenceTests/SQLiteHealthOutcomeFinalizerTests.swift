import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing

@testable import IronroadPersistence

@Suite("Health outcome finaliser")
struct SQLiteHealthOutcomeFinalizerTests {
    private let occurredAt = Date(timeIntervalSince1970: 86_400 * 19_700)
    private let awardID = "derived-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2"

    @discardableResult
    private func finish(_ database: IronroadDatabase, number: Int = 1, endedAt: Date? = nil, receivedAt: Date, user: UserID = .owner,
                        finalizer: SQLiteWorkoutOutcomeFinalizer = SQLiteWorkoutOutcomeFinalizer()) async throws -> WorkoutOutcomePayload {
        let (id, at) = (HealthSessionTestSupport.eventID(number), endedAt ?? occurredAt)
        let award = number == 1 ? awardID : "derived-\(HealthSessionTestSupport.uuid(number).uuidString.lowercased())"
        return try await database.writer.write { db in
            let before = try readTotals(in: db, for: user)
            try HealthSessionTestSupport.insertLegacyAward(db, awardID: award, source: HealthSessionTestSupport.mindful,
                skill: .prayer, xp: 600, occurredAt: at, user: user)
            return try openAndFinishHealthOutcome(awardID: award, title: "Mindful minutes", occurredAt: at,
                receivedAt: receivedAt, beforeTotals: before, eventID: id,
                finalizer: finalizer, in: db, for: user)
        }
    }

    @Test("A Health session's result is finished from Apple Health with neutral Energy and no Energy rows")
    func opensAndFinishesHealthResult() async throws {
        let database = try IronroadDatabase.inMemory()
        let outcome = try await finish(database, receivedAt: occurredAt.addingTimeInterval(30))
        #expect(outcome.source == .healthKit)
        #expect(outcome.sourceWorkoutID == awardID && outcome.workoutID == awardID)
        #expect(outcome.workoutTitle == "Mindful minutes")
        #expect(outcome.schemaVersion == 2)
        #expect(outcome.energyXP == WorkoutOutcomeEnergyXP(status: .neutralUnavailable, tier: nil,
                                                           multiplierNumerator: 1, multiplierDenominator: 1))
        #expect(outcome.totalXP == 600)
        #expect(outcome.finalizedAt == occurredAt.addingTimeInterval(30))
        #expect(outcome.presentation.body == "Prayer is now level \(LevelCurve.level(forXP: 600)). 600 XP earned from Mindful minutes.")
        #expect(try await HealthSessionTestSupport.counts(database, tables: [
            "game_event", "event_receipt", "recovery_energy_workout_debit", "recovery_energy_xp_outcome"]) == [1, 1, 0, 0])
    }

    /// A walk whose result finds Chest a level lower than it was.
    private func walk(_ database: IronroadDatabase, xp: Double, receivedAt: Date,
                      finalizer: SQLiteWorkoutOutcomeFinalizer) async throws -> WorkoutOutcomePayload {
        let (id, at, award) = (HealthSessionTestSupport.eventID(4), occurredAt, "activity-health-walk")
        return try await database.writer.write { db in
            let before = try readTotals(in: db, for: .owner).map {
                $0.skill == .chest ? SkillTotals(skill: .chest, earned: Double(LevelCurve.xp(forLevel: 2)), granted: 0) : $0
            }
            try HealthSessionTestSupport.insertLegacyAward(db, awardID: award, source: HealthSessionTestSupport.endurance,
                skill: .endurance, xp: xp, occurredAt: at)
            return try openAndFinishHealthOutcome(awardID: award, title: "Walk", occurredAt: at, receivedAt: receivedAt,
                beforeTotals: before, eventID: id, finalizer: finalizer, in: db, for: .owner)
        }
    }

    @Test("A result that raises one level and lowers another names both in every notice it sends")
    func gainAndLossInOneNotice() async throws {
        let database = try IronroadDatabase.inMemory()
        try await database.writer.write { try HealthSessionTestSupport.registerDevices($0, at: occurredAt) }
        var finalizer = SQLiteWorkoutOutcomeFinalizer()
        finalizer.deliveryCreationEnabled = true
        let now = occurredAt.addingTimeInterval(30), result = try await walk(database, xp: 600, receivedAt: now, finalizer: finalizer)
        let level = LevelCurve.level(forXP: 600)
        #expect(result.presentation.title == "Levels up and down", "Endurance rose, and Power with it")
        #expect(result.presentation.category == .levelUp && result.presentation.body.contains(" Chest fell from level 2 to 1."))
        // It was midnight, and quiet hours hold them until the morning.
        let sent = try await SQLiteProgressionNotificationOutbox(database: database)
            .claimDue(at: now.addingTimeInterval(36_000), limit: 20, leaseTTL: 30)
        #expect(Set(sent.map(\.platform)) == [.ios, .watchos])
        #expect(sent.contains { $0.presentation.body == "Your Endurance level is now \(level). Chest fell from level 2 to 1." })
        #expect(sent.allSatisfy { $0.presentation.title == "Levels up and down" })
        #expect(sent.allSatisfy { $0.levelUpNotification != nil && $0.presentation.body.hasSuffix(". Chest fell from level 2 to 1.") })
    }

    /// A win three days old waits in the app with its headline and sends nothing (D39).
    @Test("A result three days old that cost a level says so in the app, as one that won a level does, and neither sends a notice")
    func lateLossIsToldAsALateWin() async throws {
        let database = try IronroadDatabase.inMemory()
        try await database.writer.write { try HealthSessionTestSupport.registerDevices($0, at: occurredAt) }
        var finalizer = SQLiteWorkoutOutcomeFinalizer()
        finalizer.deliveryCreationEnabled = true
        let (late, sending) = (occurredAt.addingTimeInterval(3 * 86_400), finalizer)
        let won = try await finish(database, receivedAt: late, finalizer: sending)
        #expect(won.presentation.category == .levelUp && won.isTooLateToAnnounce)

        let lost = try await walk(database, xp: 20, receivedAt: late, finalizer: sending)
        #expect(lost.presentation.title == "Level lost" && lost.isTooLateToAnnounce)
        #expect(lost.presentation.body.contains("Chest fell from level 2 to 1."))
        let waiting = try await SQLiteGameEventStore(database: database).unseen(limit: 10, for: .owner).items
        #expect(Set(waiting.map(\.id)) == [won.id, lost.id])
        #expect(try await HealthSessionTestSupport.counts(database, tables: ["push_delivery", "level_up_push_delivery"]) == [0, 0])
    }

    @Test("A Health result exposes accepted pet wins without another draw or duplicate reward")
    func healthPetWinEvidence() async throws {
        let database = try IronroadDatabase.inMemory()
        let (id, at, award) = (HealthSessionTestSupport.eventID(2), occurredAt, awardID)
        let result = try await database.writer.write { db in
            let before = try readTotals(in: db, for: .owner)
            try HealthSessionTestSupport.insertLegacyAward(db, awardID: award, source: HealthSessionTestSupport.mindful,
                skill: .prayer, xp: 600, occurredAt: at)
            let won = try writeSkillPetDrops([.prayer: 0], xpBySkill: [.prayer: 600], workoutID: award,
                acquiredAt: at, to: db, for: .owner)
            #expect(won == [.prayer])
            return try openAndFinishHealthOutcome(awardID: award, title: "Mindful minutes", occurredAt: at,
                receivedAt: at, beforeTotals: before, eventID: id,
                finalizer: SQLiteWorkoutOutcomeFinalizer(), in: db, for: .owner)
        }
        #expect(result.petWins == [.prayer])
        #expect(try await HealthSessionTestSupport.outcome(database, workoutID: award) == result)
        let counts = try await HealthSessionTestSupport.counts(database, tables: ["skill_pet", "game_event"])
        #expect(counts == [1, 1])
    }

    /// A ride that settled late was stored as if it had changed nothing. Those
    /// rows are history and stay as written; only what is read back is put right.
    @Test("A stored flat activity result reads back with its levels, and its rows stay as written")
    func flatActivityResultIsRestoredOnRead() async throws {
        let database = try IronroadDatabase.inMemory()
        let (id, at, earlier, ride) = (HealthSessionTestSupport.eventID(3), occurredAt, awardID, "activity-health-ride")
        let stored = try await database.writer.write { db in
            try HealthSessionTestSupport.registerDevices(db, at: at)
            for (award, xp, day) in [(earlier, 5_070.0, -1.0), (ride, 16_544.0, 0.0)] {
                try HealthSessionTestSupport.insertLegacyAward(db, awardID: award, source: HealthSessionTestSupport.endurance,
                    skill: .endurance, xp: xp, occurredAt: at.addingTimeInterval(day * 86_400))
            }
            let afterItsOwnXP = try readTotals(in: db, for: .owner)
            return try openAndFinishHealthOutcome(awardID: ride, title: "Cycling", occurredAt: at, receivedAt: at,
                beforeTotals: afterItsOwnXP, eventID: id, finalizer: SQLiteWorkoutOutcomeFinalizer(), in: db, for: .owner)
        }
        #expect(stored.skillAwards.map(\.totalXPBefore) == [21_614])
        let rows = try await HealthSessionTestSupport.snapshot(database)

        let store = SQLiteGameEventStore(database: database)
        let reads = [
            try await store.unseen(limit: 10, for: .owner).items.first?.workoutOutcome,
            try await store.outcome(eventID: id, for: .owner),
            try await store.markSeen(eventID: id, at: at.addingTimeInterval(60), for: .owner)
        ]
        for read in reads {
            let raised = try #require(read?.progression).levelIncreases
            #expect(raised == [.init(skill: .endurance, totalXPBefore: 5_070, totalXPAfter: 21_614, levelBefore: 21, levelAfter: 34)])
            #expect(read?.presentation == stored.presentation)
        }
        #expect(reads.map { $0?.seenAt } == [nil, nil, at.addingTimeInterval(60)])

        // The seen time is all that a read may write: no figure is rewritten
        // and no notice or push is made for levels raised long ago.
        var unchanged = try await HealthSessionTestSupport.snapshot(database)
        unchanged["event_receipt"] = rows["event_receipt"]
        #expect(unchanged == rows)
    }

    @Test("The Hevy entry point never finishes a Health shell")
    func hevyPathIgnoresHealthShell() async throws {
        let database = try IronroadDatabase.inMemory()
        let (id, at, award) = (HealthSessionTestSupport.eventID(1), occurredAt, awardID)
        let finished = try await database.writer.write { db -> Bool in
            let before = try readTotals(in: db, for: .owner)
            try HealthSessionTestSupport.insertLegacyAward(db, awardID: award, source: HealthSessionTestSupport.mindful,
                skill: .prayer, xp: 600, occurredAt: at)
            try insertPendingHealthOutcomeShell(eventID: id, workoutID: award, workoutTitle: "Mindful minutes",
                occurredAt: at, createdAt: at, to: db, for: .owner)
            let energy = try neutralHealthOutcomeEnergy(workoutID: award, for: .owner, in: db)
            return try SQLiteWorkoutOutcomeFinalizer().finalizeWorkoutOutcome(workoutID: award, terminalEnergy: energy,
                finalizedAt: at, for: .owner, in: db, beforeTotals: before) != nil
        }
        #expect(finished == false)
    }

    @Test("A Health shell beside an Energy row is refused as corrupt")
    func healthShellWithEnergyRowIsCorrupt() async throws {
        let database = try IronroadDatabase.inMemory()
        let (id, at, award) = (HealthSessionTestSupport.eventID(1), occurredAt, awardID)
        await #expect(throws: SQLiteWorkoutOutcomeFinalizerError.corruptEligibility(workoutID: award)) {
            try await database.writer.write { db in
                let before = try readTotals(in: db, for: .owner)
                try HealthSessionTestSupport.insertLegacyAward(db, awardID: award, source: HealthSessionTestSupport.mindful,
                    skill: .prayer, xp: 600, occurredAt: at)
                try writeRecoveryEnergyWorkoutDebit(.init(workoutID: award, startedAt: at, occurredAt: at,
                    title: "Mindful minutes", cost: 0, formulaVersion: 1), pendingXPDeadlineAt: at, to: db, for: .owner)
                _ = try openAndFinishHealthOutcome(awardID: award, title: "Mindful minutes", occurredAt: at,
                    receivedAt: at, beforeTotals: before, eventID: id, finalizer: SQLiteWorkoutOutcomeFinalizer(),
                    in: db, for: .owner)
            }
        }
    }

    @Test("A session reported ahead of the server clock is finished at its own time")
    func futureSkewFinishesAtSessionTime() async throws {
        let database = try IronroadDatabase.inMemory()
        #expect(try await finish(database, receivedAt: occurredAt.addingTimeInterval(-120)).finalizedAt == occurredAt)
    }

    /// A workout notice lives for a day. One for a session that ended at least
    /// that long before it arrived would already be over.
    @Test("A session that arrives a day late is finished in full, and nobody is sent a notice",
          arguments: [(0.0, true), (86_399.0, true), (86_400.0, false), (6_912_000.0, false)])
    func aDayLateSessionIsNotAnnounced(secondsLate: Double, isAnnounced: Bool) async throws {
        let database = try IronroadDatabase.inMemory()
        let at = occurredAt
        try await database.writer.write { db in try HealthSessionTestSupport.registerDevices(db, at: at) }
        let outcome = try await finish(database, receivedAt: at.addingTimeInterval(secondsLate),
                                       finalizer: SQLiteWorkoutOutcomeFinalizer(deliveryCreationEnabled: true))
        #expect(outcome.totalXP == 600 && outcome.seenAt == nil)
        // The level-up is kept for the app either way.
        let notices = try LevelUpNotificationContent.notices(for: outcome).count
        #expect(notices > 0)
        let counts = try await HealthSessionTestSupport.counts(
            database, tables: ["workout_level_up_notice", "level_up_push_delivery", "push_delivery"])
        #expect(counts == [notices, isAnnounced ? 2 * notices : 0, 0])
    }

    /// The apps ask for twenty unread results at a time. Old walks wait unread,
    /// so counted by age alone twenty of them would keep today's workout out.
    @Test("Old news waits behind today's results, and every page still reads oldest first")
    func lateResultsDoNotCrowdOutTheNews() async throws {
        let database = try IronroadDatabase.inMemory()
        let today = occurredAt.addingTimeInterval(60 * 86_400)
        for number in 1...4 {
            try await finish(database, number: number, receivedAt: today.addingTimeInterval(Double(number)))
        }
        for number in 5...6 {
            try await finish(database, number: number, endedAt: today, receivedAt: today.addingTimeInterval(Double(number)))
        }
        let store = SQLiteGameEventStore(database: database)
        func page(_ limit: Int) async throws -> (numbers: [Int], unread: Int, more: Bool) {
            let page = try await store.unseen(limit: limit, for: .owner)
            return (page.items.compactMap { item in (1...6).first { HealthSessionTestSupport.eventID($0) == item.id } }, page.unseenCount, page.hasMore)
        }
        #expect(try await page(1) == ([5], 6, true))
        #expect(try await page(3) == ([1, 5, 6], 6, true))
        #expect(try await page(20) == ([1, 2, 3, 4, 5, 6], 6, false))
        // Read what is new, and the old ones move up.
        for number in 5...6 {
            _ = try await store.markSeen(eventID: HealthSessionTestSupport.eventID(number), at: today.addingTimeInterval(60), for: .owner)
        }
        #expect(try await page(3) == ([1, 2, 3], 4, true))
    }

    @Test("An account with no saved switches is finished under the default switches")
    func secondAccountGetsDefaults() async throws {
        let database = try IronroadDatabase.inMemory()
        let other = try UserID("second-account")
        #expect(try await finish(database, receivedAt: occurredAt, user: other).source == .healthKit)
    }
}
