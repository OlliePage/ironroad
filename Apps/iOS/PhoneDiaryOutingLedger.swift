import Foundation
import IronroadCore

/// Which Health outing ids have already been sent to `POST /diaries/outings`
/// for one connection scope, so a later refresh does not resend a workout
/// Health still returns from the same lookback window every time (plan
/// Task 9). The server is idempotent on `id` regardless, so a lost load
/// only costs a harmless resend, never a duplicate tick.
struct PhoneDiaryOutingLedgerDocument: Codable, Sendable, Equatable {
    static let currentSchemaVersion = 1
    /// Newest last; bounded so the file cannot grow without limit.
    static let maximumRememberedIDs = 2_000

    var schemaVersion: Int
    var sentIDs: [String]
    /// The workouts from before Ironroad have all been sent, which happens once.
    /// Their IDs are not remembered: years of them would push out the recent ones.
    var hasSentOlder: Bool?

    init() {
        schemaVersion = Self.currentSchemaVersion
        sentIDs = []
    }

    mutating func record(_ ids: some Sequence<String>) {
        let existing = Set(sentIDs)
        sentIDs.append(contentsOf: ids.filter { !existing.contains($0) })
        if sentIDs.count > Self.maximumRememberedIDs {
            sentIDs.removeFirst(sentIDs.count - Self.maximumRememberedIDs)
        }
    }
}

actor PhoneDiaryOutingLedger {
    private let fileManager: FileManager
    private let rootOverride: URL?

    init(fileManager: FileManager = .default, rootOverride: URL? = nil) {
        self.fileManager = fileManager
        self.rootOverride = rootOverride
    }

    /// An unreadable or incompatible file reads back as empty — the same
    /// posture `PhoneDiaryPersistence.load` takes — since the server's own
    /// idempotency makes a resend harmless, unlike treating it as a hard
    /// failure that stops outings uploading altogether.
    func sentIDs(scope: String) throws -> Set<String> {
        let url = try fileURL(scope: scope)
        guard fileManager.fileExists(atPath: url.path),
              let data = try? Data(contentsOf: url),
              let document = try? APIJSONCoding.decode(PhoneDiaryOutingLedgerDocument.self, from: data),
              document.schemaVersion == PhoneDiaryOutingLedgerDocument.currentSchemaVersion
        else { return [] }
        return Set(document.sentIDs)
    }

    func record(_ ids: [String], scope: String) throws {
        guard !ids.isEmpty else { return }
        var document = (try? load(scope: scope)) ?? PhoneDiaryOutingLedgerDocument()
        document.record(ids)
        try save(document, scope: scope)
    }

    func hasSentOlder(scope: String) -> Bool {
        (try? load(scope: scope))?.hasSentOlder ?? false
    }

    func recordOlderSent(scope: String) throws {
        var document = (try? load(scope: scope)) ?? PhoneDiaryOutingLedgerDocument()
        document.hasSentOlder = true
        try save(document, scope: scope)
    }

    private func load(scope: String) throws -> PhoneDiaryOutingLedgerDocument? {
        let url = try fileURL(scope: scope)
        guard fileManager.fileExists(atPath: url.path) else { return nil }
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? APIJSONCoding.decode(PhoneDiaryOutingLedgerDocument.self, from: data)
    }

    private func save(_ document: PhoneDiaryOutingLedgerDocument, scope: String) throws {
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
        let data = try APIJSONCoding.encode(document)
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
            .appendingPathComponent("outings-\(RecoveryEnergyPersistence.scopeToken(scope)).json")
    }
}
