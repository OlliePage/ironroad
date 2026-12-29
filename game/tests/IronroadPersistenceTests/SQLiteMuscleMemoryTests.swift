import IronroadCore
import IronroadServer
import Foundation
import GRDB
import Testing

@testable import IronroadPersistence

// A midnight UTC instant, as in the decay store's suite, so the day arithmetic
// that makes a skill fall is exact.
private let dayZero = Date(timeIntervalSince1970: 86_400 * 19_700)
private let secondsPerDay: Double = 86_400
private let tolerance = 1e-6

private func xp(_ level: Int) -> Double {
    Double(LevelCurve.xp(forLevel: level))
}

/// The spec's situation: a chest that reached level 50, then decayed well
/// below it. Grace for lifting is 21 days and the half-life four weeks, so 120
/// idle days take the skill most of the way to its floor, twelve levels down.
@discardableResult
private func makeDecayedChest(
    in database: IronroadDatabase,
    for user: UserID = .owner
) async throws -> SkillTotals {
    let xpStore = SQLiteSkillXPStore(database: database)
    try await xpStore.append(
        workoutID: "peak-\(user.rawValue)",
        xpBySkill: [.chest: xp(50)],
        kind: .earned,
        occurredAt: dayZero,
        for: user
    )
    let decayStore = SQLiteSkillDecayStore(database: database)
    _ = try await decayStore.evaluate(
        at: dayZero.addingTimeInterval(120 * secondsPerDay),
        for: user
    )
    return try #require(
        try await xpStore.totals(for: user).first { $0.skill == .chest }
    )
}

private func bonusRows(
    in database: IronroadDatabase,
    for user: UserID = .owner
) throws -> [(workoutID: String, skill: String, bonus: Double)] {
    try database.writer.read { db in
        try Row.fetchAll(
            db,
            sql: """
                SELECT workout_id, skill, xp_bonus FROM muscle_memory_event
                WHERE user_id = ? ORDER BY id
                """,
            arguments: [user.rawValue]
        ).map { ($0["workout_id"], $0["skill"], $0["xp_bonus"]) }
    }
}

private let afterDecay = dayZero.addingTimeInterval(121 * secondsPerDay)

@Suite("SQLite muscle memory")
struct SQLiteMuscleMemoryTests {

    @Test("Below a level once held, earned XP pays the multiplier and the bonus is its own row")
    func belowPeakPaysTheMultiplier() async throws {
        let database = try IronroadDatabase.inMemory()
        let before = try await makeDecayedChest(in: database)
        #expect(before.peakLevel == 50)
        #expect(before.level < 50)

        let store = SQLiteSkillXPStore(database: database)
        try await store.append(
            workoutID: "w2",
            xpBySkill: [.chest: 1_000],
            kind: .earned,
            occurredAt: afterDecay,
            for: .owner
        )

        let after = try #require(
            try await store.totals(for: .owner).first { $0.skill == .chest }
        )
        // The spec's 2×: 1,000 base XP is worth 2,000 while the skill climbs
        // back, and the extra 1,000 lives beside the ledger, not inside it.
        let expectedBonus = (MuscleMemory.Rules.default.multiplier - 1) * 1_000
        #expect(abs(after.muscleMemory - expectedBonus) < tolerance)
        #expect(abs(after.total - (before.total + 1_000 + expectedBonus)) < tolerance)
        #expect(after.earned == before.earned + 1_000)
        #expect(after.peakLevel == 50)

        let rows = try bonusRows(in: database)
        #expect(rows.count == 1)
        #expect(rows.first?.workoutID == "w2")
        #expect(rows.first?.skill == Skill.chest.rawValue)
        #expect(abs((rows.first?.bonus ?? 0) - expectedBonus) < tolerance)
    }

    @Test("Crossing the threshold pays the multiplier only on the share that was below it")
    func crossingTheThresholdPaysPartially() async throws {
        let database = try IronroadDatabase.inMemory()
        let before = try await makeDecayedChest(in: database)
        let gap = xp(50) - before.total
        #expect(gap > 0)

        // A session worth the whole gap in base XP: half of it closes the gap
        // at 2×, the other half is ordinary XP past the level once held.
        let store = SQLiteSkillXPStore(database: database)
        try await store.append(
            workoutID: "w2",
            xpBySkill: [.chest: gap],
            kind: .earned,
            occurredAt: afterDecay,
            for: .owner
        )

        let after = try #require(
            try await store.totals(for: .owner).first { $0.skill == .chest }
        )
        let expectedBonus = MuscleMemory.bonus(
            baseXP: gap, total: before.total, peakLevel: before.peakLevel
        )
        #expect(abs(expectedBonus - gap / 2) < tolerance)
        #expect(abs(after.muscleMemory - expectedBonus) < tolerance)
        #expect(abs(after.total - (xp(50) + gap / 2)) < tolerance)
        #expect(after.level >= 50)
    }

    @Test("At or above the level once held nothing is paid")
    func atPeakPaysNothing() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteSkillXPStore(database: database)
        try await store.append(
            workoutID: "w1",
            xpBySkill: [.chest: xp(50)],
            kind: .earned,
            occurredAt: dayZero,
            for: .owner
        )
        try await store.append(
            workoutID: "w2",
            xpBySkill: [.chest: 1_000, .back: 500],
            kind: .earned,
            occurredAt: dayZero.addingTimeInterval(secondsPerDay),
            for: .owner
        )

        let totals = try await store.totals(for: .owner)
        #expect(totals.allSatisfy { $0.muscleMemory == 0 })
        #expect(try bonusRows(in: database).isEmpty)
    }

    @Test("Granted XP pays no bonus: the sentence is about XP earned")
    func grantedPaysNothing() async throws {
        let database = try IronroadDatabase.inMemory()
        try await makeDecayedChest(in: database)

        let store = SQLiteSkillXPStore(database: database)
        try await store.append(
            workoutID: "lamp",
            xpBySkill: [.chest: 1_000],
            kind: .granted,
            occurredAt: afterDecay,
            for: .owner
        )

        let chest = try #require(
            try await store.totals(for: .owner).first { $0.skill == .chest }
        )
        #expect(chest.muscleMemory == 0)
        #expect(chest.granted == 1_000)
        #expect(try bonusRows(in: database).isEmpty)
    }

    @Test("A retried award writes no second bonus row")
    func retryWritesNoSecondBonus() async throws {
        let database = try IronroadDatabase.inMemory()
        try await makeDecayedChest(in: database)

        let store = SQLiteSkillXPStore(database: database)
        try await store.append(
            workoutID: "w2",
            xpBySkill: [.chest: 1_000],
            kind: .earned,
            occurredAt: afterDecay,
            for: .owner
        )
        await #expect(throws: DuplicateXPAppend.self) {
            try await store.append(
                workoutID: "w2",
                xpBySkill: [.chest: 1_000],
                kind: .earned,
                occurredAt: afterDecay,
                for: .owner
            )
        }

        #expect(try bonusRows(in: database).count == 1)
        let chest = try #require(
            try await store.totals(for: .owner).first { $0.skill == .chest }
        )
        #expect(abs(chest.muscleMemory - 1_000) < tolerance)
    }

    @Test("Another account's bonus is invisible")
    func bonusIsScopedByAccount() async throws {
        let database = try IronroadDatabase.inMemory()
        let second = try UserID("second")
        try await makeDecayedChest(in: database, for: .owner)
        try await makeDecayedChest(in: database, for: second)

        let store = SQLiteSkillXPStore(database: database)
        try await store.append(
            workoutID: "w2",
            xpBySkill: [.chest: 1_000],
            kind: .earned,
            occurredAt: afterDecay,
            for: second
        )

        let ownerChest = try #require(
            try await store.totals(for: .owner).first { $0.skill == .chest }
        )
        let secondChest = try #require(
            try await store.totals(for: second).first { $0.skill == .chest }
        )
        #expect(ownerChest.muscleMemory == 0)
        #expect(abs(secondChest.muscleMemory - 1_000) < tolerance)
        #expect(try bonusRows(in: database, for: .owner).isEmpty)
        #expect(try bonusRows(in: database, for: second).count == 1)
    }

    @Test("A multiplier of one switches the mechanic off; an invalid rule rejects the whole award")
    func rulesGovernTheStore() async throws {
        let database = try IronroadDatabase.inMemory()
        try await makeDecayedChest(in: database)

        let off = SQLiteSkillXPStore(
            database: database,
            muscleMemoryRules: MuscleMemory.Rules(multiplier: 1)
        )
        try await off.append(
            workoutID: "w2",
            xpBySkill: [.chest: 1_000],
            kind: .earned,
            occurredAt: afterDecay,
            for: .owner
        )
        #expect(try bonusRows(in: database).isEmpty)

        let invalid = SQLiteSkillXPStore(
            database: database,
            muscleMemoryRules: MuscleMemory.Rules(multiplier: 0.5)
        )
        await #expect(throws: MuscleMemory.RulesError.self) {
            try await invalid.append(
                workoutID: "w3",
                xpBySkill: [.chest: 1_000],
                kind: .earned,
                occurredAt: afterDecay.addingTimeInterval(secondsPerDay),
                for: .owner
            )
        }
        // The award marker and the earned row rolled back with the failure,
        // so a corrected store can record the same workout later.
        let w3Rows = try await database.writer.read { db in
            try Int.fetchOne(
                db,
                sql: "SELECT COUNT(*) FROM xp_award WHERE workout_id = 'w3'"
            ) ?? -1
        }
        #expect(w3Rows == 0)
    }

    @Test("The production score commit prices the bonus inside its own transaction")
    func scoreCommitPaysTheBonus() async throws {
        let database = try IronroadDatabase.inMemory()
        let before = try await makeDecayedChest(in: database)

        let scoreStore = SQLiteWorkoutScoreStore(database: database, user: .owner, pilotDropRoll: { 0.999 })
        try await scoreStore.commit(
            workoutID: "w2",
            xpBySkill: [.chest: 1_000],
            kind: .earned,
            occurredAt: afterDecay,
            rollingBests: [:]
        )

        let chest = try #require(
            try await SQLiteSkillXPStore(database: database)
                .totals(for: .owner).first { $0.skill == .chest }
        )
        #expect(abs(chest.muscleMemory - 1_000) < tolerance)
        #expect(abs(chest.total - (before.total + 2_000)) < tolerance)
        #expect(try bonusRows(in: database).count == 1)
    }

    @Test("Deleting every bonus row restores the level earned, granted and decay alone say")
    func bonusIsAProjection() async throws {
        let database = try IronroadDatabase.inMemory()
        let before = try await makeDecayedChest(in: database)

        let store = SQLiteSkillXPStore(database: database)
        try await store.append(
            workoutID: "w2",
            xpBySkill: [.chest: 1_000],
            kind: .earned,
            occurredAt: afterDecay,
            for: .owner
        )
        _ = try await database.writer.write { db in
            try db.execute(sql: "DELETE FROM muscle_memory_event")
        }

        let chest = try #require(
            try await store.totals(for: .owner).first { $0.skill == .chest }
        )
        #expect(chest.muscleMemory == 0)
        #expect(abs(chest.total - (before.total + 1_000)) < tolerance)
    }
}
