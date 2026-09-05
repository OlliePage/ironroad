import IronroadCore
import IronroadServer
import Foundation
import GRDB
import Testing

@testable import IronroadPersistence

// A midnight UTC instant, so every day boundary this suite reasons about is
// exact rather than fighting an arbitrary time-of-day offset.
private let dayZero = Date(timeIntervalSince1970: 86_400 * 19_700)
private let secondsPerDay: Double = 86_400
private let liftingRules = SkillDecay.Rules.default.lifting

private func peakXP(forLevel level: Int) -> Double {
    Double(LevelCurve.xp(forLevel: level))
}

@Suite("SQLite skill decay store")
struct SQLiteSkillDecayStoreTests {

    @Test("Two evaluations on the same day append once")
    func twoEvaluationsSameDayAppendOnce() async throws {
        let database = try IronroadDatabase.inMemory()
        let xpStore = SQLiteSkillXPStore(database: database)
        try await xpStore.append(
            workoutID: "w1",
            xpBySkill: [.chest: peakXP(forLevel: 50)],
            kind: .earned,
            occurredAt: dayZero,
            for: .owner
        )

        let decayStore = SQLiteSkillDecayStore(database: database)
        let thirtyDaysOn = dayZero.addingTimeInterval(30 * secondsPerDay)

        let first = try await decayStore.evaluate(at: thirtyDaysOn, for: .owner)
        #expect(first.appendedRowCount > 0)

        // Same calendar day, a few hours later.
        let sameDayLater = thirtyDaysOn.addingTimeInterval(3 * 60 * 60)
        let second = try await decayStore.evaluate(at: sameDayLater, for: .owner)
        #expect(second.appendedRowCount == 0)
        #expect(second.totalXPRemoved == 0)
    }

    @Test("A thirty-day catch-up appends more than one row, and the cumulative total matches the pure projection")
    func thirtyDayCatchUpMatchesPureProjection() async throws {
        let database = try IronroadDatabase.inMemory()
        let xpStore = SQLiteSkillXPStore(database: database)
        let peak = peakXP(forLevel: 50)
        try await xpStore.append(
            workoutID: "w1",
            xpBySkill: [.chest: peak],
            kind: .earned,
            occurredAt: dayZero,
            for: .owner
        )

        let decayStore = SQLiteSkillDecayStore(database: database)
        let thirtyDaysOn = dayZero.addingTimeInterval(30 * secondsPerDay)
        let batch = try await decayStore.evaluate(at: thirtyDaysOn, for: .owner)

        // Grace is 21 days, so nine or ten calendar-day checkpoints fall
        // past it by day 30 — well more than the single lump sum a naive
        // "just insert one row" implementation would produce.
        #expect(batch.appendedRowCount > 1)

        let decayed = try await decayStore.decayedBySkill(for: .owner)
        let cumulativeRemoved = decayed[.chest] ?? 0
        #expect(abs(cumulativeRemoved - batch.totalXPRemoved) < 0.001)

        let pureProjection = SkillDecay.projection(
            peakXP: peak, lastFedAt: dayZero, evaluatedAt: thirtyDaysOn, rules: liftingRules
        )
        let expectedRemoved = peak - pureProjection
        #expect(abs(cumulativeRemoved - expectedRemoved) < 0.001)

        // Monotone: a later evaluation only ever removes more, never less.
        let sixtyDaysOn = dayZero.addingTimeInterval(60 * secondsPerDay)
        try await decayStore.evaluate(at: sixtyDaysOn, for: .owner)
        let laterDecayed = try await decayStore.decayedBySkill(for: .owner)[.chest] ?? 0
        #expect(laterDecayed >= cumulativeRemoved)
    }

    @Test("A session appended after decay resets grace: no new rows until grace elapses again")
    func sessionResetsGrace() async throws {
        let database = try IronroadDatabase.inMemory()
        let xpStore = SQLiteSkillXPStore(database: database)
        try await xpStore.append(
            workoutID: "w1",
            xpBySkill: [.chest: peakXP(forLevel: 50)],
            kind: .earned,
            occurredAt: dayZero,
            for: .owner
        )

        let decayStore = SQLiteSkillDecayStore(database: database)
        let thirtyDaysOn = dayZero.addingTimeInterval(30 * secondsPerDay)
        let firstBatch = try await decayStore.evaluate(at: thirtyDaysOn, for: .owner)
        #expect(firstBatch.appendedRowCount > 0)

        // A fresh session the next day resets `lastFedAt`.
        let freshSession = dayZero.addingTimeInterval(31 * secondsPerDay)
        try await xpStore.append(
            workoutID: "w2",
            xpBySkill: [.chest: 500],
            kind: .earned,
            occurredAt: freshSession,
            for: .owner
        )

        // A day later, still well inside the new 21-day grace: nothing new.
        let dayAfterSession = freshSession.addingTimeInterval(secondsPerDay)
        let secondBatch = try await decayStore.evaluate(at: dayAfterSession, for: .owner)
        #expect(secondBatch.appendedRowCount == 0)
        #expect(secondBatch.totalXPRemoved == 0)
    }

    @Test("A second user's decay rows are invisible to the first")
    func secondUserInvisible() async throws {
        let database = try IronroadDatabase.inMemory()
        let xpStore = SQLiteSkillXPStore(database: database)
        let otherUser = try UserID("other-user")
        try await xpStore.append(
            workoutID: "w1",
            xpBySkill: [.chest: peakXP(forLevel: 50)],
            kind: .earned,
            occurredAt: dayZero,
            for: .owner
        )
        try await xpStore.append(
            workoutID: "w1-other-user",
            xpBySkill: [.chest: peakXP(forLevel: 50)],
            kind: .earned,
            occurredAt: dayZero,
            for: otherUser
        )

        let decayStore = SQLiteSkillDecayStore(database: database)
        let thirtyDaysOn = dayZero.addingTimeInterval(30 * secondsPerDay)
        try await decayStore.evaluate(at: thirtyDaysOn, for: .owner)

        let ownerDecayed = try await decayStore.decayedBySkill(for: .owner)
        let otherDecayed = try await decayStore.decayedBySkill(for: otherUser)
        #expect((ownerDecayed[.chest] ?? 0) > 0)
        #expect(otherDecayed[.chest] == nil)
    }

    @Test("Deleting every decay row restores the pre-decay totals exactly")
    func deletingDecayRestoresTotals() async throws {
        let database = try IronroadDatabase.inMemory()
        let xpStore = SQLiteSkillXPStore(database: database)
        try await xpStore.append(
            workoutID: "w1",
            xpBySkill: [.chest: peakXP(forLevel: 50)],
            kind: .earned,
            occurredAt: dayZero,
            for: .owner
        )

        let beforeDecay = try await xpStore.totals(for: .owner)
        let chestBefore = try #require(beforeDecay.first { $0.skill == .chest })
        #expect(chestBefore.decayed == 0)

        let decayStore = SQLiteSkillDecayStore(database: database)
        let thirtyDaysOn = dayZero.addingTimeInterval(30 * secondsPerDay)
        let batch = try await decayStore.evaluate(at: thirtyDaysOn, for: .owner)
        #expect(batch.totalXPRemoved > 0)

        let afterDecay = try await xpStore.totals(for: .owner)
        let chestAfter = try #require(afterDecay.first { $0.skill == .chest })
        #expect(chestAfter.decayed > 0)
        #expect(chestAfter.total < chestBefore.total)
        #expect(chestAfter.level < chestBefore.level)
        #expect(chestAfter.peakLevel == chestBefore.level)

        // No store API deletes a decay row — this reaches around it, on
        // purpose, to prove the projection discipline: the log is what
        // decay *is*, so removing it must restore the earned history
        // exactly, with nothing else to reconcile.
        try await database.writer.write { db in
            try db.execute(sql: "DELETE FROM skill_decay_event")
        }

        let restored = try await xpStore.totals(for: .owner)
        let chestRestored = try #require(restored.first { $0.skill == .chest })
        #expect(chestRestored == chestBefore)
    }
}
