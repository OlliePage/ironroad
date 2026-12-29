import Foundation
import GRDB
import IronroadCore
import Testing

@testable import IronroadPersistence

@Suite("The ninety days a region is made from")
struct SQLiteWorldTrainingTests {
    private let now = Date(timeIntervalSince1970: 1_704_067_200)
    private let user = try! UserID("walker")

    private func earn(
        _ xp: Double, _ skill: Skill, daysAgo: Double, kind: String = "earned", by user: UserID, in db: Database
    ) throws {
        let id = "\(skill.rawValue)-\(daysAgo)-\(kind)"
        let time = now.addingTimeInterval(-daysAgo * 86_400).timeIntervalSince1970
        try db.execute(
            sql: "INSERT INTO xp_award (user_id, workout_id, kind, occurred_at) VALUES (?, ?, ?, ?)",
            arguments: [user.rawValue, id, kind, time])
        try db.execute(
            sql: "INSERT INTO xp_event (user_id, workout_id, skill, xp, kind, occurred_at) VALUES (?, ?, ?, ?, ?, ?)",
            arguments: [user.rawValue, id, skill.rawValue, xp, kind, time])
    }

    @Test("Only this player's own training, and only the last ninety days of it")
    func theWindow() async throws {
        let somebodyElse = try UserID("somebody-else")
        let database = try IronroadDatabase.inMemory()
        let levels = try await database.writer.write { db in
            try earn(1_000, .endurance, daysAgo: 89, by: user, in: db)
            try earn(1_000, .endurance, daysAgo: 1, by: user, in: db)
            try earn(1_000, .back, daysAgo: 30, by: user, in: db)
            // None of these shapes anything.
            try earn(900_000, .chest, daysAgo: 91, by: user, in: db)
            try earn(900_000, .prayer, daysAgo: 2, kind: "granted", by: user, in: db)
            try earn(900_000, .core, daysAgo: -1, by: user, in: db)
            try earn(900_000, .quads, daysAgo: 3, by: somebodyElse, in: db)
            return try readWorldTraining(in: db, for: user, at: now)
        }
        #expect(levels == WorldTraining.levels(xpBySkill: [.endurance: 2_000, .back: 1_000]))
    }

    @Test("Somebody who has not trained yet still gets fifteen numbers")
    func nobodyYet() async throws {
        let levels = try await IronroadDatabase.inMemory().writer.read { db in
            try readWorldTraining(in: db, for: user, at: now)
        }
        #expect(levels.count == 15 && levels.values.allSatisfy { $0 == 1 })
    }
}
