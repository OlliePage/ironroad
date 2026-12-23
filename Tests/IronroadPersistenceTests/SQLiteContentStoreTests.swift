import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing

@testable import IronroadPersistence

private let now = Date(timeIntervalSince1970: 1_788_100_000)

/// One diary, one `log_lift` task and one reward line, with every id
/// overridable so a test can build two documents that differ only in the
/// one way it cares about. No real task id or diary, per the plan's Global
/// Constraints — every id and movement below is invented for these tests
/// alone.
private func document(
    taskID: String = "gen.easy.a", diaryID: String = "gen", movementID: String = "press",
    text: String = "Log a working set of the press.", rewardItem: String = "lamp_lesser"
) -> ContentDocument {
    ContentDocument(
        diaries: [DiaryRow(id: diaryID, position: 1, name: "Generic", motto: "Keep moving forward.", icon: "barbell")],
        movements: [MovementRow(id: movementID, types: "weight_reps", allOf: movementID)],
        tasks: [DiaryTaskRow(id: taskID, diaryID: diaryID, tier: "easy", position: 1, text: text,
                             checkKind: "log_lift", movement: movementID)],
        rewards: [DiaryRewardRow(diaryID: diaryID, tier: "easy", itemID: rewardItem, quantity: 1)])
}

private func contentVersionCount(_ database: IronroadDatabase) async throws -> Int {
    try await database.writer.read { db in
        try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM content_version") ?? 0
    }
}

@Suite("SQLite content store")
struct SQLiteContentStoreTests {

    @Test("A valid publish becomes version 1, switches the source, and a diary read shows the new task")
    func validPublishSwitchesTheSource() async throws {
        let database = try IronroadDatabase.inMemory()
        let initialCatalogue = try DiaryCatalogue(document: document(taskID: "gen.easy.old"))
        let source = DiaryCatalogueSource(version: 0, catalogue: initialCatalogue)
        let contentStore = SQLiteContentStore(database: database, source: source)
        let diaryStore = SQLiteDiaryStore(database: database, bodyMass: SQLiteBodyMassProvider(database: database),
            source: source, enabled: true)

        let receipt = try await contentStore.publish(document(taskID: "gen.easy.new"), at: now)

        #expect(receipt.version == 1)
        #expect(receipt.diaries == 1)
        #expect(receipt.tasks == 1)
        #expect(source.current.version == 1)
        #expect(source.current.catalogue.task("gen.easy.new") != nil)

        let payload = try await diaryStore.diaries(at: now, for: .owner)
        #expect(payload.catalogueVersion == 1)
        let taskIDs = Set(payload.diaries.flatMap(\.tiers).flatMap(\.tasks).map(\.id))
        #expect(taskIDs == ["gen.easy.new"])
    }

    @Test("An invalid document answers .invalid with the checker's problems, and stores nothing")
    func invalidPublishStoresNothing() async throws {
        let database = try IronroadDatabase.inMemory()
        let source = DiaryCatalogueSource(version: 0, catalogue: .builtIn)
        let store = SQLiteContentStore(database: database, source: source)
        var badDocument = document()
        badDocument.schemaVersion = 2

        await #expect(throws: ContentStoreError.invalid([
            ContentProblem(table: "document", row: "", message: "schema version 2 is not supported")
        ])) {
            _ = try await store.publish(badDocument, at: now)
        }
        #expect(try await contentVersionCount(database) == 0)
        #expect(source.current.version == 0)
    }

    @Test("Publishing the same document twice answers the same version with empty lists, storing nothing new")
    func identicalPublishAnswersExistingVersionWithEmptyLists() async throws {
        let database = try IronroadDatabase.inMemory()
        let source = DiaryCatalogueSource(version: 0, catalogue: .builtIn)
        let store = SQLiteContentStore(database: database, source: source)
        let doc = document()
        let first = try await store.publish(doc, at: now)

        let second = try await store.publish(doc, at: now.addingTimeInterval(3_600))

        #expect(second.version == first.version)
        #expect(second.added.isEmpty)
        #expect(second.changed.isEmpty)
        #expect(second.removed.isEmpty)
        #expect(try await contentVersionCount(database) == 1)
    }

    @Test("added, changed and removed compare task rows against the document currently served")
    func addedChangedAndRemovedCompareAgainstTheServedDocument() async throws {
        let database = try IronroadDatabase.inMemory()
        let initialDocument = ContentDocument(
            diaries: [DiaryRow(id: "gen", position: 1, name: "Generic", motto: "Keep moving forward.", icon: "barbell")],
            movements: [MovementRow(id: "press", types: "weight_reps", allOf: "press")],
            tasks: [
                DiaryTaskRow(id: "gen.easy.a", diaryID: "gen", tier: "easy", position: 1, text: "Task A.",
                            checkKind: "log_lift", movement: "press"),
                DiaryTaskRow(id: "gen.easy.b", diaryID: "gen", tier: "easy", position: 2, text: "Task B.",
                            checkKind: "log_lift", movement: "press")
            ],
            rewards: [DiaryRewardRow(diaryID: "gen", tier: "easy", itemID: "lamp_lesser", quantity: 1)])
        let source = DiaryCatalogueSource(version: 0, catalogue: try DiaryCatalogue(document: initialDocument))
        let store = SQLiteContentStore(database: database, source: source)

        let nextDocument = ContentDocument(
            diaries: initialDocument.diaries,
            movements: initialDocument.movements,
            tasks: [
                DiaryTaskRow(id: "gen.easy.b", diaryID: "gen", tier: "easy", position: 2, text: "Task B, changed.",
                            checkKind: "log_lift", movement: "press"),
                DiaryTaskRow(id: "gen.easy.c", diaryID: "gen", tier: "easy", position: 3, text: "Task C.",
                            checkKind: "log_lift", movement: "press")
            ],
            rewards: initialDocument.rewards)

        let receipt = try await store.publish(nextDocument, at: now)

        #expect(receipt.added == ["gen.easy.c"])
        #expect(receipt.changed == ["gen.easy.b"])
        #expect(receipt.removed == ["gen.easy.a"])
    }

    @Test("A new SQLiteStoreSet over the same database file starts at the already-published version")
    func restartKeepsThePublishedList() async throws {
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent("content-store-restart-\(UUID().uuidString).sqlite").path
        defer { try? FileManager.default.removeItem(atPath: path) }

        let firstDatabase = try IronroadDatabase(path: path)
        let firstSource = DiaryCatalogueSource(version: 0, catalogue: try DiaryCatalogue(document: document(taskID: "gen.easy.old")))
        let firstStore = SQLiteContentStore(database: firstDatabase, source: firstSource)
        _ = try await firstStore.publish(document(taskID: "gen.easy.new"), at: now)

        // A fresh `IronroadDatabase` over the same file simulates a server
        // restart; `SQLiteStoreSet`'s own boot logic is what is under test
        // here, not this test's own `firstSource`.
        let secondDatabase = try IronroadDatabase(path: path)
        let storeSet = SQLiteStoreSet(database: secondDatabase, user: .owner, energyXPDeadlinePolicy: .default,
            refreshExerciseTemplates: { [] })

        #expect(storeSet.diaryCatalogueSource.current.version == 1)
        #expect(storeSet.diaryCatalogueSource.current.catalogue.task("gen.easy.new") != nil)
        #expect(storeSet.contentFallback == nil)
    }

    @Test("Published content remains authoritative until the expanded task list is explicitly published")
    func expandedContentRequiresPublishAndSurvivesBoot() async throws {
        let database = try IronroadDatabase.inMemory()
        let old = document(taskID: "gen.easy.old")
        let source = DiaryCatalogueSource(version: 0, catalogue: try DiaryCatalogue(document: old))
        let publisher = SQLiteContentStore(database: database, source: source)
        _ = try await publisher.publish(old, at: now)
        var expanded = old
        for index in 1...5 {
            expanded.tasks.append(DiaryTaskRow(id: "gen.easy.added-\(index)", diaryID: "gen", tier: "easy",
                position: index + 1, text: "Press \(index + 5) times in one set.", checkKind: "reps_in_one_set",
                movement: "press", repetitions: index + 5))
        }
        let before = SQLiteStoreSet(database: database, user: .owner, energyXPDeadlinePolicy: .default,
            refreshExerciseTemplates: { [] })
        #expect(before.diaryCatalogueSource.current.catalogue.document == old)
        #expect(before.diaryCatalogueSource.current.catalogue.tasks.count == 1)
        let receipt = try await publisher.publish(expanded, at: now.addingTimeInterval(10))
        #expect(receipt.version == 2)
        let after = SQLiteStoreSet(database: database, user: .owner, energyXPDeadlinePolicy: .default,
            refreshExerciseTemplates: { [] })
        #expect(after.diaryCatalogueSource.current.version == 2)
        #expect(after.diaryCatalogueSource.current.catalogue.document == expanded)
        #expect(after.contentFallback == nil)
        #expect(after.diaryCatalogueSource.current.catalogue.rewards(diary: "gen", tier: .easy)
            == before.diaryCatalogueSource.current.catalogue.rewards(diary: "gen", tier: .easy))
    }

    @Test("The list published before rides and mindful time existed still loads and still serves its own diaries")
    func listPublishedBeforeTheNewKindsStillLoads() async throws {
        let newKinds: Set<String> = [
            DiaryOutingKind.cycling.rawValue, DiaryOutingKind.indoorCycling.rawValue, DiaryOutingKind.mindful.rawValue
        ]
        let full = DiaryCatalogue.builtIn.document
        var older = full
        older.tasks = full.tasks.filter { newKinds.isDisjoint(with: ContentList.split($0.activities)) }
        let kept = Set(older.tasks.map(\.diaryID))
        older.diaries = full.diaries.filter { kept.contains($0.id) }
        older.rewards = full.rewards.filter { kept.contains($0.diaryID) }

        let database = try IronroadDatabase.inMemory()
        let source = DiaryCatalogueSource(version: 0, catalogue: .builtIn)
        let publisher = SQLiteContentStore(database: database, source: source)
        _ = try await publisher.publish(older, at: now)

        let booted = SQLiteStoreSet(database: database, user: .owner, energyXPDeadlinePolicy: .default,
            refreshExerciseTemplates: { [] })
        #expect(booted.contentFallback == nil)
        #expect(booted.diaryCatalogueSource.current.version == 1)
        #expect(booted.diaryCatalogueSource.current.catalogue.document == older)

        // Publishing the list in this build then only adds to it.
        let receipt = try await publisher.publish(full, at: now.addingTimeInterval(10))
        #expect(receipt.changed.isEmpty && receipt.removed.isEmpty)
        #expect(Set(receipt.added) == Set(full.tasks.map(\.id)).subtracting(older.tasks.map(\.id)))
    }

    @Test("Concurrent reads while publishing only ever see one whole catalogue version, ticked consistently with it")
    func readDuringPublishSeesOneWholeList() async throws {
        let database = try IronroadDatabase.inMemory()
        // Both documents describe the same kind of task (a `log_lift` on
        // "press") under different task ids, and one real workout that
        // ticks whichever one is current — so a torn read that pairs the
        // wrong catalogue version with the wrong tick state is caught
        // (Review Focus 3: the loose `taskIDs == a || taskIDs == b` this
        // replaces could never fail, since each document names only one
        // task and a `Snapshot` is always a whole struct copy).
        try await database.writer.write { db in
            try db.execute(sql: """
                INSERT INTO exercise_template (id, title, type, primary_muscle_group, secondary_muscle_groups, is_custom, fetched_at)
                VALUES ('press', 'Press', 'weight_reps', 'chest', '[]', 0, ?)
                """, arguments: [now.timeIntervalSince1970 - 7_200])
            try db.execute(sql: "INSERT INTO xp_award (workout_id, kind, occurred_at, user_id) VALUES ('w1', 'earned', ?, 'owner')",
                arguments: [now.timeIntervalSince1970 - 3_600])
            try db.execute(sql: """
                INSERT INTO workout_log (workout_id, kind, title, started_at, ended_at, user_id)
                VALUES ('w1', 'earned', 'Workout', ?, ?, 'owner')
                """, arguments: [now.timeIntervalSince1970 - 3_700, now.timeIntervalSince1970 - 3_600])
            try db.execute(sql: """
                INSERT INTO workout_exercise (workout_id, exercise_index, title, template_id, user_id)
                VALUES ('w1', 0, 'Press', 'press', 'owner')
                """)
            try db.execute(sql: """
                INSERT INTO workout_set (workout_id, exercise_index, set_index, set_type, weight_kg, repetitions, is_scored, user_id)
                VALUES ('w1', 0, 0, 'normal', 100, 5, 1, 'owner')
                """)
        }
        let source = DiaryCatalogueSource(version: 0, catalogue: try DiaryCatalogue(document: document(taskID: "gen.easy.a")))
        let diaryStore = SQLiteDiaryStore(database: database, bodyMass: SQLiteBodyMassProvider(database: database),
            source: source, enabled: true)
        let contentStore = SQLiteContentStore(database: database, source: source)
        let newDocument = document(taskID: "gen.easy.b")

        try await withThrowingTaskGroup(of: Void.self) { group in
            group.addTask { _ = try await contentStore.publish(newDocument, at: now) }
            for _ in 0..<20 {
                group.addTask {
                    let payload = try await diaryStore.diaries(at: now, for: .owner)
                    let tasks = payload.diaries.flatMap(\.tiers).flatMap(\.tasks)
                    let taskIDs = Set(tasks.map(\.id))
                    switch payload.catalogueVersion {
                    case 0:
                        #expect(taskIDs == ["gen.easy.a"])
                        #expect(tasks.first(where: { $0.id == "gen.easy.a" })?.completedAt != nil)
                    case 1:
                        #expect(taskIDs == ["gen.easy.b"])
                        #expect(tasks.first(where: { $0.id == "gen.easy.b" })?.completedAt != nil)
                    default:
                        Issue.record("unexpected catalogue version \(payload.catalogueVersion)")
                    }
                }
            }
            try await group.waitForAll()
        }
        #expect(source.current.version == 1)
    }

    @Test("Boot falls back to the built-in list when the latest published row no longer builds, and records why")
    func bootFallsBackWhenLatestPublishedRowFailsToBuild() async throws {
        let database = try IronroadDatabase.inMemory()
        let badDocument = document(rewardItem: "not-a-real-item")
        let json = String(decoding: try APIJSONCoding.encode(badDocument), as: UTF8.self)
        try await database.writer.write { db in
            try db.execute(sql: """
                INSERT INTO content_version (version, published_at, sha256, body_json) VALUES (?, ?, ?, ?)
                """, arguments: [1, now.timeIntervalSince1970, "deadbeef", json])
        }

        let storeSet = SQLiteStoreSet(database: database, user: .owner, energyXPDeadlinePolicy: .default,
            refreshExerciseTemplates: { [] })

        #expect(storeSet.diaryCatalogueSource.current.version == 0)
        #expect(storeSet.diaryCatalogueSource.current.catalogue == DiaryCatalogue.builtIn)
        #expect(storeSet.contentFallback?.version == 1)
        #expect(storeSet.contentFallback?.problems.isEmpty == false)
    }

    @Test("Boot falls back to the built-in list when the latest published row fails to decode, and records why")
    func bootFallsBackWhenLatestPublishedRowFailsToDecode() async throws {
        let database = try IronroadDatabase.inMemory()
        try await database.writer.write { db in
            try db.execute(sql: """
                INSERT INTO content_version (version, published_at, sha256, body_json) VALUES (?, ?, ?, ?)
                """, arguments: [1, now.timeIntervalSince1970, "deadbeef", "not valid json at all"])
        }

        let storeSet = SQLiteStoreSet(database: database, user: .owner, energyXPDeadlinePolicy: .default,
            refreshExerciseTemplates: { [] })

        #expect(storeSet.diaryCatalogueSource.current.version == 0)
        #expect(storeSet.diaryCatalogueSource.current.catalogue == DiaryCatalogue.builtIn)
        #expect(storeSet.contentFallback?.version == 1)
        // Before the fix, a decode failure (as opposed to a checker failure)
        // logged an empty problem list — silently unhelpful. This must carry
        // a real message.
        #expect(storeSet.contentFallback?.problems.isEmpty == false)
    }
}
