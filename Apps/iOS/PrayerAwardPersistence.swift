import IronroadCore
import Foundation

/// The last award recorded by the server for this scope, shown beside the
/// toggle. Mirrors `CardioAwardRecordedSummary`'s role, sized to what a
/// derived Prayer award carries.
struct PrayerAwardRecordedSummary: Codable, Sendable, Equatable {
    let awardID: String
    let xp: Double
    let occurredAt: Date
    let recordedAt: Date
    /// True when the server already held this award: a retry after a lost
    /// response, or a re-read of a session credited before.
    let duplicate: Bool
    let sessionMinutes: Double
    let creditedMinutes: Double
    let dayKey: String
}

/// Everything remembered about mindful minutes from Health, one protected
/// document per server scope, exactly as `CardioAwardLocalDocument` keeps
/// its own. Only merged processed time ranges are retained for overlap
/// protection; source metadata and raw Health samples are never stored.
struct PrayerAwardLocalDocument: Codable, Sendable, Equatable {
    static let currentSchemaVersion = 1

    var schemaVersion: Int
    var storeInstanceID: String
    var revision: Int64
    /// Sessions ending before this instant are never read. Set when the
    /// connection is enabled (decision A6: no retroactive credit).
    var activationAt: Date
    var enabled: Bool
    var anchorData: Data?
    /// Day key (`PrayerCredit.dayKey`) to the creditable minutes already
    /// counted against that day's curve.
    var dayMinutes: [String: Double]
    /// Session id to the award id it produced, so a session already
    /// processed is never re-credited on a later refresh. A session whose
    /// credited minutes fell entirely past 90 minutes for the day earns no
    /// award; it is still recorded here, against the empty string, so it is
    /// never retried.
    var creditedSessions: [String: String]
    /// Optional for v1 compatibility: nil triggers a one-time full Health read
    /// to recover known intervals without changing existing XP or award IDs.
    var processedIntervals: [DateInterval]?
    /// If legacy records cannot be recovered, time before this boundary is
    /// uncertain and cannot safely earn again. New time after it still earns.
    var overlapProtectionStartedAt: Date?
    /// Queued `POST /awards/derived` requests, exact bytes included, in the
    /// wire shape every derived award shares.
    var outbox: [CardioAwardOutboxRequest]
    var lastAward: PrayerAwardRecordedSummary?

    init(activationAt: Date) {
        schemaVersion = Self.currentSchemaVersion
        storeInstanceID = UUID().uuidString.lowercased()
        revision = 0
        self.activationAt = activationAt
        enabled = false
        anchorData = nil
        dayMinutes = [:]
        creditedSessions = [:]
        processedIntervals = []
        overlapProtectionStartedAt = nil
        outbox = []
        lastAward = nil
    }

    func validated() throws -> Self {
        guard schemaVersion == Self.currentSchemaVersion,
              !storeInstanceID.isEmpty,
              revision >= 0,
              activationAt.timeIntervalSince1970.isFinite,
              dayMinutes.count <= 10_000,
              creditedSessions.count <= 100_000,
              (processedIntervals?.count ?? 0) <= 100_000,
              overlapProtectionStartedAt?.timeIntervalSince1970.isFinite != false,
              outbox.count <= 1_000
        else {
            throw PrayerAwardPersistenceError.invalidDocument
        }
        for (dayKey, minutes) in dayMinutes {
            guard !dayKey.isEmpty, minutes.isFinite, minutes >= 0 else {
                throw PrayerAwardPersistenceError.invalidDocument
            }
        }
        for (sessionID, awardID) in creditedSessions {
            guard !sessionID.isEmpty,
                  awardID.isEmpty || DerivedAwards.isDerivedAwardID(awardID)
            else {
                throw PrayerAwardPersistenceError.invalidDocument
            }
        }
        for interval in processedIntervals ?? [] {
            guard interval.start.timeIntervalSince1970.isFinite,
                  interval.end.timeIntervalSince1970.isFinite,
                  interval.end > interval.start else {
                throw PrayerAwardPersistenceError.invalidDocument
            }
        }
        for queued in outbox {
            _ = try queued.validated()
        }
        return self
    }
}

enum PrayerAwardPersistenceError: Error {
    case invalidDocument
    case inactiveScope
    case missingApplicationSupportDirectory
}

/// One protected JSON document per server scope, exactly as
/// `CardioAwardPersistence` keeps its own: written atomically, excluded from
/// backup, unreadable before first unlock, quarantined rather than
/// overwritten when it will not decode.
actor PrayerAwardPersistence {
    enum LoadResult: Sendable {
        case missing
        case loaded(PrayerAwardLocalDocument)
        case quarantined
    }

    private let fileManager: FileManager
    private let rootOverride: URL?

    init(fileManager: FileManager = .default, rootOverride: URL? = nil) {
        self.fileManager = fileManager
        self.rootOverride = rootOverride
    }

    /// Inspection must never quarantine, initialise or rewrite accounting state.
    func readForInspection(scope: String) throws -> PrayerAwardLocalDocument? {
        let url = try fileURL(scope: scope)
        guard fileManager.fileExists(atPath: url.path) else { return nil }
        let data = try Data(contentsOf: url)
        return try JSONDecoder().decode(PrayerAwardLocalDocument.self, from: data).validated()
    }

    func load(scope: String) throws -> LoadResult {
        let url = try fileURL(scope: scope)
        guard fileManager.fileExists(atPath: url.path) else { return .missing }

        // A protected file can be temporarily unreadable before first unlock.
        // That is an I/O failure to retry, not evidence of corrupt contents.
        let data = try Data(contentsOf: url)
        do {
            let document = try JSONDecoder().decode(PrayerAwardLocalDocument.self, from: data)
            return .loaded(try document.validated())
        } catch {
            let quarantine = url
                .deletingPathExtension()
                .appendingPathExtension(
                    "invalid-\(Int(Date().timeIntervalSince1970))-\(UUID().uuidString.lowercased()).json"
                )
            try fileManager.moveItem(at: url, to: quarantine)
            return .quarantined
        }
    }

    func save(_ document: PrayerAwardLocalDocument, scope: String) throws {
        let document = try document.validated()
        let url = try fileURL(scope: scope)
        let directory = url.deletingLastPathComponent()
        try fileManager.createDirectory(
            at: directory,
            withIntermediateDirectories: true,
            attributes: [
                .protectionKey:
                    FileProtectionType.completeUntilFirstUserAuthentication
            ]
        )
        var protectedDirectory = directory
        var directoryValues = URLResourceValues()
        directoryValues.isExcludedFromBackup = true
        try protectedDirectory.setResourceValues(directoryValues)

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(document)
        try data.write(
            to: url,
            options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
        )
    }

    private func fileURL(scope: String) throws -> URL {
        let root: URL
        if let rootOverride {
            root = rootOverride
        } else if let applicationSupport = fileManager.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first {
            root = applicationSupport
        } else {
            throw PrayerAwardPersistenceError.missingApplicationSupportDirectory
        }

        return root
            .appendingPathComponent("Ironroad", isDirectory: true)
            .appendingPathComponent("PrayerAwards", isDirectory: true)
            .appendingPathComponent("prayer-\(RecoveryEnergyPersistence.scopeToken(scope)).json")
    }
}
