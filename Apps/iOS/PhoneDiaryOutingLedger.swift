import Foundation
import IronroadCore

/// What has become of the outings Health has shown one player here: whose each
/// is, and whether it has been sent to `POST /diaries/outings`. A later refresh
/// does not resend a workout Health still returns from the same window (plan
/// Task 9), and two players who sign in on one phone never send each other's.
/// The server is idempotent on `id`, so a lost file costs a harmless resend.
struct PhoneDiaryOutingLedgerDocument: Codable, Sendable, Equatable {
    static let currentSchemaVersion = 1
    /// Newest last; each list is bounded so the file cannot grow without limit.
    static let maximumRememberedIDs = 2_000

    var schemaVersion: Int
    /// Which server it is for. Nil in a file from before this was noted.
    var server: String?
    var sentIDs: [String]
    /// Read for this player and not sent yet, so no other player here may send them.
    var waitingIDs: [String]?
    /// Sent once and not taken: the server has them from another player, or
    /// with other figures. Not sent again, and not kept from anyone.
    var refusedIDs: [String]?
    /// The workouts from before Ironroad were read for this player.
    var hasReadOlder: Bool?
    /// And have all been sent, which happens once. Their IDs are not
    /// remembered: years of them would push out the recent ones.
    var hasSentOlder: Bool?

    init() {
        schemaVersion = Self.currentSchemaVersion
        sentIDs = []
    }

    var ownIDs: Set<String> { Set(sentIDs).union(waitingIDs ?? []) }

    /// Notes the outings just read as this player's, and returns those still to be sent.
    mutating func claim(_ ids: [String], besides others: Set<String>) -> Set<String> {
        var settled = others.subtracting(waitingIDs ?? [])
        settled.formUnion(sentIDs)
        settled.formUnion(refusedIDs ?? [])
        let unsent = ids.filter { !settled.contains($0) }
        waitingIDs = Self.adding(unsent, to: waitingIDs)
        return Set(unsent)
    }

    mutating func record(_ ids: [String], refused: Set<String>) {
        sentIDs = Self.adding(ids.filter { !refused.contains($0) }, to: sentIDs)
        refusedIDs = Self.adding(ids.filter(refused.contains), to: refusedIDs)
        waitingIDs?.removeAll(where: Set(ids).contains)
    }

    private static func adding(_ ids: [String], to known: [String]?) -> [String] {
        let known = known ?? [], existing = Set(known)
        return Array((known + ids.filter { !existing.contains($0) }).suffix(maximumRememberedIDs))
    }
}

actor PhoneDiaryOutingLedger {
    private static let filePrefix = "outings-"

    private let fileManager: FileManager
    private let rootOverride: URL?

    init(fileManager: FileManager = .default, rootOverride: URL? = nil) {
        self.fileManager = fileManager
        self.rootOverride = rootOverride
    }

    /// Of the outings just read from Health for this player, those they have
    /// still to send. All of them are theirs from now on, except one that was
    /// read for another player here first: it stays that player's.
    func claim(_ ids: [String], scope: String) throws -> Set<String> {
        let others = try otherPlayersIDs(than: scope)
        return try change(scope) { $0.claim(ids, besides: others) }
    }

    /// `refused` are those the server answered it would not take.
    func record(_ ids: [String], refused: Set<String> = [], scope: String) throws {
        guard !ids.isEmpty else { return }
        try change(scope) { $0.record(ids, refused: refused) }
    }

    /// The workouts from before Ironroad go to one player here, the first they are read for.
    func canSendOlder(scope: String) -> Bool {
        guard load(try? fileURL(scope: scope))?.hasSentOlder != true, let others = try? otherPlayers(than: scope) else { return false }
        return !others.contains { $0.hasReadOlder == true || $0.hasSentOlder == true }
    }

    func claimOlder(_ ids: [String], scope: String) throws -> Set<String> {
        guard canSendOlder(scope: scope) else { return [] }
        try change(scope) { $0.hasReadOlder = true }
        return Set(ids).subtracting(try otherPlayersIDs(than: scope))
    }

    func recordOlderSent(scope: String) throws {
        try change(scope) { $0.hasSentOlder = true }
    }

    private func otherPlayersIDs(than scope: String) throws -> Set<String> {
        try otherPlayers(than: scope).reduce(into: []) { $0.formUnion($1.ownIDs) }
    }

    /// Everyone else who has signed in to the same server here. A file that does
    /// not say which server it is for is left out: it may be this player's own,
    /// from the test server. The server refuses what another player has sent it.
    private func otherPlayers(than scope: String) throws -> [PhoneDiaryOutingLedgerDocument] {
        let own = try fileURL(scope: scope), folder = own.deletingLastPathComponent()
        guard fileManager.fileExists(atPath: folder.path) else { return [] }
        let server = RecoveryEnergyScopeIdentity.server(of: scope)
        return try fileManager.contentsOfDirectory(atPath: folder.path)
            .filter { $0.hasPrefix(Self.filePrefix) && $0 != own.lastPathComponent }
            .compactMap { load(folder.appendingPathComponent($0)) }
            .filter { $0.server == server }
    }

    @discardableResult
    private func change<Answer>(_ scope: String, _ body: (inout PhoneDiaryOutingLedgerDocument) -> Answer) throws -> Answer {
        let saved = load(try fileURL(scope: scope))
        var document = saved ?? PhoneDiaryOutingLedgerDocument()
        document.server = RecoveryEnergyScopeIdentity.server(of: scope)
        let answer = body(&document)
        if document != saved { try save(document, scope: scope) }
        return answer
    }

    /// An unreadable or incompatible file reads back as empty — the same
    /// posture `PhoneDiaryPersistence.load` takes — since the server's own
    /// idempotency makes a resend harmless, unlike treating it as a hard
    /// failure that stops outings uploading altogether.
    private func load(_ url: URL?) -> PhoneDiaryOutingLedgerDocument? {
        guard let url, let data = try? Data(contentsOf: url),
              let document = try? APIJSONCoding.decode(PhoneDiaryOutingLedgerDocument.self, from: data),
              document.schemaVersion == PhoneDiaryOutingLedgerDocument.currentSchemaVersion
        else { return nil }
        return document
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
            .appendingPathComponent("\(Self.filePrefix)\(RecoveryEnergyPersistence.scopeToken(scope)).json")
    }
}
