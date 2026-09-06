import Foundation
import Testing

@testable import IronroadServer

/// Fixer pass M4: `MonitoringFilesystem` moved from the executable target
/// into `IronroadServer` precisely so it could be tested directly like this,
/// without a running process.
@Suite("Monitoring filesystem")
struct MonitoringFilesystemTests {
    private func makeTemporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("monitoring-filesystem-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test("usePercent reports a value between 0 and 100 for a real directory")
    func usePercentIsWithinRange() throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let databasePath = directory.appendingPathComponent("ironroad.sqlite").path

        let percent = try MonitoringFilesystem.usePercent(forDatabasePath: databasePath)

        #expect((0...100).contains(percent))
    }

    @Test("archiveFileCount counts the files directly under a real directory")
    func archiveFileCountCountsFiles() throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        for index in 0..<4 {
            let fileURL = directory.appendingPathComponent("file-\(index).json")
            try Data("{}".utf8).write(to: fileURL)
        }

        let count = try MonitoringFilesystem.archiveFileCount(in: directory)

        #expect(count == 4)
    }

    @Test("archiveFileCount is zero for an empty directory")
    func archiveFileCountIsZeroForEmptyDirectory() throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        let count = try MonitoringFilesystem.archiveFileCount(in: directory)

        #expect(count == 0)
    }

    @Test("archiveFileCount is zero for a directory that does not exist, rather than an error")
    func archiveFileCountIsZeroForMissingDirectory() throws {
        let missing = FileManager.default.temporaryDirectory
            .appendingPathComponent("monitoring-filesystem-tests-missing-\(UUID().uuidString)")

        let count = try MonitoringFilesystem.archiveFileCount(in: missing)

        #expect(count == 0)
    }
}
