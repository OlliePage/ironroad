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

    @Test("Concurrent reads while publishing only ever see one whole catalogue version")
    func readDuringPublishSeesOneWholeList() async throws {
        let database = try IronroadDatabase.inMemory()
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
                    let taskIDs = Set(payload.diaries.flatMap(\.tiers).flatMap(\.tasks).map(\.id))
                    #expect(taskIDs == ["gen.easy.a"] || taskIDs == ["gen.easy.b"])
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
}
