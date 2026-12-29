import Foundation
import Testing

@testable import IronroadPersistence

/// Guards the one migration defect this project has shipped twice.
///
/// `ALTER TABLE … ADD COLUMN … CHECK (…)` is accepted by the SQLite that
/// ships with macOS and rejected with a bare `SQL logic error` by the SQLite
/// 3.37.2 in the Ubuntu jammy image the server deploys onto. That version
/// checks the new column with `pragma_quick_check("<table>","<schema>")`, and
/// GRDB disables the double-quoted string literals those names rely on (see
/// `EnergyRulesV3Migration.swift`). v7 shipped it on 2026-09-03 and
/// crash-looped. v10 shipped it again the same day, three migrations later,
/// and crash-looped again — the machine rebooted every eight seconds and
/// every route returned no connection. The first v76 reintroduced it on
/// 2026-10-14 from a file this test did not yet read, and the release
/// rehearsal's boot caught it.
///
/// The macOS suite cannot catch this at run time: it opens whatever SQLite
/// the host provides, and that SQLite accepts the statement.
/// `tools/scripts/linux-migration-gate.sh` runs the migrations on the server's
/// SQLite; this reads the source, so the Mac suite refuses it too.
///
/// A comment on v7 did not stop v10. This is the version that does.
@Suite("Migration portability")
struct MigrationPortabilityTests {

    /// The persistence target's directory, located relative to this file so
    /// the test does not depend on the working directory or on a bundled
    /// resource.
    static var persistenceDirectory: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()   // IronroadPersistenceTests
            .deletingLastPathComponent()   // tests
            .deletingLastPathComponent()   // game
            .deletingLastPathComponent()   // repository root
            .appendingPathComponent("game/sources/IronroadPersistence")
    }

    /// Every Swift file in the persistence target. Migrations no longer all
    /// live in `Database.swift`: v73 and v76 have files of their own, and
    /// reading only `Database.swift` is what let v76 through.
    static var persistenceSources: [(name: String, text: String)] {
        get throws {
            try FileManager.default.contentsOfDirectory(atPath: persistenceDirectory.path)
                .filter { $0.hasSuffix(".swift") }
                .sorted()
                .map { name in
                    (name, try String(contentsOf: persistenceDirectory.appendingPathComponent(name), encoding: .utf8))
                }
        }
    }

    @Test("The migration sources are where this test expects them")
    func sourceIsReadable() throws {
        // Without this, a moved file would turn the guard below into a test
        // that silently passes over an empty string.
        let sources = try Self.persistenceSources
        #expect(sources.contains { $0.name == "Database.swift" && $0.text.contains("registerMigration") })
        #expect(sources.contains { $0.name == "EnergyRulesV3Migration.swift" })
    }

    @Test("No ALTER TABLE ADD COLUMN carries a CHECK constraint")
    func noAddColumnCheck() throws {
        var offences: [String] = []
        for (name, source) in try Self.persistenceSources {
            offences += Self.addColumnCheckOffences(in: source).map { "\(name) \($0)" }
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

    static func addColumnCheckOffences(in source: String) -> [String] {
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
        return offences
    }
}
