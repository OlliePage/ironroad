import IronroadCore
import IronroadServer
import Foundation
import GRDB
import Testing

@testable import IronroadPersistence

private let firstDay = Date(timeIntervalSince1970: 1_788_000_000)
private let now = Date(timeIntervalSince1970: 1_788_100_000)

/// Seeds the exercise template cache the way a wholesale refresh leaves it —
/// copied from `SQLiteStrengthStandardsStoreTests`.
private func seedLibrary(
    _ database: IronroadDatabase,
    _ templates: [(id: String, title: String, type: String, group: String, custom: Bool)]
) async throws {
    try await database.writer.write { db in
        for template in templates {
            try db.execute(
                sql: """
                    INSERT INTO exercise_template
                        (id, title, type, primary_muscle_group,
                         secondary_muscle_groups, is_custom, fetched_at)
                    VALUES (?, ?, ?, ?, '[]', ?, ?)
                    """,
                arguments: [
                    template.id, template.title, template.type, template.group,
                    template.custom, firstDay.timeIntervalSince1970
                ]
            )
        }
    }
}

/// Writes one workout's immutable trace directly, in the shape the score
/// commit leaves it — copied from `SQLiteStrengthStandardsStoreTests`.
private func seedWorkout(
    _ database: IronroadDatabase,
    id: String,
    endedAt: Date,
    exercises: [(templateID: String?, sets: [(weight: Double?, repetitions: Double?, setType: String)])],
    user: UserID = .owner
) async throws {
    try await database.writer.write { db in
        try db.execute(
            sql: "INSERT INTO xp_award (workout_id, kind, occurred_at, user_id) VALUES (?, 'earned', ?, ?)",
            arguments: [id, endedAt.timeIntervalSince1970, user.rawValue]
        )
        try db.execute(
            sql: """
                INSERT INTO workout_log (workout_id, kind, title, started_at, ended_at, user_id)
                VALUES (?, 'earned', 'Workout', ?, ?, ?)
                """,
            arguments: [id, endedAt.timeIntervalSince1970 - 3_600, endedAt.timeIntervalSince1970, user.rawValue]
        )
        for (exerciseIndex, exercise) in exercises.enumerated() {
            try db.execute(
                sql: """
                    INSERT INTO workout_exercise (workout_id, exercise_index, title, template_id, user_id)
                    VALUES (?, ?, ?, ?, ?)
                    """,
                arguments: [id, exerciseIndex, exercise.templateID ?? "untemplated", exercise.templateID, user.rawValue]
            )
            for (setIndex, set) in exercise.sets.enumerated() {
                try db.execute(
                    sql: """
                        INSERT INTO workout_set (workout_id, exercise_index, set_index, set_type,
                            weight_kg, repetitions, is_scored, user_id)
                        VALUES (?, ?, ?, ?, ?, ?, 1, ?)
                        """,
                    arguments: [id, exerciseIndex, setIndex, set.setType, set.weight, set.repetitions, user.rawValue]
                )
            }
        }
    }
}

private func markDeleted(_ database: IronroadDatabase, workoutID: String, at date: Date) async throws {
    try await database.writer.write { db in
        try db.execute(sql: "UPDATE workout_log SET deleted_at = ? WHERE workout_id = ?",
                       arguments: [date.timeIntervalSince1970, workoutID])
    }
}

/// A measured weigh-in, written straight into `body_mass_reading` the way a
/// real reading is stored — `source` is the device provenance column
/// (`healthkit`/`manual`), not `BodyMassReading.Source`; either satisfies
/// `readingResolver`, which always reports a stored row as `.measured`.
private func seedBodyMassReading(
    _ database: IronroadDatabase, kilograms: Double, measuredAt: Date, user: UserID = .owner
) async throws {
    try await database.writer.write { db in
        try db.execute(sql: """
            INSERT INTO body_mass_reading (user_id, reading_id, kilograms, measured_at, source, received_at)
            VALUES (?, ?, ?, ?, 'manual', ?)
            """, arguments: [user.rawValue, "reading-\(measuredAt.timeIntervalSince1970)", kilograms,
                              measuredAt.timeIntervalSince1970, measuredAt.timeIntervalSince1970])
    }
}

/// Writes a `diary_outing` row directly, bypassing `DiaryOutingPayload.validate`,
/// so a test can place an outing at any date regardless of "now" — used where
/// a test needs outings spread across real calendar weeks independent of
/// whatever "now" it later reads at.
private func seedOuting(
    _ database: IronroadDatabase, id: String, kind: DiaryOutingKind, startedAt: Date, endedAt: Date,
    durationSeconds: Double, user: UserID = .owner
) async throws {
    let payload = DiaryOutingPayload(id: id, kind: kind, startedAt: startedAt, endedAt: endedAt,
                                     durationSeconds: durationSeconds, distanceMetres: nil, ascentMetres: nil)
    let json = String(decoding: try APIJSONCoding.encode(payload), as: UTF8.self)
    try await database.writer.write { db in
        try db.execute(sql: """
            INSERT INTO diary_outing (user_id, outing_id, kind, started_at, ended_at, duration_seconds,
                distance_metres, ascent_metres, payload_json, recorded_at)
            VALUES (?, ?, ?, ?, ?, ?, NULL, NULL, ?, ?)
            """, arguments: [user.rawValue, id, kind.rawValue, startedAt.timeIntervalSince1970,
                              endedAt.timeIntervalSince1970, durationSeconds, json, endedAt.timeIntervalSince1970])
    }
}

private func seedPause(_ database: IronroadDatabase, id: String, startedAt: Date, endedAt: Date?,
                       user: UserID = .owner) async throws {
    try await database.writer.write { db in
        try db.execute(sql: """
            INSERT INTO decay_pause (user_id, pause_id, started_at, ended_at, created_at)
            VALUES (?, ?, ?, ?, ?)
            """, arguments: [user.rawValue, id, startedAt.timeIntervalSince1970,
                              endedAt?.timeIntervalSince1970, startedAt.timeIntervalSince1970])
    }
}

private func outingRowCount(_ database: IronroadDatabase, for user: UserID = .owner) async throws -> Int {
    try await database.writer.read { db in
        try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM diary_outing WHERE user_id = ?",
                         arguments: [user.rawValue]) ?? 0
    }
}

private func bagQuantity(_ database: IronroadDatabase, item: String, for user: UserID = .owner) async throws -> Int {
    try await database.writer.read { db in
        try Int.fetchOne(db, sql: "SELECT quantity FROM bag_item WHERE user_id = ? AND item_id = ?",
                         arguments: [user.rawValue, item]) ?? 0
    }
}

private func claimRowCount(_ database: IronroadDatabase, for user: UserID = .owner) async throws -> Int {
    try await database.writer.read { db in
        try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM diary_reward_claim WHERE user_id = ?",
                         arguments: [user.rawValue]) ?? 0
    }
}

private func outing(
    id: String, kind: DiaryOutingKind, endedAt: Date, durationSeconds: Double = 1_800,
    distanceMetres: Double? = nil, ascentMetres: Double? = nil
) -> DiaryOutingPayload {
    DiaryOutingPayload(id: id, kind: kind, startedAt: endedAt.addingTimeInterval(-durationSeconds), endedAt: endedAt,
                       durationSeconds: durationSeconds, distanceMetres: distanceMetres, ascentMetres: ascentMetres)
}

/// Finds one task payload by id anywhere across every diary and tier.
private func task(_ payload: DiariesPayload, _ id: String) -> DiaryTaskPayload? {
    payload.diaries.lazy.flatMap(\.tiers).flatMap(\.tasks).first { $0.id == id }
}

/// Noon on the Monday that starts ISO week `weekTimeZoneIdentifier`-week
/// number `offset` weeks after a fixed Monday anchor — a safe, DST-clear
/// midweek instant so date arithmetic never lands near a week boundary.
private func londonWeek(_ offset: Int) -> Date {
    var calendar = Calendar(identifier: .iso8601)
    calendar.timeZone = TimeZone(identifier: "Europe/London")!
    let mondayAnchor = calendar.date(from: DateComponents(year: 2026, month: 1, day: 5))!
    return calendar.date(byAdding: .weekOfYear, value: offset, to: mondayAnchor)!.addingTimeInterval(12 * 3_600)
}

/// One exercise template every lift-based test in this file reuses.
private let pressLibrary: [(id: String, title: String, type: String, group: String, custom: Bool)] = [
    ("press", "Press", "weight_reps", "chest", false)
]

/// The reward quantity every "claim" diary test reuses, so a test can assert
/// on the exact number without repeating a magic literal (ruling 5: a claim
/// pays each reward line's own quantity, not a fixed one).
private let claimRewardQuantity = 3

/// Two diaries, hand-built for these tests alone — no real task id, diary or
/// count (the plan's Global Constraints). "test" covers every check kind
/// these tests exercise directly: a plain lift, a body-mass-ratio lift, a
/// two-week streak, and two distance tasks a single long run clears
/// together (so catalogue order is observable in `newlyCompleted`). "claim"
/// is one task on its own, kept separate so the reward tests never have to
/// fully complete "test"'s four-task easy tier just to exercise a claim.
private func testCatalogue() throws -> DiaryCatalogue {
    let document = ContentDocument(
        diaries: [
            DiaryRow(id: "test", position: 1, name: "Test", motto: "Keep moving forward.", icon: "barbell"),
            DiaryRow(id: "claim", position: 2, name: "Claim", motto: "Keep moving forward.", icon: "barbell")
        ],
        movements: [MovementRow(id: "press", types: "weight_reps", allOf: "press")],
        tasks: [
            DiaryTaskRow(id: "test.easy.lift-a", diaryID: "test", tier: "easy", position: 1,
                        text: "Log a working set of the press.", checkKind: "log_lift", movement: "press"),
            DiaryTaskRow(id: "test.easy.two-weeks", diaryID: "test", tier: "easy", position: 2,
                        text: "Do two weeks in a row.", checkKind: "weeks_in_a_row", activities: "yoga",
                        minutes: 10, weeks: 2),
            DiaryTaskRow(id: "test.easy.short-run", diaryID: "test", tier: "easy", position: 3,
                        text: "Cover 1 km in one run.", checkKind: "activity_distance", activities: "running",
                        metres: 1_000),
            DiaryTaskRow(id: "test.easy.long-run", diaryID: "test", tier: "easy", position: 4,
                        text: "Cover 3 km in one run.", checkKind: "activity_distance", activities: "running",
                        metres: 3_000),
            DiaryTaskRow(id: "test.medium.press-ratio", diaryID: "test", tier: "medium", position: 1,
                        text: "Press three quarters of your body mass for 5.", checkKind: "load_for_reps",
                        movement: "press", repetitions: 5, bodyMassRatio: 0.75),
            DiaryTaskRow(id: "claim.easy.only", diaryID: "claim", tier: "easy", position: 1,
                        text: "Log a working set of the press.", checkKind: "log_lift", movement: "press")
        ],
        rewards: [DiaryRewardRow(diaryID: "claim", tier: "easy", itemID: "lamp_lesser", quantity: claimRewardQuantity)])
    return try DiaryCatalogue(document: document)
}

private func makeSource() throws -> DiaryCatalogueSource {
    DiaryCatalogueSource(version: 1, catalogue: try testCatalogue())
}

/// One tier that a single 3 km run completes, with a reward to claim.
private func runCatalogueSource() throws -> DiaryCatalogueSource {
    DiaryCatalogueSource(version: 1, catalogue: try DiaryCatalogue(document: ContentDocument(
        diaries: [DiaryRow(id: "run", position: 1, name: "Run", motto: "Keep moving forward.", icon: "barbell")],
        movements: [],
        tasks: [DiaryTaskRow(id: "run.easy.only", diaryID: "run", tier: "easy", position: 1,
                             text: "Cover 3 km in one run.", checkKind: "activity_distance", activities: "running",
                             metres: 3_000)],
        rewards: [DiaryRewardRow(diaryID: "run", tier: "easy", itemID: "lamp_lesser", quantity: claimRewardQuantity)])))
}

private func makeStore(_ database: IronroadDatabase, source: DiaryCatalogueSource,
                       bodyMass: SQLiteBodyMassProvider? = nil, enabled: Bool = true) -> SQLiteDiaryStore {
    SQLiteDiaryStore(database: database, bodyMass: bodyMass ?? SQLiteBodyMassProvider(database: database),
                     source: source, enabled: enabled)
}

@Suite("SQLite diary store")
struct SQLiteDiaryStoreTests {

    @Test("Five added tasks rejudge history without reopening four claimed rewards", arguments: [false, true])
    func expandedCataloguePreservesClaims(historicalEvidenceQualifies: Bool) async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedLibrary(database, [("press", "Press", "weight_reps", "chest", false)])
        try await seedWorkout(database, id: "historical", endedAt: firstDay,
            exercises: [("press", [(0, historicalEvidenceQualifies ? 10 : 5, "normal")])])
        let tiers: [(diary: String, tier: String)] = [
            ("upgrade", "medium"), ("upgrade", "hard"), ("upgrade", "elite"), ("body", "hard")
        ]
        let old = ContentDocument(
            diaries: [DiaryRow(id: "upgrade", position: 1, name: "Upgrade", motto: "Keep going.", icon: "barbell"),
                      DiaryRow(id: "body", position: 2, name: "Body", motto: "Keep going.", icon: "barbell")],
            movements: [MovementRow(id: "press", types: "weight_reps", allOf: "press")],
            tasks: tiers.map { row in
                DiaryTaskRow(id: "\(row.diary).\(row.tier).old", diaryID: row.diary, tier: row.tier,
                    position: 1, text: "Log a press.", checkKind: "log_lift", movement: "press")
            },
            rewards: tiers.map { DiaryRewardRow(diaryID: $0.diary, tier: $0.tier, itemID: "lamp_lesser", quantity: 3) })
        let source = DiaryCatalogueSource(version: 1, catalogue: try DiaryCatalogue(document: old))
        let store = makeStore(database, source: source)
        for row in tiers {
            _ = try await store.claimReward(diary: DiaryID(rawValue: row.diary)!,
                tier: DiaryTier(rawValue: row.tier)!, at: now, for: .owner)
        }
        var expanded = old
        for (index, row) in (tiers + [tiers[0]]).enumerated() {
            expanded.tasks.append(DiaryTaskRow(id: "\(row.diary).\(row.tier).new-\(index)",
                diaryID: row.diary, tier: row.tier, position: index + 2,
                text: "Press ten times in one set.", checkKind: "reps_in_one_set", movement: "press", repetitions: 10))
        }
        source.replace(with: .init(version: 2, catalogue: try DiaryCatalogue(document: expanded)))
        let after = try await store.diaries(at: now.addingTimeInterval(10), for: .owner)
        let newTasks = after.diaries.flatMap(\.tiers).flatMap(\.tasks).filter { $0.id.contains(".new-") }
        #expect(newTasks.count == 5)
        #expect(newTasks.allSatisfy { $0.isComplete == historicalEvidenceQualifies })
        if historicalEvidenceQualifies { #expect(newTasks.allSatisfy { $0.completedAt == firstDay }) }
        #expect(after.diaries.flatMap(\.tiers).allSatisfy { $0.reward.claimedAt == now && !$0.reward.claimable })
        if !historicalEvidenceQualifies {
            try await seedWorkout(database, id: "later", endedAt: now.addingTimeInterval(20),
                exercises: [("press", [(0, 10, "normal")])])
        }
        // Recreate the store to exercise durable claims, not an in-memory cache.
        let restarted = makeStore(database, source: source)
        let complete = try await restarted.diaries(at: now.addingTimeInterval(30), for: .owner)
        #expect(complete.diaries.flatMap(\.tiers).flatMap(\.tasks).allSatisfy { $0.isComplete })
        for row in tiers {
            let receipt = try await restarted.claimReward(diary: DiaryID(rawValue: row.diary)!,
                tier: DiaryTier(rawValue: row.tier)!, at: now.addingTimeInterval(40), for: .owner)
            #expect(receipt.duplicate && receipt.claimedAt == now)
            #expect(receipt.items.first?.quantity == 3)
        }
        _ = try await restarted.acknowledge(.init(taskIDs: newTasks.map(\.id)), at: now.addingTimeInterval(50), for: .owner)
        let reread = try await restarted.diaries(at: now.addingTimeInterval(60), for: .owner)
        #expect(reread.notices.allSatisfy { !newTasks.map(\.id).contains($0.taskID) })
        #expect(try await claimRowCount(database) == 4)
        #expect(try await bagQuantity(database, item: "lamp_lesser") == 12)
    }

    @Test("A disabled store throws unavailable")
    func disabledStoreThrowsUnavailable() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = makeStore(database, source: try makeSource(), enabled: false)
        await #expect(throws: DiaryStoreError.unavailable) {
            _ = try await store.diaries(at: now, for: .owner)
        }
    }

    @Test("A disabled store throws unavailable from every write method too")
    func disabledStoreThrowsUnavailableOnWrites() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = makeStore(database, source: try makeSource(), enabled: false)

        await #expect(throws: DiaryStoreError.unavailable) {
            _ = try await store.recordOutings(.init(outings: []), at: now, for: .owner)
        }
        await #expect(throws: DiaryStoreError.unavailable) {
            _ = try await store.acknowledge(.init(taskIDs: []), at: now, for: .owner)
        }
        await #expect(throws: DiaryStoreError.unavailable) {
            _ = try await store.claimReward(diary: "claim", tier: .easy, at: now, for: .owner)
        }
        await #expect(throws: DiaryStoreError.unavailable) {
            _ = try await store.strike(taskID: "test.easy.lift-a", at: now, for: .owner)
        }
        await #expect(throws: DiaryStoreError.unavailable) {
            _ = try await store.restore(taskID: "test.easy.lift-a", at: now, for: .owner)
        }
    }

    @Test("A committed working set ticks the lift task with the workout's end as completedAt")
    func liftSetTicksTask() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedLibrary(database, pressLibrary)
        try await seedWorkout(database, id: "w1", endedAt: firstDay, exercises: [("press", [(100, 5, "normal")])])
        let store = makeStore(database, source: try makeSource())

        let payload = try await store.diaries(at: now, for: .owner)
        let lift = task(payload, "test.easy.lift-a")

        #expect(lift?.completedAt == firstDay)
        #expect(lift?.evidence?.contains("Press") == true)
    }

    @Test("An open distinct-lifts task's advancingTemplateIDs reads the whole cached library, excluding what already counts")
    func advancingTemplateIDsReadsTheCachedLibrary() async throws {
        let document = ContentDocument(
            diaries: [DiaryRow(id: "count", position: 1, name: "Count", motto: "Keep moving forward.", icon: "barbell")],
            movements: [MovementRow(id: "press", types: "weight_reps", allOf: "press")],
            tasks: [DiaryTaskRow(id: "count.easy.distinct", diaryID: "count", tier: "easy", position: 1,
                                 text: "Log two different presses.", checkKind: "distinct_lifts",
                                 movement: "press", count: 2)])
        let source = DiaryCatalogueSource(version: 1, catalogue: try DiaryCatalogue(document: document))
        let database = try IronroadDatabase.inMemory()
        try await seedLibrary(database, [
            ("press-a", "Press A", "weight_reps", "chest", false),
            ("press-b", "Press B", "weight_reps", "chest", false)
        ])
        try await seedWorkout(database, id: "w1", endedAt: firstDay, exercises: [("press-a", [(100, 5, "normal")])])
        let store = makeStore(database, source: source)

        let payload = try await store.diaries(at: now, for: .owner)
        let distinct = task(payload, "count.easy.distinct")

        #expect(distinct?.completedAt == nil)
        #expect(distinct?.progress?.counted == ["Press A"])
        #expect(distinct?.advancingTemplateIDs == ["press-b"])
    }

    @Test("A completed task's advancingTemplateIDs is nil, even though the library could still match its matcher")
    func advancingTemplateIDsNilOnceComplete() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedLibrary(database, pressLibrary)
        try await seedWorkout(database, id: "w1", endedAt: firstDay, exercises: [("press", [(100, 5, "normal")])])
        let store = makeStore(database, source: try makeSource())

        let payload = try await store.diaries(at: now, for: .owner)
        #expect(task(payload, "test.easy.lift-a")?.advancingTemplateIDs == nil)
    }

    @Test("A struck task's advancingTemplateIDs is nil through the real store, even though it now reads as open")
    func advancingTemplateIDsNilWhileStruck() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedLibrary(database, pressLibrary)
        try await seedWorkout(database, id: "w1", endedAt: firstDay, exercises: [("press", [(100, 5, "normal")])])
        let store = makeStore(database, source: try makeSource())

        // Ticked, then struck: the task reads as open again, and its own
        // matcher ("press") still matches the cached library template — the
        // struck exclusion, not completion, must be what keeps it from
        // marking (review finding 3, PR #227: proving `DiaryBook.payload`'s
        // real struck-task set, not a directly-passed one).
        _ = try await store.diaries(at: now, for: .owner)
        let struckPayload = try await store.strike(taskID: "test.easy.lift-a", at: now, for: .owner)
        let struckTask = task(struckPayload, "test.easy.lift-a")

        #expect(struckTask?.completedAt == nil)
        #expect(struckTask?.strike != nil)
        #expect(struckTask?.advancingTemplateIDs == nil)
    }

    @Test("An open task's guide is worked out from today's body weight and the player's own exercises")
    func guideStartsFromToday() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedLibrary(database, [
            ("press-a", "Press A", "weight_reps", "chest", false),
            ("press-b", "Press B", "weight_reps", "chest", false)
        ])
        // Too light to tick 0.75 x body weight, and done at a lighter one:
        // only a reading taken since says 80 kg. The older one is outside
        // the week the server averages.
        try await seedWorkout(database, id: "w1", endedAt: firstDay, exercises: [("press-b", [(40, 5, "normal")])])
        try await seedBodyMassReading(database, kilograms: 70, measuredAt: now.addingTimeInterval(-9 * 86_400))
        try await seedBodyMassReading(database, kilograms: 80, measuredAt: now.addingTimeInterval(-3_600))
        let store = makeStore(database, source: try makeSource())

        let guide = try #require(task(try await store.diaries(at: now, for: .owner), "test.medium.press-ratio")?.guide)

        #expect(guide.example?.sentence == "60 kg × 5 in one set")
        #expect(guide.exercises == ["Press B", "Press A"])
    }

    @Test("A ticked task has no guide, and unticking it brings one back")
    func guideReturnsWithAStrike() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedLibrary(database, pressLibrary)
        try await seedWorkout(database, id: "w1", endedAt: firstDay, exercises: [("press", [(100, 5, "normal")])])
        let store = makeStore(database, source: try makeSource())

        #expect(task(try await store.diaries(at: now, for: .owner), "test.easy.lift-a")?.guide == nil)
        let struck = task(try await store.strike(taskID: "test.easy.lift-a", at: now, for: .owner), "test.easy.lift-a")
        #expect(struck?.guide?.exercises == ["Press"])
    }

    @Test("A soft-deleted workout drops out of evidence: the next read shows the task it ticked as unticked")
    func deletedWorkoutUnticks() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedLibrary(database, pressLibrary)
        try await seedWorkout(database, id: "w1", endedAt: firstDay, exercises: [("press", [(100, 5, "normal")])])
        let store = makeStore(database, source: try makeSource())
        let before = try await store.diaries(at: now, for: .owner)
        #expect(task(before, "test.easy.lift-a")?.completedAt == firstDay)

        try await markDeleted(database, workoutID: "w1", at: now)
        let after = try await store.diaries(at: now, for: .owner)

        #expect(task(after, "test.easy.lift-a")?.completedAt == nil)
    }

    /// The phone sends an Apple Health run twice: once for its XP, which gives
    /// it a Log entry, and once as an outing for these tasks. Entries from
    /// before September 2026 are awards the phone had scored itself.
    @Test("Deleting a run from the Log takes back the tasks it ticked, and the tier with them", arguments: [false, true])
    func deletedRunUnticks(scoredOnThePhone: Bool) async throws {
        let database = try IronroadDatabase.inMemory()
        let store = makeStore(database, source: try runCatalogueSource())
        let uuid = "8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2"
        let entryID: String
        if scoredOnThePhone {
            entryID = DerivedAwardConstants.awardIDPrefix + uuid
            let source = try #require(DerivedAwardSources.source(id: "healthkit.workout.conditioning"))
            _ = try await SQLiteDerivedAwardStore(database: database, pilotDropRoll: { 0.999 }).record(
                DerivedAwardRequest(awardID: entryID, source: source.id, skill: .conditioning, xp: 500,
                                    occurredAt: firstDay, formulaVersion: 5),
                source: source, receivedAt: firstDay, for: .owner)
        } else {
            entryID = ActivityAwards.activityID(foundingRecordID: ActivityAwards.healthRecordID(workoutUUID: uuid))
            let submission = HealthActivitySubmission(
                submissionID: ActivityAwards.healthRecordID(workoutUUID: uuid), workoutUUID: uuid, sourceRevision: 1,
                activity: .running, startedAt: firstDay.addingTimeInterval(-1_800), endedAt: firstDay, activeSeconds: 1_800,
                distanceMetres: 5_000, averageWatts: nil, method: .performanceDistance, heartRateBaseXP: nil, formulaVersion: 6)
            _ = try await SQLiteHealthActivityStore(database: database, pilotDropRoll: { 0.999 })
                .record(submission, record: HealthActivities.validate(submission, now: firstDay), receivedAt: firstDay, for: .owner)
        }
        let run = outing(id: uuid, kind: .running, endedAt: firstDay, distanceMetres: 5_000)
        _ = try await store.recordOutings(DiaryOutingSubmission(outings: [run]), at: now, for: .owner)
        #expect(task(try await store.diaries(at: now, for: .owner), "run.easy.only")?.completedAt == firstDay)

        #expect(try await SQLiteWorkoutHistoryStore(database: database, now: { now }).removeWorkout(id: entryID, for: .owner))

        #expect(task(try await store.diaries(at: now, for: .owner), "run.easy.only")?.completedAt == nil)
        await #expect(throws: DiaryStoreError.tierIncomplete) {
            _ = try await store.claimReward(diary: "run", tier: .easy, at: now, for: .owner)
        }
    }

    /// One Apple Health run as the phone sends it for its XP.
    private func recordHealthRun(_ uuid: String, endedAt: Date, in database: IronroadDatabase) async throws {
        let submission = HealthActivitySubmission(
            submissionID: ActivityAwards.healthRecordID(workoutUUID: uuid), workoutUUID: uuid, sourceRevision: 1,
            activity: .running, startedAt: endedAt.addingTimeInterval(-1_800), endedAt: endedAt, activeSeconds: 1_800,
            distanceMetres: 5_000, averageWatts: nil, method: .performanceDistance, heartRateBaseXP: nil, formulaVersion: 6)
        _ = try await SQLiteHealthActivityStore(database: database, pilotDropRoll: { 0.999 })
            .record(submission, record: HealthActivities.validate(submission, now: endedAt), receivedAt: endedAt, for: .owner)
    }

    private func removeHealthRun(_ uuid: String, from database: IronroadDatabase) async throws {
        let entryID = ActivityAwards.activityID(foundingRecordID: ActivityAwards.healthRecordID(workoutUUID: uuid))
        #expect(try await SQLiteWorkoutHistoryStore(database: database, now: { now }).removeWorkout(id: entryID, for: .owner))
    }

    @Test("Deleting a run from the Log also takes back another device's copy of it", arguments: [0, 1.9])
    func deletingARunUnticksAnotherDevicesCopy(secondsApart: Double) async throws {
        let database = try IronroadDatabase.inMemory()
        let store = makeStore(database, source: try runCatalogueSource())
        let phone = "8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2", tablet = "9a3c52d1-7e9d-4a65-83ba-1e7c9d05f3a2"
        try await recordHealthRun(phone, endedAt: firstDay, in: database)
        let runs = [
            outing(id: phone, kind: .running, endedAt: firstDay, distanceMetres: 5_000),
            outing(id: tablet, kind: .running, endedAt: firstDay.addingTimeInterval(secondsApart), distanceMetres: 5_000)
        ]
        _ = try await store.recordOutings(DiaryOutingSubmission(outings: runs), at: now, for: .owner)
        #expect(task(try await store.diaries(at: now, for: .owner), "run.easy.only")?.isComplete == true)

        try await removeHealthRun(phone, from: database)

        #expect(task(try await store.diaries(at: now, for: .owner), "run.easy.only")?.isComplete == false)

        // A run at another time is its own, and ticks the task again.
        let next = outing(id: "7b1d63e2-7e9d-4a65-83ba-1e7c9d05f3a2", kind: .running,
                          endedAt: firstDay.addingTimeInterval(3), distanceMetres: 5_000)
        _ = try await store.recordOutings(DiaryOutingSubmission(outings: [next]), at: now, for: .owner)
        #expect(task(try await store.diaries(at: now, for: .owner), "run.easy.only")?.isComplete == true)
    }

    @Test("Deleting one of two recordings of a run leaves the other's tick alone")
    func aStandingRecordingKeepsTheTick() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = makeStore(database, source: try runCatalogueSource())
        let deleted = "8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2", standing = "9a3c52d1-7e9d-4a65-83ba-1e7c9d05f3a2"
        try await recordHealthRun(deleted, endedAt: firstDay, in: database)
        try await recordHealthRun(standing, endedAt: firstDay.addingTimeInterval(20), in: database)
        // Two devices' readings of one run, both stored before copies were recognised.
        try await database.writer.write { db in
            try db.execute(sql: """
                UPDATE activity_record SET window_start = window_start - 20, window_end = window_end - 20 WHERE record_id = ?
                """, arguments: [ActivityAwards.healthRecordID(workoutUUID: standing)])
        }
        let runs = [deleted, standing].map { outing(id: $0, kind: .running, endedAt: firstDay, distanceMetres: 5_000) }
        _ = try await store.recordOutings(DiaryOutingSubmission(outings: runs), at: now, for: .owner)

        try await removeHealthRun(deleted, from: database)

        #expect(task(try await store.diaries(at: now, for: .owner), "run.easy.only")?.isComplete == true)
    }

    @Test("A run from before Ironroad is kept and ticks nothing, and one that was recent when it came still counts",
          arguments: [(firstDay.addingTimeInterval(-400 * 86_400), false), (firstDay.addingTimeInterval(-29 * 86_400), true), (firstDay, true)])
    func olderOutingsTickNothing(endedAt: Date, ticks: Bool) async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedLibrary(database, pressLibrary)
        try await seedWorkout(database, id: "first", endedAt: firstDay.addingTimeInterval(0.7), exercises: [("press", [(100, 5, "normal")])])
        let store = makeStore(database, source: try runCatalogueSource())
        let run = outing(id: "8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2", kind: .running, endedAt: endedAt, distanceMetres: 5_000)

        let receipt = try await store.recordOutings(DiaryOutingSubmission(outings: [run]), at: now, for: .owner)

        #expect(receipt.recorded == 1)
        #expect(receipt.newlyCompleted == (ticks ? ["run.easy.only"] : []))
        #expect(task(try await store.diaries(at: now, for: .owner), "run.easy.only")?.isComplete == ticks)
        if !ticks {
            await #expect(throws: DiaryStoreError.tierIncomplete) {
                _ = try await store.claimReward(diary: "run", tier: .easy, at: now, for: .owner)
            }
        }
    }

    @Test("Deleting the first workout takes no tick from a run that came after it")
    func deletingTheFirstWorkoutKeepsTicks() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedLibrary(database, pressLibrary)
        try await seedWorkout(database, id: "first", endedAt: firstDay.addingTimeInterval(-90 * 86_400), exercises: [("press", [(100, 5, "normal")])])
        try await seedWorkout(database, id: "second", endedAt: firstDay, exercises: [("press", [(100, 5, "normal")])])
        let store = makeStore(database, source: try runCatalogueSource())
        let run = outing(id: "8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2", kind: .running,
                         endedAt: firstDay.addingTimeInterval(-60 * 86_400), distanceMetres: 5_000)
        _ = try await store.recordOutings(DiaryOutingSubmission(outings: [run]), at: now, for: .owner)
        try await database.writer.write { db in
            try db.execute(sql: "UPDATE workout_log SET deleted_at = ? WHERE workout_id = 'first'", arguments: [now.timeIntervalSince1970])
        }
        #expect(task(try await store.diaries(at: now, for: .owner), "run.easy.only")?.isComplete == true)
    }

    @Test("A second user's workout never ticks the first user's tasks, and their outings never cross either")
    func userIsolation() async throws {
        let database = try IronroadDatabase.inMemory()
        let userB = try UserID("user-b")
        try await seedLibrary(database, pressLibrary)
        try await seedWorkout(database, id: "w1", endedAt: firstDay, exercises: [("press", [(100, 5, "normal")])],
                              user: userB)
        let store = makeStore(database, source: try makeSource())
        _ = try await store.recordOutings(.init(outings: [
            outing(id: "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa", kind: .running, endedAt: now,
                  durationSeconds: 900, distanceMetres: 1_500)
        ]), at: now, for: userB)

        let payloadA = try await store.diaries(at: now, for: .owner)

        #expect(task(payloadA, "test.easy.lift-a")?.completedAt == nil)
        #expect(task(payloadA, "test.easy.short-run")?.completedAt == nil)
    }

    /// One phone can sign in as two people, and reads the same Health for both.
    @Test("An outing belongs to the player who was paid for it, or else to the first to send it")
    func outingBelongsToOnePlayer() async throws {
        let database = try IronroadDatabase.inMemory()
        let friend = try UserID("friend"), store = makeStore(database, source: try makeSource())
        func end(_ number: Int) -> Date { now.addingTimeInterval(Double(-number) * 3_600) }
        func send(_ number: Int, for user: UserID) async throws -> DiaryOutingReceipt {
            try await store.recordOutings(.init(outings: [
                outing(id: "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa\(number)", kind: .running, endedAt: end(number),
                       durationSeconds: 900, distanceMetres: 1_500)
            ]), at: now, for: user)
        }
        func pay(_ number: Int, to user: UserID) async throws {
            let source = HealthSessionTestSupport.endurance
            _ = try await SQLiteDerivedAwardStore(database: database).record(
                DerivedAwardRequest(awardID: "derived-aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa\(number)", source: source.id,
                                    skill: .endurance, xp: 500, occurredAt: end(number), formulaVersion: 1),
                source: source, receivedAt: now, for: user)
        }

        #expect(try await send(1, for: friend).recorded == 1)
        let refused = try await send(1, for: .owner)
        #expect(refused.recorded == 0 && refused.conflicts.count == 1 && refused.newlyCompleted.isEmpty)
        #expect(try await outingRowCount(database) == 0)

        // Sent under the friend's name by mistake, and still the owner's.
        #expect(try await send(2, for: friend).recorded == 1)
        try await pay(2, to: .owner)
        #expect(try await send(2, for: .owner).recorded == 1)

        try await pay(3, to: .owner)
        #expect(try await send(3, for: friend).conflicts.count == 1)
        #expect(try await outingRowCount(database, for: friend) == 2)
    }

    // MARK: - Body mass (Important: the bridge from the store's SQLiteBodyMassProvider to the judge)

    @Test("A configured body mass verifies a load-for-repetitions task")
    func configuredBodyMassTicksLoadTask() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedLibrary(database, pressLibrary)
        try await seedWorkout(database, id: "w1", endedAt: firstDay, exercises: [("press", [(65, 5, "normal")])])
        let store = makeStore(database, source: try makeSource(),
            bodyMass: SQLiteBodyMassProvider(database: database, configured: { _, _, _ in 80 }))

        let payload = try await store.diaries(at: now, for: .owner)

        // 65 kg is 0.8125 x an 80 kg body mass, clearing the 0.75x-for-5 bar.
        #expect(task(payload, "test.medium.press-ratio")?.completedAt == firstDay)
    }

    @Test("A measured weigh-in from the day before the workout also verifies a load-for-repetitions task")
    func measuredBodyMassTicksLoadTask() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedLibrary(database, pressLibrary)
        try await seedWorkout(database, id: "w1", endedAt: firstDay, exercises: [("press", [(65, 5, "normal")])])
        try await seedBodyMassReading(database, kilograms: 80, measuredAt: firstDay.addingTimeInterval(-86_400))
        let store = makeStore(database, source: try makeSource())

        let payload = try await store.diaries(at: now, for: .owner)

        #expect(task(payload, "test.medium.press-ratio")?.completedAt == firstDay)
    }

    @Test("With no body mass at all, a load-for-repetitions task stays incomplete with a body-mass progress message")
    func noBodyMassLeavesLoadTaskIncomplete() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedLibrary(database, pressLibrary)
        try await seedWorkout(database, id: "w1", endedAt: firstDay, exercises: [("press", [(65, 5, "normal")])])
        let store = makeStore(database, source: try makeSource())

        let payload = try await store.diaries(at: now, for: .owner)
        let pressRatio = task(payload, "test.medium.press-ratio")

        #expect(pressRatio?.completedAt == nil)
        #expect(pressRatio?.progress?.text == "Add your body weight in Settings to count this")
    }

    // MARK: - Pauses

    @Test("An open pause is closed at the read date and neutralises the week it covers")
    func openPauseNeutralisesItsWeek() async throws {
        let database = try IronroadDatabase.inMemory()
        let week0 = londonWeek(0)
        let week1 = londonWeek(1)
        let week2 = londonWeek(2)
        // Week 0 and week 2 each clear the 600s streak minimum on their own;
        // week 1 has no activity at all. Without the pause, week 1's empty
        // total would reset the streak to 0 and week 2 alone could only
        // reach 1 — never the 2-in-a-row target. The pause must neutralise
        // (skip, not reset) week 1 for week 2 to complete the task.
        try await seedOuting(database, id: "week0-yoga", kind: .yoga, startedAt: week0.addingTimeInterval(-700),
                             endedAt: week0, durationSeconds: 700)
        try await seedOuting(database, id: "week2-yoga", kind: .yoga, startedAt: week2.addingTimeInterval(-700),
                             endedAt: week2, durationSeconds: 700)
        // Open (`ended_at` NULL): closed at the read date below, which falls
        // inside week 1's calendar span so it cannot also swallow week 2.
        try await seedPause(database, id: "pause-1", startedAt: week1, endedAt: nil)
        let store = makeStore(database, source: try makeSource())
        let readDate = week1.addingTimeInterval(2 * 86_400)

        let payload = try await store.diaries(at: readDate, for: .owner)

        #expect(task(payload, "test.easy.two-weeks")?.completedAt == week2)
    }

    @Test("What a player did before the day they joined ticks nothing for them", arguments: [true, false])
    func beforeJoiningTicksNothing(isFriend: Bool) async throws {
        let database = try IronroadDatabase.inMemory(), user = isFriend ? try UserID("friend") : .owner
        // Early in 2027, after the rule began.
        let first = londonWeek(53), second = londonWeek(54)
        try await database.writer.write { db in
            try db.execute(sql: "INSERT INTO account (user_id, local_tag, joined_at) VALUES (?, ?, ?)",
                           arguments: [user.rawValue, String(repeating: "f", count: 64), second.timeIntervalSince1970])
        }
        for (id, end) in [("first", first), ("second", second)] {
            try await seedOuting(database, id: id, kind: .yoga, startedAt: end.addingTimeInterval(-700), endedAt: end, durationSeconds: 700, user: user)
        }
        let payload = try await makeStore(database, source: try makeSource()).diaries(at: second.addingTimeInterval(3_600), for: user)
        #expect(task(payload, "test.easy.two-weeks")?.completedAt == (isFriend ? nil : second))
    }

    @Test("A reversed pause row (end before start) is skipped rather than crashing")
    func reversedPauseRowIsSkipped() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedLibrary(database, pressLibrary)
        try await seedWorkout(database, id: "w1", endedAt: firstDay, exercises: [("press", [(100, 5, "normal")])])
        try await seedPause(database, id: "reversed", startedAt: now, endedAt: firstDay)
        let store = makeStore(database, source: try makeSource())

        let payload = try await store.diaries(at: now, for: .owner)

        #expect(task(payload, "test.easy.lift-a")?.completedAt == firstDay)
    }

    // MARK: - Outings

    @Test("Recording a new outing counts it as recorded")
    func recordOutingsRecordsNew() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = makeStore(database, source: try makeSource())
        let submission = DiaryOutingSubmission(outings: [
            outing(id: "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa", kind: .walking, endedAt: now, distanceMetres: 500)
        ])

        let receipt = try await store.recordOutings(submission, at: now, for: .owner)

        #expect(receipt.recorded == 1)
        #expect(receipt.duplicates == 0)
        #expect(receipt.conflicts.isEmpty)
        #expect(try await outingRowCount(database) == 1)
    }

    @Test("Recording the same outing twice counts the second as a duplicate")
    func recordOutingsDuplicate() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = makeStore(database, source: try makeSource())
        let submission = DiaryOutingSubmission(outings: [
            outing(id: "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa", kind: .walking, endedAt: now, distanceMetres: 500)
        ])
        _ = try await store.recordOutings(submission, at: now, for: .owner)

        let receipt = try await store.recordOutings(submission, at: now, for: .owner)

        #expect(receipt.recorded == 0)
        #expect(receipt.duplicates == 1)
        #expect(receipt.conflicts.isEmpty)
        #expect(try await outingRowCount(database) == 1)
    }

    @Test("Recording an outing id again with different content counts it as a conflict and leaves the stored row untouched")
    func recordOutingsConflict() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = makeStore(database, source: try makeSource())
        let id = "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa"
        _ = try await store.recordOutings(.init(outings: [
            outing(id: id, kind: .walking, endedAt: now, distanceMetres: 500)
        ]), at: now, for: .owner)

        let receipt = try await store.recordOutings(.init(outings: [
            outing(id: id, kind: .walking, endedAt: now, distanceMetres: 900)
        ]), at: now, for: .owner)

        #expect(receipt.recorded == 0)
        #expect(receipt.duplicates == 0)
        #expect(receipt.conflicts == [id])
        #expect(try await outingRowCount(database) == 1)
        let storedDistance = try await database.writer.read { db in
            try Double.fetchOne(db, sql: "SELECT distance_metres FROM diary_outing WHERE outing_id = ?", arguments: [id])
        }
        #expect(storedDistance == 500)
    }

    @Test("More outings than the submission limit are refused with too_many_outings, before any is written")
    func recordOutingsTooMany() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = makeStore(database, source: try makeSource())
        let template = outing(id: "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa", kind: .walking, endedAt: now, distanceMetres: 500)
        let submission = DiaryOutingSubmission(
            outings: Array(repeating: template, count: DiaryRules.default.maximumOutingsPerSubmission + 1))

        await #expect(throws: DiaryStoreError.invalid("too_many_outings")) {
            _ = try await store.recordOutings(submission, at: now, for: .owner)
        }
        #expect(try await outingRowCount(database) == 0)
    }

    @Test("An invalid outing refuses the whole batch with its reason, before any is written")
    func recordOutingsInvalidBatchRefused() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = makeStore(database, source: try makeSource())
        let submission = DiaryOutingSubmission(outings: [
            outing(id: "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa", kind: .walking, endedAt: now, distanceMetres: 500),
            outing(id: "not-a-uuid", kind: .running, endedAt: now, distanceMetres: 1_500)
        ])

        await #expect(throws: DiaryStoreError.invalid("invalid_id")) {
            _ = try await store.recordOutings(submission, at: now, for: .owner)
        }
        #expect(try await outingRowCount(database) == 0)
    }

    @Test("An outing that clears two distance tasks at once appears in newlyCompleted, in exact catalogue order")
    func recordOutingsNewlyCompleted() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = makeStore(database, source: try makeSource())
        let submission = DiaryOutingSubmission(outings: [
            outing(id: "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa", kind: .running, endedAt: now,
                  durationSeconds: 1_800, distanceMetres: 3_500)
        ])

        let receipt = try await store.recordOutings(submission, at: now, for: .owner)

        #expect(receipt.newlyCompleted == ["test.easy.short-run", "test.easy.long-run"])
    }

    @Test("A stored outing whose kind no longer parses is skipped, not thrown, so other outings still tick")
    func unparseableOutingKindIsSkipped() async throws {
        let database = try IronroadDatabase.inMemory()
        try await database.writer.write { db in
            try db.execute(sql: """
                INSERT INTO diary_outing (user_id, outing_id, kind, started_at, ended_at, duration_seconds,
                    distance_metres, ascent_metres, payload_json, recorded_at)
                VALUES (?, ?, 'unicycling', ?, ?, ?, ?, NULL, '{}', ?)
                """, arguments: [UserID.owner.rawValue, "bad-kind-outing",
                                  now.addingTimeInterval(-1_800).timeIntervalSince1970, now.timeIntervalSince1970,
                                  1_800, 1_500, now.timeIntervalSince1970])
        }
        let submission = DiaryOutingSubmission(outings: [
            outing(id: "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa", kind: .running, endedAt: now,
                  durationSeconds: 900, distanceMetres: 1_500)
        ])
        let store = makeStore(database, source: try makeSource())

        let receipt = try await store.recordOutings(submission, at: now, for: .owner)

        #expect(receipt.newlyCompleted.contains("test.easy.short-run"))
    }

    // MARK: - Acknowledgements

    @Test("Acknowledging a notice clears it and returns the acknowledged count")
    func acknowledgeClearsNotice() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedLibrary(database, pressLibrary)
        try await seedWorkout(database, id: "w1", endedAt: firstDay, exercises: [("press", [(100, 5, "normal")])])
        let store = makeStore(database, source: try makeSource())
        let before = try await store.diaries(at: now, for: .owner)
        #expect(before.notices.contains { $0.taskID == "test.easy.lift-a" })

        let receipt = try await store.acknowledge(.init(taskIDs: ["test.easy.lift-a"]), at: now, for: .owner)

        #expect(receipt.acknowledged == 1)
        let after = try await store.diaries(at: now, for: .owner)
        #expect(after.notices.contains { $0.taskID == "test.easy.lift-a" } == false)
    }

    @Test("Acknowledging more task ids than the limit is refused with too_many_task_ids")
    func acknowledgeTooManyTaskIDs() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = makeStore(database, source: try makeSource())
        let tooMany = (0..<(DiaryRules.default.maximumAcknowledgedTasks + 1)).map { "task-\($0)" }

        await #expect(throws: DiaryStoreError.invalid("too_many_task_ids")) {
            _ = try await store.acknowledge(.init(taskIDs: tooMany), at: now, for: .owner)
        }
    }

    // MARK: - Notices

    @Test("A notice announces once, stays hidden once acknowledged, and announces again only for new evidence")
    func noticesAnnounceOnceAndAgainOnlyForNewEvidence() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedLibrary(database, pressLibrary)
        try await seedWorkout(database, id: "w1", endedAt: firstDay, exercises: [("press", [(100, 5, "normal")])])
        let store = makeStore(database, source: try makeSource())

        let firstRead = try await store.diaries(at: now, for: .owner)
        #expect(firstRead.notices.contains { $0.taskID == "test.easy.lift-a" })

        _ = try await store.acknowledge(.init(taskIDs: ["test.easy.lift-a"]), at: now, for: .owner)
        let secondRead = try await store.diaries(at: now, for: .owner)
        #expect(secondRead.notices.contains { $0.taskID == "test.easy.lift-a" } == false)

        // Genuinely new evidence: w1 is gone, and w2 — a different workout —
        // is what ticks the task now, so its evidenceRef is disjoint from
        // what the notice state remembers.
        try await markDeleted(database, workoutID: "w1", at: now)
        try await seedWorkout(database, id: "w2", endedAt: firstDay.addingTimeInterval(86_400),
            exercises: [("press", [(100, 5, "normal")])])
        let thirdRead = try await store.diaries(at: now.addingTimeInterval(200), for: .owner)

        #expect(thirdRead.notices.contains { $0.taskID == "test.easy.lift-a" })
        #expect(task(thirdRead, "test.easy.lift-a")?.completedAt == firstDay.addingTimeInterval(86_400))
    }

    // MARK: - Strikes

    @Test("Striking a ticked task unticks it and shows the struck-out evidence")
    func strikeUnticksAndShowsStrike() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedLibrary(database, pressLibrary)
        try await seedWorkout(database, id: "w1", endedAt: firstDay, exercises: [("press", [(100, 5, "normal")])])
        let store = makeStore(database, source: try makeSource())
        _ = try await store.diaries(at: now, for: .owner)

        let payload = try await store.strike(taskID: "test.easy.lift-a", at: now, for: .owner)

        let lift = task(payload, "test.easy.lift-a")
        #expect(lift?.completedAt == nil)
        #expect(lift?.strike?.evidence.contains("Press") == true)
        #expect(lift?.strike?.struckAt == now)
    }

    @Test("Restoring a struck task ticks it again")
    func restoreTicksAgain() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedLibrary(database, pressLibrary)
        try await seedWorkout(database, id: "w1", endedAt: firstDay, exercises: [("press", [(100, 5, "normal")])])
        let store = makeStore(database, source: try makeSource())
        _ = try await store.diaries(at: now, for: .owner)
        _ = try await store.strike(taskID: "test.easy.lift-a", at: now, for: .owner)

        let payload = try await store.restore(taskID: "test.easy.lift-a", at: now.addingTimeInterval(60), for: .owner)

        let lift = task(payload, "test.easy.lift-a")
        #expect(lift?.completedAt == firstDay)
        #expect(lift?.strike == nil)
    }

    @Test("A strike survives its evidence vanishing; restore still removes it once a second workout re-ticks the task")
    func strikeOnVanishedEvidenceIsHarmless() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedLibrary(database, pressLibrary)
        try await seedWorkout(database, id: "w1", endedAt: firstDay, exercises: [("press", [(100, 5, "normal")])])
        let store = makeStore(database, source: try makeSource())
        let firstTick = try await store.diaries(at: now, for: .owner)
        #expect(firstTick.notices.contains { $0.taskID == "test.easy.lift-a" })
        let struck = try await store.strike(taskID: "test.easy.lift-a", at: now, for: .owner)
        #expect(task(struck, "test.easy.lift-a")?.completedAt == nil)
        #expect(task(struck, "test.easy.lift-a")?.strike != nil)

        try await markDeleted(database, workoutID: "w1", at: now)
        try await seedWorkout(database, id: "w2", endedAt: firstDay.addingTimeInterval(86_400),
            exercises: [("press", [(100, 5, "normal")])])
        let ticked = try await store.diaries(at: now.addingTimeInterval(120), for: .owner)
        #expect(task(ticked, "test.easy.lift-a")?.completedAt == firstDay.addingTimeInterval(86_400))

        let restored = try await store.restore(taskID: "test.easy.lift-a", at: now.addingTimeInterval(180), for: .owner)

        #expect(task(restored, "test.easy.lift-a")?.strike == nil)
        #expect(task(restored, "test.easy.lift-a")?.completedAt == firstDay.addingTimeInterval(86_400))
        // Ruling, 23 September: a person's own restore never raises a fresh
        // "Well done!" even though w2 is, from the general judge's
        // standpoint, genuinely new evidence disjoint from whatever the
        // task's notice state last held — without the forced-seen write in
        // `materialise`, this would show up as a brand-new notice.
        #expect(restored.notices.contains { $0.taskID == "test.easy.lift-a" } == false)

        // Review Focus 5: the first restore must actually have deleted the
        // strike row(s) — a restore that deletes nothing would leave this
        // second call free to "succeed" again instead of finding no strike
        // on record.
        await #expect(throws: DiaryStoreError.taskNotStruck) {
            _ = try await store.restore(taskID: "test.easy.lift-a", at: now.addingTimeInterval(240), for: .owner)
        }
    }

    @Test("Striking a task ticked by a Health-duplicated activity writes one strike row per linked id; restore removes all of them")
    func strikeOnDuplicatedActivityWritesOneRowPerLinkedID() async throws {
        // Ruling: `strike` must insert every id in `completion.linkedRefs`,
        // not just `completion.evidenceRef` — a task ticked by two Health
        // copies of one run should strike both ids, so whichever copy wins
        // a later survivor re-election still reads as struck, and `restore`
        // must remove every row it wrote, not merely one.
        let database = try IronroadDatabase.inMemory()
        for (id, distance) in [("h1", 1_200.0), ("h2", 1_100.0)] {
            let payload = DiaryOutingPayload(id: id, kind: .running, startedAt: firstDay.addingTimeInterval(-1_800),
                endedAt: firstDay, durationSeconds: 1_800, distanceMetres: distance, ascentMetres: nil)
            let json = String(decoding: try APIJSONCoding.encode(payload), as: UTF8.self)
            try await database.writer.write { db in
                try db.execute(sql: """
                    INSERT INTO diary_outing (user_id, outing_id, kind, started_at, ended_at, duration_seconds,
                        distance_metres, ascent_metres, payload_json, recorded_at)
                    VALUES ('owner', ?, 'running', ?, ?, ?, ?, NULL, ?, ?)
                    """, arguments: [id, firstDay.addingTimeInterval(-1_800).timeIntervalSince1970,
                        firstDay.timeIntervalSince1970, 1_800.0, distance, json, firstDay.timeIntervalSince1970])
            }
        }
        let store = makeStore(database, source: try makeSource())
        let ticked = try await store.diaries(at: now, for: .owner)
        #expect(task(ticked, "test.easy.short-run")?.completedAt != nil)

        _ = try await store.strike(taskID: "test.easy.short-run", at: now, for: .owner)
        let afterStrike = try await database.writer.read { db in
            try Int.fetchOne(db, sql: """
                SELECT COUNT(*) FROM diary_strike WHERE user_id = 'owner' AND task_id = 'test.easy.short-run'
                """) ?? 0
        }
        #expect(afterStrike == 2)

        _ = try await store.restore(taskID: "test.easy.short-run", at: now.addingTimeInterval(60), for: .owner)
        let afterRestore = try await database.writer.read { db in
            try Int.fetchOne(db, sql: """
                SELECT COUNT(*) FROM diary_strike WHERE user_id = 'owner' AND task_id = 'test.easy.short-run'
                """) ?? 0
        }
        #expect(afterRestore == 0)
    }

    @Test("Striking a task that is not currently ticked throws taskNotDone")
    func strikeOnUntickedTaskThrowsTaskNotDone() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = makeStore(database, source: try makeSource())
        await #expect(throws: DiaryStoreError.taskNotDone) {
            _ = try await store.strike(taskID: "test.easy.lift-a", at: now, for: .owner)
        }
    }

    @Test("Restoring a task with no strike on record throws taskNotStruck")
    func restoreWithoutStrikeThrowsTaskNotStruck() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = makeStore(database, source: try makeSource())
        await #expect(throws: DiaryStoreError.taskNotStruck) {
            _ = try await store.restore(taskID: "test.easy.lift-a", at: now, for: .owner)
        }
    }

    @Test("Striking or restoring an unknown task throws notFound")
    func strikeAndRestoreUnknownTaskThrowNotFound() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = makeStore(database, source: try makeSource())
        await #expect(throws: DiaryStoreError.notFound) {
            _ = try await store.strike(taskID: "nope.easy.ghost", at: now, for: .owner)
        }
        await #expect(throws: DiaryStoreError.notFound) {
            _ = try await store.restore(taskID: "nope.easy.ghost", at: now, for: .owner)
        }
    }

    @Test("A strike, notice and claim naming a task and tier a republish deletes are ignored, and the claim stays recorded")
    func retiredTaskLeavesOrphansHarmless() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedLibrary(database, pressLibrary)
        try await seedWorkout(database, id: "w1", endedAt: firstDay, exercises: [("press", [(60, 5, "normal")])])

        let oldDocument = ContentDocument(
            diaries: [
                DiaryRow(id: "test", position: 1, name: "Test", motto: "Keep moving forward.", icon: "barbell"),
                DiaryRow(id: "retired", position: 2, name: "Retired", motto: "Keep moving forward.", icon: "barbell")
            ],
            movements: [MovementRow(id: "press", types: "weight_reps", allOf: "press")],
            tasks: [
                DiaryTaskRow(id: "test.easy.lift-a", diaryID: "test", tier: "easy", position: 1,
                            text: "Log a working set of the press.", checkKind: "log_lift", movement: "press"),
                DiaryTaskRow(id: "retired.easy.only-task", diaryID: "retired", tier: "easy", position: 1,
                            text: "Log a working set of the press.", checkKind: "log_lift", movement: "press")
            ],
            rewards: [DiaryRewardRow(diaryID: "retired", tier: "easy", itemID: "lamp_lesser", quantity: 1)])
        let source = DiaryCatalogueSource(version: 1, catalogue: try DiaryCatalogue(document: oldDocument))
        let store = makeStore(database, source: source)

        _ = try await store.diaries(at: now, for: .owner)
        let claim = try await store.claimReward(diary: "retired", tier: .easy, at: now, for: .owner)
        #expect(claim.duplicate == false)
        _ = try await store.strike(taskID: "retired.easy.only-task", at: now, for: .owner)
        #expect(try await claimRowCount(database) == 1)

        let newDocument = ContentDocument(
            diaries: [DiaryRow(id: "test", position: 1, name: "Test", motto: "Keep moving forward.", icon: "barbell")],
            movements: [MovementRow(id: "press", types: "weight_reps", allOf: "press")],
            tasks: [DiaryTaskRow(id: "test.easy.lift-a", diaryID: "test", tier: "easy", position: 1,
                                 text: "Log a working set of the press.", checkKind: "log_lift", movement: "press")],
            rewards: [])
        source.replace(with: .init(version: 2, catalogue: try DiaryCatalogue(document: newDocument)))

        let payload = try await store.diaries(at: now, for: .owner)
        #expect(payload.diaries.map(\.id) == ["test"])
        #expect(task(payload, "test.easy.lift-a")?.completedAt == firstDay)
        #expect(try await claimRowCount(database) == 1)
    }

    // MARK: - Reward claims

    @Test("Claiming an incomplete tier throws tierIncomplete")
    func claimIncompleteTierThrows() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = makeStore(database, source: try makeSource())
        await #expect(throws: DiaryStoreError.tierIncomplete) {
            _ = try await store.claimReward(diary: "claim", tier: .easy, at: now, for: .owner)
        }
    }

    @Test("Claiming a well-shaped but unknown diary throws notFound and writes no claim row")
    func claimUnknownDiaryThrowsNotFound() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = makeStore(database, source: try makeSource())

        // "nope" parses as a valid `DiaryID` (it is shaped like one) but
        // names no diary the catalogue knows, unlike "claim" above, which
        // is shaped the same way but has zero completed tasks.
        await #expect(throws: DiaryStoreError.notFound) {
            _ = try await store.claimReward(diary: "nope", tier: .easy, at: now, for: .owner)
        }
        #expect(try await claimRowCount(database) == 0)
    }

    @Test("Completing the tier and claiming credits each reward line's own quantity to the bag and records the claim")
    func claimCompleteTierCreditsRewardByQuantity() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedLibrary(database, pressLibrary)
        try await seedWorkout(database, id: "w1", endedAt: firstDay, exercises: [("press", [(100, 5, "normal")])])
        let store = makeStore(database, source: try makeSource())

        let receipt = try await store.claimReward(diary: "claim", tier: .easy, at: now, for: .owner)

        #expect(receipt.duplicate == false)
        #expect(receipt.items.map(\.itemID) == ["lamp_lesser"])
        #expect(receipt.items.map(\.quantity) == [claimRewardQuantity])
        #expect(receipt.claimedAt == now)
        #expect(try await bagQuantity(database, item: "lamp_lesser") == claimRewardQuantity)
    }

    @Test("A second claim of an already-claimed tier returns duplicate and credits nothing more")
    func secondClaimIsDuplicate() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedLibrary(database, pressLibrary)
        try await seedWorkout(database, id: "w1", endedAt: firstDay, exercises: [("press", [(100, 5, "normal")])])
        let store = makeStore(database, source: try makeSource())
        let first = try await store.claimReward(diary: "claim", tier: .easy, at: now, for: .owner)

        let later = now.addingTimeInterval(3_600)
        let second = try await store.claimReward(diary: "claim", tier: .easy, at: later, for: .owner)

        #expect(second.duplicate == true)
        #expect(second.claimedAt == first.claimedAt)
        #expect(second.items.map(\.quantity) == [claimRewardQuantity])
        #expect(try await bagQuantity(database, item: "lamp_lesser") == claimRewardQuantity)
    }

    @Test("A claim is kept forever, even once its task unticks live")
    func claimSurvivesUntick() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedLibrary(database, pressLibrary)
        try await seedWorkout(database, id: "w1", endedAt: firstDay, exercises: [("press", [(100, 5, "normal")])])
        let store = makeStore(database, source: try makeSource())
        let claim = try await store.claimReward(diary: "claim", tier: .easy, at: now, for: .owner)
        #expect(claim.duplicate == false)

        _ = try await store.strike(taskID: "claim.easy.only", at: now.addingTimeInterval(60), for: .owner)
        let payload = try await store.diaries(at: now.addingTimeInterval(60), for: .owner)

        let tier = payload.diaries.first { $0.id == "claim" }?.tiers.first { $0.tier == .easy }
        #expect(tier?.reward.claimedAt == now)
        #expect(tier?.reward.claimable == false)
        #expect(task(payload, "claim.easy.only")?.completedAt == nil)
        #expect(try await claimRowCount(database) == 1)
        #expect(try await bagQuantity(database, item: "lamp_lesser") == claimRewardQuantity)
    }

    @Test("A stored claim row whose diary or tier no longer parses throws rather than being silently dropped")
    func corruptClaimRowThrows() async throws {
        let database = try IronroadDatabase.inMemory()
        try await database.writer.write { db in
            // A space makes this shape-invalid under `DiaryID`'s validation,
            // unlike a hyphenated string such as "nope", which is a
            // well-shaped (if unknown) id now that ids are free text rather
            // than a closed case list — that scenario is `claimReward`'s
            // `notFound`, not a corrupt row, and is covered separately.
            try db.execute(sql: """
                INSERT INTO diary_reward_claim (user_id, diary_id, tier, claimed_at, items_json)
                VALUES (?, ?, ?, ?, ?)
                """, arguments: [UserID.owner.rawValue, "not a diary", "easy", now.timeIntervalSince1970, "[]"])
        }
        let store = makeStore(database, source: try makeSource())

        await #expect(throws: SQLiteDiaryStoreError.corruptClaim) {
            _ = try await store.diaries(at: now, for: .owner)
        }
    }

    // MARK: - Achievement points

    /// Two Elite tasks, 50 points each: together, the first rank.
    private func eliteSource() throws -> DiaryCatalogueSource {
        DiaryCatalogueSource(version: 1, catalogue: try DiaryCatalogue(document: ContentDocument(
            diaries: [DiaryRow(id: "test", position: 1, name: "Test", motto: "Keep moving forward.", icon: "barbell")],
            movements: [MovementRow(id: "press", types: "weight_reps", allOf: "press"),
                        MovementRow(id: "curl", types: "weight_reps", allOf: "curl")],
            tasks: ([("press", 1), ("curl", 2)] as [(String, Int)]).map { movement, position in
                DiaryTaskRow(id: "test.elite.\(movement)", diaryID: "test", tier: "elite", position: position,
                             text: "Log a working set.", checkKind: "log_lift", movement: movement)
            })))
    }

    private func rankCount(_ database: IronroadDatabase, for user: UserID = .owner) async throws -> Int {
        try await database.writer.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM achievement_rank WHERE user_id = ?", arguments: [user.rawValue]) ?? 0
        }
    }

    @Test("The score and its rank follow the ticks up and down, and a rank won back has no second page")
    func achievementScoreAndRank() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedLibrary(database, pressLibrary + [("curl", "Curl", "weight_reps", "biceps", false)])
        try await seedWorkout(database, id: "w1", endedAt: firstDay, exercises: [("press", [(100, 5, "normal")])])
        let store = makeStore(database, source: try eliteSource())
        let first = AchievementScore.ranks[0]

        let before = try #require(try await store.diaries(at: now, for: .owner).score)
        #expect(before.points == 50 && before.rank == 0 && before.newRankID == nil)
        #expect(before.nextRankName == first.name)
        #expect(try await rankCount(database) == 0)

        // The second lift reaches the first rank. Seeing the tick is not seeing
        // the rank: it stays new, however often it is read, until it has been shown.
        try await seedWorkout(database, id: "w2", endedAt: now.addingTimeInterval(60),
                              exercises: [("curl", [(20, 5, "normal")])])
        let reached = try #require(try await store.diaries(at: now.addingTimeInterval(120), for: .owner).score)
        #expect(reached.points == 100 && reached.rankName == first.name && reached.newRankID == "rank.1")
        #expect(try await store.diaries(at: now.addingTimeInterval(180), for: .owner).score == reached)
        _ = try await store.acknowledge(.init(taskIDs: ["test.elite.curl"]), at: now.addingTimeInterval(240), for: .owner)
        #expect(try await store.diaries(at: now.addingTimeInterval(300), for: .owner).score == reached)
        _ = try await store.acknowledge(.init(taskIDs: ["rank.1"]), at: now.addingTimeInterval(310), for: UserID("friend"))
        #expect(try await store.diaries(at: now.addingTimeInterval(315), for: .owner).score == reached)
        #expect(try await store.acknowledge(.init(taskIDs: ["rank.1"]), at: now.addingTimeInterval(320), for: .owner).acknowledged == 1)
        #expect(try await store.diaries(at: now.addingTimeInterval(330), for: .owner).score?.newRankID == nil)

        try await markDeleted(database, workoutID: "w2", at: now.addingTimeInterval(360))
        let fallen = try #require(try await store.diaries(at: now.addingTimeInterval(420), for: .owner).score)
        #expect(fallen.points == 50 && fallen.rank == 0 && fallen.hasFallen && fallen.newRankID == nil)

        // Won back, it has been shown already; and nobody else has it.
        try await seedWorkout(database, id: "w3", endedAt: now.addingTimeInterval(480),
                              exercises: [("curl", [(20, 5, "normal")])])
        let again = try #require(try await store.diaries(at: now.addingTimeInterval(540), for: .owner).score)
        #expect(again.points == 100 && again.rankName == first.name && !again.hasFallen && again.newRankID == nil)
        #expect(try await rankCount(database) == 1)
        let other = try #require(try await store.diaries(at: now.addingTimeInterval(540), for: UserID("friend")).score)
        #expect(other.points == 0 && other.rank == 0 && !other.hasFallen)

        let paid = try await database.writer.read { db in
            try [Int.fetchOne(db, sql: "SELECT COUNT(*) FROM bag_item"), Int.fetchOne(db, sql: "SELECT COUNT(*) FROM xp_award")]
        }
        #expect(paid == [0, 3])
    }

    @Test("What was ticked before there were points counts from the first reading, and its rank is shown once")
    func earlierTicksCount() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedLibrary(database, pressLibrary + [("curl", "Curl", "weight_reps", "biceps", false)])
        try await seedWorkout(database, id: "w1", endedAt: firstDay,
                              exercises: [("press", [(100, 5, "normal")]), ("curl", [(20, 5, "normal")])])
        let store = makeStore(database, source: try eliteSource())
        _ = try await store.diaries(at: now, for: .owner)
        // As a server from before the points left it.
        try await database.writer.write { db in try db.execute(sql: "DELETE FROM achievement_rank") }

        let score = try #require(try await store.diaries(at: now.addingTimeInterval(60), for: .owner).score)
        #expect(score.points == 100 && score.rankName == AchievementScore.ranks[0].name)
        #expect(score.newRankID == "rank.1")
    }
}
