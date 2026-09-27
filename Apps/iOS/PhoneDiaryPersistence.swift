import Foundation
import IronroadCore

/// The last `DiariesPayload` the phone received, one file per server/account
/// scope, so the Achievements tab opens at once and reads offline (spec §4,
/// *The phone*).
struct PhoneDiaryLocalDocument: Codable, Sendable, Equatable {
    static let currentSchemaVersion = 1

    var schemaVersion: Int
    var book: DiariesPayload

    init(book: DiariesPayload) {
        schemaVersion = Self.currentSchemaVersion
        self.book = book
    }
}

enum PhoneDiaryPersistenceError: Error {
    case missingApplicationSupportDirectory
}

actor PhoneDiaryPersistence {
    private let fileManager: FileManager
    private let rootOverride: URL?

    init(fileManager: FileManager = .default, rootOverride: URL? = nil) {
        self.fileManager = fileManager
        self.rootOverride = rootOverride
    }

    /// Nil for "nothing cached yet" or an unreadable/incompatible file — a
    /// missing cache is never itself an error the caller need act on.
    func load(scope: String) throws -> DiariesPayload? {
        let url = try fileURL(scope: scope)
        guard fileManager.fileExists(atPath: url.path) else { return nil }
        // A protected file can be briefly unreadable before first unlock;
        // that is an I/O condition to retry later, not evidence of a bad
        // cache, so it is treated the same as "nothing cached yet".
        guard let data = try? Data(contentsOf: url),
              let document = try? APIJSONCoding.decode(PhoneDiaryLocalDocument.self, from: data),
              document.schemaVersion == PhoneDiaryLocalDocument.currentSchemaVersion
        else { return nil }
        return document.book
    }

    func save(_ book: DiariesPayload, scope: String) throws {
        let url = try fileURL(scope: scope)
        let directory = url.deletingLastPathComponent()
        try fileManager.createDirectory(
            at: directory, withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication]
        )
        var protectedDirectory = directory
        var directoryValues = URLResourceValues()
        directoryValues.isExcludedFromBackup = true
        try protectedDirectory.setResourceValues(directoryValues)
        let data = try APIJSONCoding.encode(PhoneDiaryLocalDocument(book: book))
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    private func fileURL(scope: String) throws -> URL {
        let root: URL
        if let rootOverride {
            root = rootOverride
        } else if let applicationSupport = fileManager.urls(
            for: .applicationSupportDirectory, in: .userDomainMask
        ).first {
            root = applicationSupport
        } else {
            throw PhoneDiaryPersistenceError.missingApplicationSupportDirectory
        }
        return root
            .appendingPathComponent("Ironroad", isDirectory: true)
            .appendingPathComponent("Diaries", isDirectory: true)
            // Shares `RecoveryEnergyPersistence`'s scope-to-filename hash
            // rather than defining a second one.
            .appendingPathComponent("diaries-\(RecoveryEnergyPersistence.scopeToken(scope)).json")
    }
}
