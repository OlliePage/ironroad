import Foundation
import GRDB
import IronroadCore
import Testing

@testable import IronroadContent

/// `ContentFile` against scratch SQLite files only — never the committed
/// `content/ironroad-content.sqlite`, which `BuiltInContentTests` reads
/// read-only.
@Suite("Content file")
struct ContentFileTests {
    private func withScratchFile(_ body: (URL) throws -> Void) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("content-file-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try body(directory.appendingPathComponent("content.sqlite"))
    }

    private static func sampleDocument() -> ContentDocument {
        ContentDocument(
            diaries: [DiaryRow(id: "road", position: 1, name: "Road", motto: "Keep moving forward.", icon: "road")],
            movements: [MovementRow(id: "bench", types: "weight_reps", allOf: "bench")],
            tasks: [
                DiaryTaskRow(id: "road.easy.run-5km", diaryID: "road", tier: "easy", position: 1,
                             text: "Run 5 km in one outing.", checkKind: "activity_distance",
                             activities: "running", metres: 5_000),
                DiaryTaskRow(id: "road.easy.walk-10km", diaryID: "road", tier: "easy", position: 2,
                             text: "Walk 10 km in one outing.", detail: "On foot.",
                             checkKind: "activity_distance", activities: "walking", metres: 10_000)
            ],
            rewards: [DiaryRewardRow(diaryID: "road", tier: "easy", itemID: "lamp_lesser", quantity: 1)])
    }

    @Test("write then read gives back an equal document")
    func writeThenReadRoundTrips() throws {
        try withScratchFile { url in
            try ContentFile.create(at: url)
            let document = Self.sampleDocument()
            try ContentFile.write(document, to: url)

            let result = try ContentFile.read(at: url)
            #expect(result.problems.isEmpty)
            #expect(result.document == document)
        }
    }

    @Test("A second write fully replaces the first, leaving no stale rows")
    func writeReplacesEveryRow() throws {
        try withScratchFile { url in
            try ContentFile.create(at: url)
            try ContentFile.write(Self.sampleDocument(), to: url)

            let replacement = ContentDocument(
                diaries: [DiaryRow(id: "hills", position: 1, name: "Hills", motto: "What goes up.", icon: "hills")],
                movements: [], tasks: [], rewards: [])
            try ContentFile.write(replacement, to: url)

            let result = try ContentFile.read(at: url)
            #expect(result.document == replacement)
        }
    }

    @Test("create sets user_version 1")
    func createSetsSchemaVersion() throws {
        try withScratchFile { url in
            try ContentFile.create(at: url)
            let result = try ContentFile.read(at: url)
            #expect(result.document.schemaVersion == 1)
            #expect(result.document == ContentDocument())
        }
    }

    /// Review Focus 2 of the task brief: a DataGrip-edited row with a blank
    /// cell written as `''`, a cell with surrounding whitespace, a whole
    /// number written as a `REAL`, and two genuinely bad cells.
    @Test("A DataGrip-style row reads leniently, reporting only its two bad cells")
    func dataGripQuirks() throws {
        try withScratchFile { url in
            try ContentFile.create(at: url)
            // Foreign keys off for this one connection: DataGrip's own
            // SQLite driver does not enforce them either, which is exactly
            // how an edit with untrimmed whitespace around a reference
            // (`"  bench  "` below) reaches the file in the first place —
            // GRDB's own default connection (`ContentFile.write`'s) leaves
            // them on.
            var configuration = Configuration()
            configuration.foreignKeysEnabled = false
            let queue = try DatabaseQueue(path: url.path, configuration: configuration)
            try queue.write { db in
                try db.execute(
                    sql: "INSERT INTO diary (id, position, name, motto, icon) VALUES (?, ?, ?, ?, ?)",
                    arguments: ["road", 1, "Road", "Keep moving forward.", "road"])
                try db.execute(
                    sql: "INSERT INTO movement (id, types, all_of) VALUES (?, ?, ?)",
                    arguments: ["bench", "weight_reps", "bench"])
                try db.execute(
                    sql: """
                        INSERT INTO diary_task
                            (id, diary_id, tier, position, text, detail, check_kind, movement, metres, count, weeks)
                        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                        """,
                    arguments: ["road.easy.quirk", "road", "easy", 1, "A quirky row.", "", "log_lift",
                                "  bench  ", "5 km", 2.0, 2.5])
            }

            let result = try ContentFile.read(at: url)
            let task = try #require(result.document.tasks.first { $0.id == "road.easy.quirk" })
            #expect(task.detail == nil)
            #expect(task.movement == "bench")
            #expect(task.count == 2)
            #expect(task.metres == nil)
            #expect(task.weeks == nil)
            #expect(result.problems.map(\.description) == [
                "diary_task road.easy.quirk: metres must be a number, not \"5 km\"",
                "diary_task road.easy.quirk: weeks must be a whole number, not \"2.5\""
            ])
        }
    }

    /// A blob is unreadable in a text or boolean cell exactly as it is in a
    /// numeric one (review finding 4): reported as a problem, not silently
    /// read as `nil`/`false`. Movements are read before tasks, so a
    /// movement's problem is expected to precede a task's.
    @Test("A blob cell is a problem, not a silent nil or false")
    func blobCellsAreReportedAsProblems() throws {
        try withScratchFile { url in
            try ContentFile.create(at: url)
            let blob = Data([0xDE, 0xAD, 0xBE, 0xEF])
            let queue = try DatabaseQueue(path: url.path)
            try queue.write { db in
                try db.execute(
                    sql: "INSERT INTO diary (id, position, name, motto, icon) VALUES (?, ?, ?, ?, ?)",
                    arguments: ["road", 1, "Road", "Keep moving forward.", "road"])
                try db.execute(
                    sql: "INSERT INTO movement (id, types, all_of, any_title) VALUES (?, ?, ?, ?)",
                    arguments: ["bench", "weight_reps", "bench", blob])
                try db.execute(
                    sql: """
                        INSERT INTO diary_task (id, diary_id, tier, position, text, check_kind, movement, activities)
                        VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                        """,
                    arguments: ["road.easy.blob", "road", "easy", 1, "A blob row.", "log_lift", "bench", blob])
            }

            let result = try ContentFile.read(at: url)
            let movement = try #require(result.document.movements.first { $0.id == "bench" })
            let task = try #require(result.document.tasks.first { $0.id == "road.easy.blob" })
            #expect(movement.anyTitle == false)
            #expect(task.activities == nil)
            #expect(result.problems.map(\.description) == [
                "movement bench: any_title must be 0 or 1, not \"<binary data>\"",
                "diary_task road.easy.blob: activities must be text, not \"<binary data>\""
            ])
        }
    }
}
