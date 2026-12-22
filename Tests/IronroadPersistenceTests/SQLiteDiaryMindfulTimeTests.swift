import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing

@testable import IronroadPersistence

/// The Prayer diary's evidence: the mindful-minute awards the server already
/// holds, read back as sittings each time the diaries are judged. The
/// catalogue is these tests' own, one task of each kind they need.
@Suite("Diary mindful time")
struct SQLiteDiaryMindfulTimeTests {
    /// 2026-08-29 10:40 UTC, and the same time the next day.
    private static let morning = Date(timeIntervalSince1970: 1_788_000_000)
    private static let now = morning.addingTimeInterval(86_400)
    private static let mindfulMinutes = "healthkit.mindful-minutes"
    private static let firstID = "derived-11111111-1111-4111-8111-111111111111"
    private static let secondID = "derived-22222222-2222-4222-8222-222222222222"

    private static func catalogue() throws -> DiaryCatalogue {
        try DiaryCatalogue(document: ContentDocument(
            diaries: [DiaryRow(id: "sit", position: 1, name: "Sit", motto: "Keep still a while.", icon: "star")],
            movements: [],
            tasks: [
                DiaryTaskRow(id: "sit.easy.any", diaryID: "sit", tier: "easy", position: 1,
                             text: "Log some mindful time.", checkKind: "log_activity", activities: "mindful"),
                DiaryTaskRow(id: "sit.easy.ten", diaryID: "sit", tier: "easy", position: 2,
                             text: "Do ten minutes of mindful time in one sitting.",
                             checkKind: "activity_duration", activities: "mindful", minutes: 10),
                DiaryTaskRow(id: "sit.easy.total", diaryID: "sit", tier: "easy", position: 3,
                             text: "Do two hours of mindful time in all.",
                             checkKind: "total_duration", activities: "mindful", minutes: 120)
            ],
            rewards: [DiaryRewardRow(diaryID: "sit", tier: "easy", itemID: "lamp_lesser")]))
    }

    private static func makeStore(_ database: IronroadDatabase) throws -> SQLiteDiaryStore {
        SQLiteDiaryStore(database: database, bodyMass: SQLiteBodyMassProvider(database: database),
                         source: DiaryCatalogueSource(version: 1, catalogue: try catalogue()), enabled: true)
    }

    /// Stores the award the phone builds for a sitting of `minutes`, taken
    /// after `dayMinutes` already credited that day, through the store
    /// `POST /awards/derived` writes to.
    private static func sit(
        _ database: IronroadDatabase, id: String, minutes: Double, after dayMinutes: Double = 0,
        endedAt: Date = morning, version: Int = ScoringVersion.current.id, user: UserID = .owner
    ) async throws {
        let constants = try #require(ScoringVersion.supported(id: version)).cardio
        try await record(database, DerivedAwardRequest(
            awardID: id, source: mindfulMinutes, skill: .prayer,
            xp: try PrayerCredit.awardXP(sessionMinutes: minutes, dayMinutesBefore: dayMinutes, constants: constants),
            occurredAt: endedAt, formulaVersion: version), for: user)
    }

    private static func record(
        _ database: IronroadDatabase, _ request: DerivedAwardRequest, for user: UserID = .owner
    ) async throws {
        let source = try #require(DerivedAwardSources.source(id: request.source))
        let result = try await SQLiteDerivedAwardStore(
            database: database, dropRoll: { 0.999 }, gearRoll: { _ in 0.999 }, pilotDropRoll: { 0.999 }
        ).record(request, source: source, receivedAt: request.occurredAt, for: user)
        guard case .recorded = result else {
            Issue.record("\(request.awardID) was not recorded: \(result)")
            return
        }
    }

    private static func task(_ payload: DiariesPayload, _ id: String) -> DiaryTaskPayload? {
        payload.diaries.lazy.flatMap(\.tiers).flatMap(\.tasks).first { $0.id == id }
    }

    @Test("Awards already on the server count, priced by the first scoring version or by the current one")
    func storedAwardsCount() async throws {
        let database = try IronroadDatabase.inMemory()
        try await Self.sit(database, id: Self.firstID, minutes: 10, version: 1)
        try await Self.sit(database, id: Self.secondID, minutes: 20, endedAt: Self.morning.addingTimeInterval(7_200))

        let payload = try await Self.makeStore(database).diaries(at: Self.now, for: .owner)

        #expect(Self.task(payload, "sit.easy.any")?.completedAt == Self.morning)
        #expect(Self.task(payload, "sit.easy.any")?.evidence == "Mindful time for 10 minutes")
        #expect(Self.task(payload, "sit.easy.ten")?.completedAt == Self.morning)
        #expect(Self.task(payload, "sit.easy.total")?.progress?.text == "0.5 of 2 hours")
    }

    @Test("A second sitting past the day's first hour counts the minutes it was credited")
    func halfRateSittingCountsItsCreditedMinutes() async throws {
        let database = try IronroadDatabase.inMemory()
        try await Self.sit(database, id: Self.firstID, minutes: 60)
        try await Self.sit(database, id: Self.secondID, minutes: 24, after: 60,
                           endedAt: Self.morning.addingTimeInterval(7_200))

        let payload = try await Self.makeStore(database).diaries(at: Self.now, for: .owner)

        // An hour in full and 24 minutes at half rate are 72, not 84.
        #expect(Self.task(payload, "sit.easy.total")?.progress?.text == "1.2 of 2 hours")
    }

    @Test("A rescore rewrites an award's scoring version and moves nothing its sitting ticked")
    func rescoreMovesNothing() async throws {
        let database = try IronroadDatabase.inMemory()
        try await Self.sit(database, id: Self.firstID, minutes: 10, version: 1)
        let store = try Self.makeStore(database)
        let before = try await store.diaries(at: Self.now, for: .owner)
        #expect(Self.task(before, "sit.easy.ten")?.isComplete == true)

        _ = try await SQLiteProjectionStore(database: database)
            .rescore(toScoringVersion: 2, operationID: "restamp-test", now: Self.now, for: .owner)
        let versions = try await database.writer.read { db in
            try SQLiteTestRowSnapshot.fetchOne(db, sql: "SELECT formula_version, scoring_version FROM derived_award")!
        }
        #expect((versions["formula_version"] as Int) == 1 && (versions["scoring_version"] as Int) == 2)

        let after = try await store.diaries(at: Self.now, for: .owner)
        #expect(after.diaries == before.diaries)
    }

    @Test("Two people's sittings never mix")
    func sittingsBelongToOnePerson() async throws {
        let database = try IronroadDatabase.inMemory()
        let other = try UserID("user-b")
        try await Self.sit(database, id: Self.firstID, minutes: 6)
        try await Self.sit(database, id: Self.secondID, minutes: 45, user: other)
        let store = try Self.makeStore(database)

        let mine = try await store.diaries(at: Self.now, for: .owner)
        #expect(Self.task(mine, "sit.easy.any")?.evidence == "Mindful time for 6 minutes")
        #expect(Self.task(mine, "sit.easy.ten")?.isComplete == false)
        #expect(Self.task(mine, "sit.easy.total")?.progress?.text == "0.1 of 2 hours")

        let theirs = try await store.diaries(at: Self.now, for: other)
        #expect(Self.task(theirs, "sit.easy.ten")?.evidence == "Mindful time for 45 minutes")
    }

    @Test("An unticked sitting stays unticked, until it is restored")
    func untickedSittingStaysUnticked() async throws {
        let database = try IronroadDatabase.inMemory()
        try await Self.sit(database, id: Self.firstID, minutes: 10)
        let store = try Self.makeStore(database)
        _ = try await store.diaries(at: Self.now, for: .owner)

        let struck = try await store.strike(taskID: "sit.easy.any", at: Self.now, for: .owner)
        #expect(Self.task(struck, "sit.easy.any")?.isComplete == false)
        #expect(Self.task(struck, "sit.easy.any")?.strike?.evidence == "Mindful time for 10 minutes")

        // A new store, as after a restart, reads the same award again.
        let restarted = try Self.makeStore(database)
        let later = try await restarted.diaries(at: Self.now.addingTimeInterval(3_600), for: .owner)
        #expect(Self.task(later, "sit.easy.any")?.isComplete == false)
        #expect(Self.task(later, "sit.easy.ten")?.isComplete == true)

        let restored = try await restarted.restore(
            taskID: "sit.easy.any", at: Self.now.addingTimeInterval(3_660), for: .owner)
        #expect(Self.task(restored, "sit.easy.any")?.completedAt == Self.morning)
    }

    @Test("An award from any other Health source is no sitting, and neither is a deleted one")
    func otherAwardsAreNoSittings() async throws {
        let database = try IronroadDatabase.inMemory()
        try await Self.record(database, DerivedAwardRequest(
            awardID: Self.firstID, source: "healthkit.workout.endurance", skill: .endurance, xp: 1_360,
            occurredAt: Self.morning, formulaVersion: ScoringVersion.current.id))
        try await Self.sit(database, id: Self.secondID, minutes: 10, endedAt: Self.morning.addingTimeInterval(7_200))
        let store = try Self.makeStore(database)
        let both = try await store.diaries(at: Self.now, for: .owner)
        #expect(Self.task(both, "sit.easy.any")?.completedAt == Self.morning.addingTimeInterval(7_200))
        #expect(Self.task(both, "sit.easy.total")?.progress?.text == "0.1 of 2 hours")

        try await database.writer.write { db in
            try db.execute(sql: "UPDATE workout_log SET deleted_at = ? WHERE workout_id = ?",
                           arguments: [Self.now.timeIntervalSince1970, Self.secondID])
        }
        let after = try await store.diaries(at: Self.now, for: .owner)
        #expect(Self.task(after, "sit.easy.any")?.isComplete == false)
    }

    @Test("A row with no XP, or priced by a version nobody registered, is skipped and hides nothing else")
    func unreadableRowsAreSkipped() async throws {
        let database = try IronroadDatabase.inMemory()
        // The route refuses both today; a row can still be older than that.
        try await database.writer.write { db in
            for (id, xp, version) in [("derived-a", 0.0, 7), ("derived-b", 1_360.0, 9_999)] {
                try db.execute(sql: """
                    INSERT INTO derived_award
                        (user_id, award_id, source, skill, xp, occurred_at, formula_version, received_at)
                    VALUES ('owner', ?, ?, 'prayer', ?, ?, ?, ?)
                    """, arguments: [id, Self.mindfulMinutes, xp, Self.morning.timeIntervalSince1970, version,
                                     Self.morning.timeIntervalSince1970])
            }
        }
        let store = try Self.makeStore(database)
        let unreadable = try await store.diaries(at: Self.now, for: .owner)
        #expect(Self.task(unreadable, "sit.easy.any")?.isComplete == false)

        try await Self.sit(database, id: Self.firstID, minutes: 10, endedAt: Self.morning.addingTimeInterval(7_200))
        let readable = try await store.diaries(at: Self.now, for: .owner)
        #expect(Self.task(readable, "sit.easy.any")?.completedAt == Self.morning.addingTimeInterval(7_200))
    }
}
