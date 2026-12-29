import IronroadCore
import Foundation

/// What Settings says about the Health weigh-in connection. Deliberately the
/// same five states `CardioAwardConnectionState` gives the Health workout
/// connection.
enum BodyMassHealthSyncConnectionState: String, Codable, Sendable, Equatable {
    case notEnabled
    case enabledNoData
    case active
    case needsAttention
    case unavailable

    var title: String {
        switch self {
        case .notEnabled: "Off"
        case .enabledNoData: "Waiting for a weigh-in"
        case .active: "Syncing weigh-ins"
        case .needsAttention: "Needs attention"
        case .unavailable: "Apple Health unavailable"
        }
    }

    var detail: String {
        switch self {
        case .notEnabled:
            "Weigh-ins recorded in Apple Health are not read. Enter your weight below instead."
        case .enabledNoData:
            "Apple Health access is on. The next weigh-in recorded there is sent to Ironroad's server."
        case .active:
            "Your recorded weight keeps strength scoring current automatically."
        case .needsAttention:
            "The last read from Apple Health failed. Check Health access for Ironroad in Settings."
        case .unavailable:
            "This device has no Health data to read."
        }
    }
}

/// A queued `POST /body-mass`, with the exact bytes that will be sent. A
/// retry after a lost response must be byte-identical so the server answers
/// `duplicate` rather than `conflict` — the same contract
/// `CardioAwardOutboxRequest` keeps for a derived award.
struct BodyMassHealthOutboxEntry: Equatable, Sendable {
    let reading: PreparedBodyMassReading

    init(reading: PreparedBodyMassReading) throws {
        guard reading.request.source == .healthKit else {
            throw BodyMassHealthSyncPersistenceError.invalidDocument
        }
        self.reading = reading
    }
}

enum BodyMassHealthSyncPersistenceError: Error {
    case invalidDocument
    case inactiveScope
    case missingApplicationSupportDirectory
}

struct BodyMassHealthSyncLocalDocument: Sendable, Equatable {
    static let currentSchemaVersion = 1

    var schemaVersion: Int
    var storeInstanceID: String
    var revision: Int64
    /// Weigh-ins recorded before this instant are never read. Set when the
    /// connection is enabled, a fortnight back — the same lookback
    /// `CardioAwardStore.Constants` gives recorded workouts, so switching
    /// this on after a week of manual entries does not throw the week away.
    var activationAt: Date
    var enabled: Bool
    var presentationState: BodyMassHealthSyncConnectionState
    var healthKitAnchor: Data?
    var lastRefreshFailed: Bool
    /// Keyed by reading id (`mass-<uuid>`, derived from the Health sample's
    /// own uuid), so the exact same Health entry can never be queued twice
    /// under two different ids.
    var outboxByReadingID: [String: BodyMassHealthOutboxEntry]
    var recordedCount: Int
    var lastRecordedReadingID: String?
    var lastRecordedKilograms: Double?
    var lastRecordedAt: Date?

    init(activationAt: Date) {
        schemaVersion = Self.currentSchemaVersion
        storeInstanceID = UUID().uuidString.lowercased()
        revision = 0
        self.activationAt = activationAt
        enabled = false
        presentationState = .notEnabled
        healthKitAnchor = nil
        lastRefreshFailed = false
        outboxByReadingID = [:]
        recordedCount = 0
        lastRecordedReadingID = nil
        lastRecordedKilograms = nil
        lastRecordedAt = nil
    }

    func validated() throws -> Self {
        guard schemaVersion == Self.currentSchemaVersion,
              !storeInstanceID.isEmpty,
              revision >= 0,
              activationAt.timeIntervalSince1970.isFinite,
              recordedCount >= 0,
              outboxByReadingID.count <= 1_000
        else {
            throw BodyMassHealthSyncPersistenceError.invalidDocument
        }
        for (readingID, entry) in outboxByReadingID {
            guard readingID == entry.reading.request.readingID else {
                throw BodyMassHealthSyncPersistenceError.invalidDocument
            }
        }
        return self
    }
}

private struct BodyMassHealthSyncCodableDocument: Codable {
    var schemaVersion: Int
    var storeInstanceID: String
    var revision: Int64
    var activationAt: Date
    var enabled: Bool
    var presentationState: BodyMassHealthSyncConnectionState
    var healthKitAnchor: Data?
    var lastRefreshFailed: Bool
    /// Raw request bytes only, exactly as `PhoneBodyMassIntentPersistence`
    /// stores its own pending manual reading — rehydrated through
    /// `PreparedBodyMassReading.restore(body:)` so persisted state can never
    /// diverge from what `record()` would actually send.
    var outboxBodiesByReadingID: [String: Data]
    var recordedCount: Int
    var lastRecordedReadingID: String?
    var lastRecordedKilograms: Double?
    var lastRecordedAt: Date?
}

/// One protected JSON document per server scope, following
/// `CardioAwardPersistence` exactly: written atomically, excluded from
/// backup, unreadable before first unlock, quarantined rather than
/// overwritten when it will not decode.
actor BodyMassHealthSyncPersistence {
    enum LoadResult: Sendable {
        case missing
        case loaded(BodyMassHealthSyncLocalDocument)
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
        let data = try Data(contentsOf: url)
        do {
            let coded = try JSONDecoder().decode(BodyMassHealthSyncCodableDocument.self, from: data)
            var outbox: [String: BodyMassHealthOutboxEntry] = [:]
            for (readingID, body) in coded.outboxBodiesByReadingID {
                let reading = try PreparedBodyMassReading.restore(body: body)
                guard reading.request.readingID == readingID else {
                    throw BodyMassHealthSyncPersistenceError.invalidDocument
                }
                outbox[readingID] = try BodyMassHealthOutboxEntry(reading: reading)
            }
            var document = BodyMassHealthSyncLocalDocument(activationAt: coded.activationAt)
            document.schemaVersion = coded.schemaVersion
            document.storeInstanceID = coded.storeInstanceID
            document.revision = coded.revision
            document.enabled = coded.enabled
            document.presentationState = coded.presentationState
            document.healthKitAnchor = coded.healthKitAnchor
            document.lastRefreshFailed = coded.lastRefreshFailed
            document.outboxByReadingID = outbox
            document.recordedCount = coded.recordedCount
            document.lastRecordedReadingID = coded.lastRecordedReadingID
            document.lastRecordedKilograms = coded.lastRecordedKilograms
            document.lastRecordedAt = coded.lastRecordedAt
            return .loaded(try document.validated())
        } catch {
            let quarantine = url
                .deletingPathExtension()
                .appendingPathExtension("invalid-\(Int(Date().timeIntervalSince1970))-\(UUID().uuidString.lowercased()).json")
            try fileManager.moveItem(at: url, to: quarantine)
            return .quarantined
        }
    }

    func save(_ document: BodyMassHealthSyncLocalDocument, scope: String) throws {
        let document = try document.validated()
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

        let coded = BodyMassHealthSyncCodableDocument(
            schemaVersion: document.schemaVersion, storeInstanceID: document.storeInstanceID,
            revision: document.revision, activationAt: document.activationAt, enabled: document.enabled,
            presentationState: document.presentationState, healthKitAnchor: document.healthKitAnchor,
            lastRefreshFailed: document.lastRefreshFailed,
            outboxBodiesByReadingID: document.outboxByReadingID.mapValues { $0.reading.body },
            recordedCount: document.recordedCount, lastRecordedReadingID: document.lastRecordedReadingID,
            lastRecordedKilograms: document.lastRecordedKilograms, lastRecordedAt: document.lastRecordedAt
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(coded)
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    private func fileURL(scope: String) throws -> URL {
        let root: URL
        if let rootOverride {
            root = rootOverride
        } else if let applicationSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            root = applicationSupport
        } else {
            throw BodyMassHealthSyncPersistenceError.missingApplicationSupportDirectory
        }
        return root
            .appendingPathComponent("Ironroad", isDirectory: true)
            .appendingPathComponent("BodyMassHealthSync", isDirectory: true)
            .appendingPathComponent("bodymass-\(RecoveryEnergyPersistence.scopeToken(scope)).json")
    }
}
