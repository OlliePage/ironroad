import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing
@testable import IronroadPersistence

/// Ollie, 29 December 2026, of the first friend's first minutes: "there
/// shouldn't be atrophy when a person's just started".
@Suite("A new player starts at level 1")
struct NewPlayerStartsFreshTests {
    /// 19:30 on the evening they join.
    private static let joined = Date(timeIntervalSince1970: 1_798_588_800 + 19.5 * 3_600)
    private static let friend = try! UserID("friend")
    private static func at(_ days: Double) -> Date { joined.addingTimeInterval(days * 86_400) }

    private static func join(_ user: UserID, _ database: IronroadDatabase) async throws {
        try await database.writer.write { db in
            try db.execute(sql: "INSERT INTO account (user_id, local_tag, joined_at) VALUES (?, ?, ?)",
                           arguments: [user.rawValue, String(repeating: "f", count: 64), joined.timeIntervalSince1970])
            try insertDecaySpeed(.initial, startingAt: joined, in: db, for: user)
        }
    }

    private static func swim(endedAt end: Date, sentAt: Date, isRecordedHere: Bool? = nil, for user: UserID,
                             to database: IronroadDatabase) async throws -> HealthActivityRecordResult {
        let id = "8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2"
        var submission = HealthActivitySubmission(
            submissionID: "health-\(id)", workoutUUID: id, sourceRevision: 1, activity: .swimming,
            startedAt: end.addingTimeInterval(-2_400), endedAt: end, activeSeconds: 2_400, distanceMetres: 2_000, averageWatts: nil,
            method: .performanceDistance, heartRateBaseXP: nil, formulaVersion: 6)
        submission.isRecordedHere = isRecordedHere
        return try await SQLiteHealthActivityStore(database: database, dropRoll: { 0.999 }, pilotDropRoll: { 0.999 }).record(
            submission, record: HealthActivities.validate(submission, now: sentAt), receivedAt: sentAt, for: user)
    }

    private static func skills(_ database: IronroadDatabase, at date: Date, for user: UserID) async throws -> DecaySkillSnapshot {
        try #require(try await SQLiteDecayDigestStore(database: database, enabled: true).skillsSnapshot(at: date, for: user))
    }

    @Test("A swim in Apple Health from before the day they joined pays nothing and leaves nothing behind",
          arguments: [-10, -0.9])
    func healthFromBefore(days: Double) async throws {
        let database = try IronroadDatabase.inMemory()
        try await Self.join(Self.friend, database)
        let before = try AccountDataFixture.contents(database)
        guard case .duplicate(let answer) = try await Self.swim(endedAt: Self.at(days), sentAt: Self.at(0.01), for: Self.friend, to: database)
        else { Issue.record("it was recorded"); return }
        // The iPhone takes this as an answer, and does not send the swim again.
        #expect(answer.baseXP.isEmpty && answer.explanation == "From before you joined Ironroad")
        #expect(try AccountDataFixture.contents(database) == before)
        #expect(try await Self.skills(database, at: Self.at(0.02), for: Self.friend).totals.allSatisfy { $0.level == 1 && $0.total == 0 })
    }

    @Test("One from that morning pays, as does what Ironroad recorded itself, and the owner's from any day")
    func whatStillPays() async throws {
        for (days, isRecordedHere, user) in [(-0.5, nil, Self.friend), (-10, true, Self.friend), (-10, nil, .owner)] as [(Double, Bool?, UserID)] {
            let database = try IronroadDatabase.inMemory()
            try await Self.join(user, database)
            guard case .recorded(let paid) = try await Self.swim(endedAt: Self.at(days), sentAt: Self.at(0.01), isRecordedHere: isRecordedHere,
                                                                 for: user, to: database)
            else { Issue.record("not paid: \(days) \(user)"); continue }
            #expect(!paid.baseXP.isEmpty)
        }
    }

    @Test("The older way of sending a workout keeps to the same day", arguments: [(-1.0, false), (0.01, true)])
    func derivedAwards(days: Double, isPaid: Bool) async throws {
        let database = try IronroadDatabase.inMemory()
        try await Self.join(Self.friend, database)
        let source = HealthSessionTestSupport.endurance
        let award = DerivedAwardRequest(awardID: "derived-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2", source: source.id, skill: .endurance,
                                        xp: 500, occurredAt: Self.at(days), formulaVersion: 1)
        _ = try await SQLiteDerivedAwardStore(database: database).record(award, source: source, receivedAt: Self.at(0.02), for: Self.friend)
        let held = try await Self.skills(database, at: Self.at(0.02), for: Self.friend).totals.first { $0.skill == .endurance }
        #expect((held?.total ?? 0 > 0) == isPaid)
    }

    /// The first friend was paid for a swim before this rule, and had begun to fade.
    @Test("Whoever was paid already keeps it, and it starts to fade a week after they joined")
    func whatWasPaidIsKept() async throws {
        let database = try IronroadDatabase.inMemory()
        guard case .recorded(let first) = try await Self.swim(endedAt: Self.at(-10), sentAt: Self.at(-9.9), for: Self.friend, to: database)
        else { Issue.record("not paid"); return }
        let nightly = SQLiteSkillDecayStore(database: database)
        try await Self.join(Self.friend, database)
        // What the first night took from them.
        try await database.writer.write { db in
            try db.execute(sql: "INSERT INTO skill_decay_event (user_id, skill, evaluated_day, xp_removed, occurred_at) VALUES ('friend', 'back', ?, 5, ?)",
                           arguments: [String(Int(Self.joined.timeIntervalSince1970 / 86_400)), Self.joined.timeIntervalSince1970])
        }

        let shown = try await Self.skills(database, at: Self.at(0.1), for: Self.friend)
        let back = try #require(shown.totals.first { $0.skill == .back })
        #expect(back.level > 1 && back.decayed == 0)
        #expect(try #require(shown.decayStartsAt?[.back]) == Self.at(7))
        #expect(try #require(shown.dropDates[.back]?.first) > Self.at(7))

        // The night puts back what had been taken, and takes no more until then.
        _ = try await nightly.evaluate(at: Self.at(6.9), for: Self.friend)
        #expect(try await nightly.decayedBySkill(for: Self.friend)[.back] ?? 0 == 0)
        _ = try await nightly.evaluate(at: Self.at(12), for: Self.friend)
        #expect(try await nightly.decayedBySkill(for: Self.friend)[.back] ?? 0 > 0)

        // Their iPhone sends the swim once more.
        guard case .duplicate(let again) = try await Self.swim(endedAt: Self.at(-10), sentAt: Self.at(12), for: Self.friend, to: database)
        else { Issue.record("paid twice"); return }
        #expect(again.baseXP == first.baseXP)
    }

    @Test("The owner's skills fade from the day they were trained, whenever the account was made")
    func ownersHistoryStandsStill() async throws {
        let database = try IronroadDatabase.inMemory()
        try await database.writer.write { try insertDecaySpeed(.initial, startingAt: Self.at(-20), in: $0, for: .owner) }
        _ = try await Self.swim(endedAt: Self.at(-10), sentAt: Self.at(-9.9), for: .owner, to: database)
        let before = try await Self.skills(database, at: Self.at(1), for: .owner)
        #expect(try #require(before.decayStartsAt?[.back]) == Self.at(-3))
        try await database.writer.write { db in
            try db.execute(sql: "INSERT INTO account (user_id, local_tag, joined_at) VALUES ('owner', ?, ?)",
                           arguments: [String(repeating: "a", count: 64), Self.joined.timeIntervalSince1970])
        }
        let after = try await Self.skills(database, at: Self.at(1), for: .owner)
        #expect(after.totals == before.totals && after.decayStartsAt == before.decayStartsAt && after.dropDates == before.dropDates)
    }

    @Test("The days before joining use none of the year's pause")
    func allowanceIsWhole() {
        let raw = [SkillDecay.PauseInterval.beforeJoining(at: Self.joined), .init(start: Self.at(1), end: Self.at(3))]
        let waits = SkillDecay.effectiveIntervals(raw, rules: .default, now: Self.at(4))
        #expect(waits.last == .init(start: Self.at(1), end: Self.at(3)))
        // Seven days of waiting from joining, and two of pause.
        #expect(SkillDecay.graceEndInstant(lastFedAt: Self.at(-10), graceDays: 7, pausedIntervals: waits) == Self.at(9))
        // Trained since: joining no longer matters.
        #expect(SkillDecay.graceEndInstant(lastFedAt: Self.at(3.5), graceDays: 7, pausedIntervals: waits) == Self.at(10.5))
    }
}
