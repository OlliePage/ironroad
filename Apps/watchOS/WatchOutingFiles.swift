import CryptoKit
import Foundation
import IronroadCore

/// One finished outing, kept until the server has it. `body` is what is sent,
/// byte for byte, however often. The times and distance beside it are Health's
/// own, in full, for the visitor.
struct WatchKeptOuting: Codable, Equatable, Sendable, Identifiable {
    let id: String
    let activity: ActivityType
    let start: Date
    let end: Date
    let distanceMetres: Double?
    let body: Data

    var submissionID: String { ActivityAwards.healthRecordID(workoutUUID: id) }
}

/// What this Watch remembers about looking in Health for one account.
struct WatchOutingProgress: Codable, Equatable, Sendable {
    /// The player has tapped the panel.
    var asked = false
    /// An outing counts when it ends on or after this. Saved once, never moved.
    var startLine: Date?
    /// How far Health has been read.
    var anchor: Data?
    var lastFound: Date?
    var pause: Pause?

    struct Pause: Codable, Equatable, Sendable {
        let reason: WatchOutingWait
        let since: Date
        let until: Date

        /// A clock put back past the start of the pause ends it, or a wrong
        /// clock could hold outings for as long as it was wrong.
        func holds(at now: Date) -> Bool { since <= now && now < until }
    }
}

/// Everything held for one account, as the disk has it.
struct WatchOutingAccount: Equatable, Sendable {
    let scope: String
    var progress: WatchOutingProgress
    var kept: [WatchKeptOuting]
    var visitor: WatchVisitorNotes
}

/// One folder for each account, and one file for each kept outing, so a write
/// that fails can cost no other outing. Every write is atomic. A file that will
/// not open is thrown, never taken for empty: before the Watch's first unlock
/// none of them open. One that opens and makes no sense is set aside, and Health
/// is read again from the start line.
struct WatchOutingFiles {
    private static let progressName = "progress.json"
    private static let visitorName = "visitor.json"
    private let root: URL
    private var disk: FileManager { .default }

    init(root: URL? = nil) {
        self.root = root ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Ironroad/WatchOutings", isDirectory: true)
    }

    func open(_ scope: String) throws -> WatchOutingAccount {
        let folder = try makeFolder(scope)
        let names = try disk.contentsOfDirectory(atPath: folder.path)
        var damaged: [String] = []
        func saved<Value: Decodable>(_ type: Value.Type, _ name: String) throws -> Value? {
            guard names.contains(name) else { return nil }
            let data = try Data(contentsOf: folder.appendingPathComponent(name))
            if let value = try? JSONDecoder().decode(type, from: data) { return value }
            damaged.append(name)
            return nil
        }
        let kept = try names.filter { $0.hasPrefix("kept-") && $0.hasSuffix(".json") }
            .compactMap { try saved(WatchKeptOuting.self, $0) }
        let visitor = try saved(WatchVisitorNotes.self, Self.visitorName) ?? .init()
        var progress = try saved(WatchOutingProgress.self, Self.progressName) ?? .init()
        if !damaged.isEmpty {
            // Saved before the files go, so stopping here cannot lose the re-read.
            progress.anchor = nil
            if !damaged.contains(Self.progressName) { try save(progress, scope: scope) }
            for name in damaged { try setAside(folder.appendingPathComponent(name)) }
        }
        return .init(scope: scope, progress: progress, kept: kept, visitor: visitor)
    }

    func save(_ progress: WatchOutingProgress, scope: String) throws {
        try write(progress, to: Self.progressName, scope: scope)
    }

    func save(_ visitor: WatchVisitorNotes, scope: String) throws {
        try write(visitor, to: Self.visitorName, scope: scope)
    }

    func save(_ outing: WatchKeptOuting, scope: String) throws {
        try write(outing, to: Self.name(of: outing), scope: scope)
    }

    func remove(_ outing: WatchKeptOuting, scope: String) throws {
        let url = folder(scope).appendingPathComponent(Self.name(of: outing))
        guard disk.fileExists(atPath: url.path) else { return }
        try disk.removeItem(at: url)
    }

    /// Forgets an account's outings and visitor, and leaves `progress` behind.
    func clear(_ scope: String, leaving progress: WatchOutingProgress) throws {
        try save(progress, scope: scope)
        let folder = folder(scope)
        for name in try disk.contentsOfDirectory(atPath: folder.path) where name != Self.progressName {
            try disk.removeItem(at: folder.appendingPathComponent(name))
        }
    }

    func removeAccounts(except scope: String) throws {
        for name in try disk.contentsOfDirectory(atPath: root.path) where name != folder(scope).lastPathComponent {
            try disk.removeItem(at: root.appendingPathComponent(name))
        }
    }

    private static func name(of outing: WatchKeptOuting) -> String { "kept-\(outing.id).json" }

    private func write(_ value: some Encodable, to name: String, scope: String) throws {
        try JSONEncoder().encode(value).write(
            to: folder(scope).appendingPathComponent(name),
            options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    private func setAside(_ url: URL) throws {
        let aside = url.appendingPathExtension("damaged")
        if disk.fileExists(atPath: aside.path) { try disk.removeItem(at: aside) }
        try disk.moveItem(at: url, to: aside)
    }

    /// Leaving the folder out of the backup leaves out what is put in it later.
    private func makeFolder(_ scope: String) throws -> URL {
        var folder = folder(scope)
        try disk.createDirectory(at: folder, withIntermediateDirectories: true,
                                 attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
        return folder
    }

    /// An account's name holds its server's address, so its folder's does not.
    private func folder(_ scope: String) -> URL {
        let name = SHA256.hash(data: Data(scope.utf8)).map { String(format: "%02x", $0) }.joined()
        return root.appendingPathComponent(name, isDirectory: true)
    }
}
