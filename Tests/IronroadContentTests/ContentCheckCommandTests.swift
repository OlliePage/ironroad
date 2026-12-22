import Foundation
import GRDB
import Testing

@testable import IronroadContent

private final class ContentCheckBundleToken {}

/// Runs the built `ironroad-content check` in a scratch copy of the two files
/// it writes. Other suites hold what it refuses. These hold that a refusal
/// also leaves the compiled copy alone, so that running it again still refuses.
@Suite("The content check, run as a command", .serialized)
struct ContentCheckCommandTests {
    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()   // IronroadContentTests
        .deletingLastPathComponent()   // Tests
        .deletingLastPathComponent()   // repository root

    @Test("A renamed item is refused each time, and goes through once it is said never to have shipped")
    func renamedItem() throws {
        try withScratchRepository { repository in
            let compiled = repository.appendingPathComponent(BuiltInContentExport.path)
            let before = try Data(contentsOf: compiled)
            try edit(repository, "UPDATE item SET id = 'spare_xp_potion' WHERE id = 'bonus_xp_potion'")
            for _ in 1...2 {
                let refused = try check(repository)
                #expect(refused.status == 1)
                #expect(refused.output.contains("item bonus_xp_potion: the row was there at the last check and is gone"), "\(refused.output)")
                #expect(try Data(contentsOf: compiled) == before)
            }
            let allowed = try check(repository, "--never-shipped", "bonus_xp_potion")
            #expect(allowed.status == 0, "\(allowed.output)")
            #expect(allowed.output.contains("1 added (spare_xp_potion), 0 changed, 1 removed (bonus_xp_potion)"), "\(allowed.output)")
            #expect(try Data(contentsOf: compiled) != before)
        }
    }

    @Test("A column that a current file lacks stops the check once, with what to do about it")
    func missingColumn() throws {
        try withScratchRepository { repository in
            let compiled = repository.appendingPathComponent(BuiltInContentExport.path)
            let before = try Data(contentsOf: compiled)
            try edit(repository, "ALTER TABLE item DROP COLUMN rarity")
            let refused = try check(repository)
            #expect(refused.status == 1)
            #expect(refused.output.contains("item: the table had no rarity column; it is back, but blank"), "\(refused.output)")
            #expect(try Data(contentsOf: compiled) == before)
            let accepted = try check(repository)
            #expect(accepted.status == 0, "\(accepted.output)")
        }
    }

    // MARK: - Helpers

    private func withScratchRepository(_ body: (URL) throws -> Void) throws {
        let files = FileManager.default
        let scratch = files.temporaryDirectory.appendingPathComponent("content-check-\(UUID().uuidString)")
        defer { try? files.removeItem(at: scratch) }
        for path in [ContentFile.defaultPath, BuiltInContentExport.path] {
            let copy = scratch.appendingPathComponent(path)
            try files.createDirectory(at: copy.deletingLastPathComponent(), withIntermediateDirectories: true)
            try files.copyItem(at: Self.root.appendingPathComponent(path), to: copy)
        }
        // The pictures, the list of missing ones and the Hevy library are only read.
        for folder in ["Apps", "Tests", "qa"] {
            try files.createSymbolicLink(at: scratch.appendingPathComponent(folder),
                                         withDestinationURL: Self.root.appendingPathComponent(folder))
        }
        try body(scratch)
    }

    private func edit(_ repository: URL, _ sql: String) throws {
        try DatabaseQueue(path: repository.appendingPathComponent(ContentFile.defaultPath).path).write { try $0.execute(sql: sql) }
    }

    private func check(_ repository: URL, _ options: String...) throws -> (status: Int32, output: String) {
        let tool: URL = try #require(Self.tool, "ironroad-content must be built beside the test products")
        let process = Process()
        process.executableURL = tool
        process.arguments = ["check"] + options
        process.currentDirectoryURL = repository
        let output = Pipe()
        process.standardOutput = output
        process.standardError = output
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, String(decoding: data, as: UTF8.self))
    }

    private static let tool: URL? = {
        let starts = [Bundle(for: ContentCheckBundleToken.self).bundleURL,
                      URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()]
        for start in starts {
            var folder = start
            for _ in 0..<6 {
                let candidate = folder.appendingPathComponent("ironroad-content")
                if FileManager.default.isExecutableFile(atPath: candidate.path) { return candidate }
                folder.deleteLastPathComponent()
            }
        }
        return nil
    }()
}
