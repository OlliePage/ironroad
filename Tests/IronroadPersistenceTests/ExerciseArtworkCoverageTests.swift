import Foundation
import GRDB
import Testing
@testable import IronroadPersistence

@Suite("Read-only exercise artwork coverage")
struct ExerciseArtworkCoverageTests {
    private func fixture(_ body: (Database) throws -> Void) throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("exercise-art-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("history.sqlite")
        let queue = try DatabaseQueue(path: url.path)
        try queue.write { db in
            for table in ["workout_exercise", "lift_history_exercise"] {
                try db.execute(sql: """
                    CREATE TABLE \(table) (
                        user_id TEXT NOT NULL, workout_id TEXT NOT NULL,
                        exercise_index INTEGER NOT NULL, template_id TEXT, title TEXT NOT NULL,
                        PRIMARY KEY (user_id, workout_id, exercise_index)
                    )
                    """)
            }
            try body(db)
        }
        return url
    }

    @Test("Live/import overlap counts once, while other accounts and repeated exercises remain distinct")
    func historyOverlapAndAccounts() throws {
        let url = try fixture { db in
            try db.execute(sql: """
                INSERT INTO workout_exercise VALUES
                ('owner','same',0,'NO-PICTURE','Dumbbell bench'),
                ('owner','same',1,'NO-PICTURE','Renamed bench'),
                ('friend','same',0,'NO-PICTURE','Bench'),
                ('owner','known',0,'79D0BB3A','Pictured bench'),
                ('owner','excluded',0,'B31EB524','Excluded lift');
                INSERT INTO lift_history_exercise VALUES
                ('owner','same',0,'OLD-ID','Stale imported name'),
                ('owner','older',0,'NO-PICTURE','Dumbbell bench'),
                ('friend','other',0,'UNKNOWN','Another lift');
                """)
        }
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let rows = try ExerciseArtworkCoverageReport.read(databasePath: url.path)
        #expect(rows.map(\.templateID) == ["NO-PICTURE", "UNKNOWN"])
        #expect(rows.map(\.loggedCount) == [4, 1])
        #expect(rows.first?.title == "Bench")
    }

    @Test("Null IDs are a separate section grouped by title, and equal counts have stable ID ordering")
    func missingIDsAndOrdering() throws {
        let url = try fixture { db in
            try db.execute(sql: """
                INSERT INTO workout_exercise VALUES
                ('owner','one',0,NULL,'No ID'), ('owner','one',1,NULL,'Other ID'),
                ('owner','one',2,'Z','Zed'), ('owner','one',3,'A','Alpha');
                INSERT INTO lift_history_exercise VALUES ('owner','old',0,NULL,'No ID');
                """)
        }
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let rows = try ExerciseArtworkCoverageReport.read(databasePath: url.path)
        #expect(rows.map(\.templateID) == ["A", "Z", nil, nil])
        #expect(rows.map(\.loggedCount) == [1, 1, 2, 1])
        let output = ExerciseArtworkCoverageReport.text(rows)
        #expect(output.contains("Missing template IDs\n"))
        #expect(output.contains("<missing>\t2\tNo ID"))
    }

    @Test("The reader neither creates missing files nor migrates or changes an older schema")
    func readOnlyEvidence() throws {
        let url = try fixture { _ in }
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let before = try Data(contentsOf: url)
        #expect(try ExerciseArtworkCoverageReport.read(databasePath: url.path).isEmpty)
        #expect(try Data(contentsOf: url) == before)
        #expect(!FileManager.default.fileExists(atPath: url.path + "-wal"))
        let missing = url.deletingLastPathComponent().appendingPathComponent("missing.sqlite")
        #expect(throws: (any Error).self) {
            _ = try ExerciseArtworkCoverageReport.read(databasePath: missing.path)
        }
        #expect(!FileManager.default.fileExists(atPath: missing.path))
    }

    @Test("Titles cannot inject extra report rows through tabs or newlines")
    func controlCharactersAreEscaped() throws {
        let url = try fixture { db in
            try db.execute(sql: "INSERT INTO workout_exercise VALUES ('owner','one',0,'UNKNOWN',?)",
                           arguments: ["A\tB\nC\rD\\E"])
        }
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let output = ExerciseArtworkCoverageReport.text(try ExerciseArtworkCoverageReport.read(databasePath: url.path))
        #expect(output.contains("A\\tB\\nC\\rD\\\\E"))
    }
}
