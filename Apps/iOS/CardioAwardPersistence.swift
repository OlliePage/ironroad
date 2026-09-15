import IronroadCore
import Foundation

/// What the Settings page says about the Health workout connection.
enum CardioAwardConnectionState: String, Codable, Sendable, Equatable {
    case notEnabled
    case enabledNoData
    case active
    case needsAttention
    case unavailable

    var title: String {
        switch self {
        case .notEnabled: "Off"
        case .enabledNoData: "Waiting for a recorded workout"
        case .active: "Scoring recorded workouts"
        case .needsAttention: "Needs attention"
        case .unavailable: "Apple Health unavailable"
        }
    }

    var detail: String {
        switch self {
        case .notEnabled:
            "Workouts recorded in Apple Health are not read."
        case .enabledNoData:
            "Apple Health access is on. The next workout recorded there is scored on this iPhone."
        case .active:
            "Heart-rate readings stay on this iPhone. Only the finished XP reaches your server."
        case .needsAttention:
            "The last read from Apple Health failed. Check Health access for Ironroad in Settings."
        case .unavailable:
            "This device has no Health data to read."
        }
    }
}

/// Where one recorded workout is on its way to becoming an award.
enum CardioAwardWorkoutState: String, Codable, Sendable, Equatable {
    /// Read from Health, but not yet scorable: its heart-rate series or
    /// energy figure has not arrived, or body mass is unknown for the
    /// kilocalorie fallback. Retried each refresh until a deadline.
    case awaitingEvidence
    /// Scored; its exact request body sits in the outbox until the server
    /// answers.
    case queued
    /// The server recorded it (or already held it).
    case recorded
    /// Never scored, with a note saying why.
    case skipped
}

/// Everything remembered about a recorded workout. Deliberately no heart
/// rate: samples are read, scored and forgotten; only the finished figure
/// stays.
struct CardioAwardWorkoutRecord: Codable, Sendable, Equatable {
    var state: CardioAwardWorkoutState
    let activity: CardioActivity
    let start: Date
    let end: Date
    var awardID: String?
    var skill: Skill?
    var xp: Double?
    var note: String?
    var updatedAt: Date
}

/// A queued `POST /awards/derived`, with the exact bytes that will be sent.
/// A retry after a lost response must be byte-identical so the server
/// answers `duplicate` rather than `conflict`; the request is kept beside
/// the bytes only for display, and is always the decoded form of them.
struct CardioAwardOutboxRequest: Codable, Sendable, Equatable {
    static let requiredKeys: Set<String> = [
        "awardID", "source", "skill", "xp", "occurredAt", "formulaVersion"
    ]

    let body: Data
    let request: DerivedAwardRequest

    init(request: DerivedAwardRequest) throws {
        let body = try APIJSONCoding.encode(request)
        // Canonical form: what the server will decode, with `occurredAt` at
        // the wire's millisecond precision, so `validated()` can compare
        // the two without a false mismatch on sub-millisecond dates.
        self.body = body
        self.request = try APIJSONCoding.decode(DerivedAwardRequest.self, from: body)
        _ = try validated()
    }

    func validated() throws -> Self {
        guard body.count <= DerivedAwardConstants.default.maximumBodyBytes,
              let object = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
              Set(object.keys) == Self.requiredKeys,
              let decoded = try? APIJSONCoding.decode(DerivedAwardRequest.self, from: body),
              decoded == request,
              DerivedAwards.isDerivedAwardID(request.awardID)
        else {
            throw CardioAwardPersistenceError.invalidDocument
        }
        return self
    }
}

struct CardioAwardRecordedSummary: Codable, Sendable, Equatable {
    let awardID: String
    let skill: Skill
    let xp: Double
    let occurredAt: Date
    let recordedAt: Date
    /// True when the server already held this award: a retry after a lost
    /// response, or a re-read of a workout scored before.
    let duplicate: Bool
}

struct CardioAwardLocalDocument: Codable, Sendable, Equatable {
    static let currentSchemaVersion = 1

    var schemaVersion: Int
    var storeInstanceID: String
    var revision: Int64
    /// Workouts recorded before this instant are never read. Set when the
    /// connection is enabled, a fortnight back (`CardioAwardStore.Constants`).
    var activationAt: Date
    var enabled: Bool
    var presentationState: CardioAwardConnectionState
    var healthKitAnchor: Data?
    var lastRefreshFailed: Bool
    /// The server's seven-day body-mass average, for the kilocalorie
    /// fallback only, with when it was read.
    var bodyMassKilograms: Double?
    var bodyMassReadAt: Date?
    /// The resolved maximum heart rate (Health's trailing-year maximum or
    /// the age formula), with when it was read.
    var maximumHeartRate: Double?
    var maximumHeartRateReadAt: Date?
    var workoutsByID: [String: CardioAwardWorkoutRecord]
    var outboxByAwardID: [String: CardioAwardOutboxRequest]
    var recordedAwardCount: Int
    var lastRecordedAward: CardioAwardRecordedSummary?

    init(activationAt: Date) {
        schemaVersion = Self.currentSchemaVersion
        storeInstanceID = UUID().uuidString.lowercased()
        revision = 0
        self.activationAt = activationAt
        enabled = false
        presentationState = .notEnabled
        healthKitAnchor = nil
        lastRefreshFailed = false
        bodyMassKilograms = nil
        bodyMassReadAt = nil
        maximumHeartRate = nil
        maximumHeartRateReadAt = nil
        workoutsByID = [:]
        outboxByAwardID = [:]
        recordedAwardCount = 0
        lastRecordedAward = nil
    }

    func validated() throws -> Self {
        guard schemaVersion == Self.currentSchemaVersion,
              !storeInstanceID.isEmpty,
              revision >= 0,
              activationAt.timeIntervalSince1970.isFinite,
              recordedAwardCount >= 0,
              workoutsByID.count <= 10_000,
              outboxByAwardID.count <= 1_000
        else {
            throw CardioAwardPersistenceError.invalidDocument
        }
        for (awardID, queued) in outboxByAwardID {
            guard awardID == queued.request.awardID else {
                throw CardioAwardPersistenceError.invalidDocument
            }
            _ = try queued.validated()
        }
        for (workoutID, record) in workoutsByID {
            guard CardioWorkoutScoring.isValidWorkoutID(workoutID),
                  record.start.timeIntervalSince1970.isFinite,
                  record.end.timeIntervalSince1970.isFinite
            else {
                throw CardioAwardPersistenceError.invalidDocument
            }
        }
        return self
    }
}

enum CardioAwardPersistenceError: Error {
    case invalidDocument
    case inactiveScope
    case missingApplicationSupportDirectory
}

/// One protected JSON document per server scope, exactly as Energy keeps
/// its ledger: written atomically, excluded from backup, unreadable before
/// first unlock, quarantined rather than overwritten when it will not decode.
actor CardioAwardPersistence {
    enum LoadResult: Sendable {
        case missing
        case loaded(CardioAwardLocalDocument)
        case quarantined
    }

    private let fileManager: FileManager
    private let rootOverride: URL?

    init(fileManager: FileManager = .default, rootOverride: URL? = nil) {
        self.fileManager = fileManager
        self.rootOverride = rootOverride
    }

    func load(scope: String) throws -> LoadResult {
        let url = try fileURL(scope: scope)
        guard fileManager.fileExists(atPath: url.path) else { return .missing }

        // A protected file can be temporarily unreadable before first unlock.
        // That is an I/O failure to retry, not evidence of corrupt contents.
        let data = try Data(contentsOf: url)
        do {
            let document = try JSONDecoder().decode(CardioAwardLocalDocument.self, from: data)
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

    func save(_ document: CardioAwardLocalDocument, scope: String) throws {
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
            throw CardioAwardPersistenceError.missingApplicationSupportDirectory
        }

        return root
            .appendingPathComponent("Ironroad", isDirectory: true)
            .appendingPathComponent("CardioAwards", isDirectory: true)
            .appendingPathComponent("cardio-\(RecoveryEnergyPersistence.scopeToken(scope)).json")
    }
}
