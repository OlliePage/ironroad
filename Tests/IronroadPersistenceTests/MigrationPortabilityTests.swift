import Foundation
import Testing

@testable import IronroadPersistence

/// Guards the one migration defect this project has shipped twice.
///
/// `ALTER TABLE … ADD COLUMN … CHECK (…)` referencing the column being added
/// is accepted by the SQLite that ships with macOS and rejected with a bare
/// `SQL logic error` by the older SQLite in the Ubuntu jammy container the
/// server deploys onto. v7 shipped it on 2026-09-03 and crash-looped. v10
/// shipped it again the same day, three migrations later, and crash-looped
/// again — the machine rebooted every eight seconds and every route returned
/// no connection.
///
/// No runtime test can catch this. The suite opens whatever SQLite the host
/// provides, and on a developer's Mac that SQLite accepts the statement: 795
/// tests passed against both broken migrations. The defect is only visible in
/// the source, so this reads the source.
///
/// A comment on v7 did not stop v10. This is the version that does.
@Suite("Migration portability")
struct MigrationPortabilityTests {

    /// `Database.swift`, located relative to this file so the test does not
    /// depend on the working directory or on a bundled resource.
    static var databaseSource: String {
        get throws {
            let url = URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent()   // IronroadPersistenceTests
                .deletingLastPathComponent()   // Tests
                .deletingLastPathComponent()   // repository root
                .appendingPathComponent("Sources/IronroadPersistence/Database.swift")
            return try String(contentsOf: url, encoding: .utf8)
        }
    }

    @Test("The migration source is where this test expects it")
    func sourceIsReadable() throws {
        // Without this, a moved file would turn the guard below into a test
        // that silently passes over an empty string.
        let source = try Self.databaseSource
        #expect(source.contains("registerMigration"))
    }

    @Test("No ALTER TABLE ADD COLUMN carries a CHECK constraint")
    func noAddColumnCheck() throws {
        let source = try Self.databaseSource

        // Scan only inside SQL literals. The first version of this test read
        // the whole file and flagged the prose comments that explain the
        // hazard — comments say "ADD COLUMN with a CHECK" precisely because
        // this keeps happening.
        var offences: [String] = []
        var search = source.startIndex

        while let open = source.range(of: "\"\"\"", range: search..<source.endIndex),
              let close = source.range(
                  of: "\"\"\"",
                  range: open.upperBound..<source.endIndex
              ) {
            let sql = String(source[open.upperBound..<close.lowerBound])
            let upper = sql.uppercased()

            // The statement spans lines, so the check is over the whole
            // literal, not line by line. That line-scoped mistake is exactly
            // what let v10 through a manual audit on 2026-09-03.
            if upper.contains("ADD COLUMN"), upper.contains("CHECK") {
                let line = source[source.startIndex..<open.lowerBound]
                    .filter { $0.isNewline }.count + 1
                let flat = sql.split(whereSeparator: \.isNewline)
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                    .joined(separator: " ")
                offences.append("line \(line): \(flat)")
            }
            search = close.upperBound
        }

        #expect(
            offences.isEmpty,
            """
            ALTER TABLE ADD COLUMN with a CHECK is rejected by the SQLite in \
            the deployment container and will crash-loop the server on boot. \
            Put the constraint in a CREATE TABLE, or enforce it in Swift. \
            Offending: \(offences.joined(separator: "; "))
            """
        )
    }
}
