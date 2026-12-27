import IronroadCore
import Foundation

struct RecoveryEnergyLocalDocument: Codable, Sendable, Equatable {
    static let currentSchemaVersion = 1
    /// A ledger that began from another device's reading. An older build would
    /// replay it from 100 and upload that as the keeper, so it must not open it.
    static let carriedSchemaVersion = 2
    static let currentSleepSampleModelVersion = 2

    var lastSnapshotUpload: LastSnapshotUpload?

    var schemaVersion: Int
    var storeInstanceID: String
    var revision: Int64
    var activationAt: Date
    var workoutCursor: Int64
    var lastPassiveIntervalIndex: Int?
    var events: [RecoveryEnergyEvent]
    var sleepRecoveryEnabled: Bool
    var sleepPresentationState: SleepRecoveryConnectionState
    var healthKitAnchor: Data?
    var sleepSamplesByID: [String: SleepRecoverySample]
    var lastSleepRefreshFailed: Bool
    /// Missing means the legacy coarse-only sample model. This optional marker
    /// lets old protected documents decode without changing the shared wire
    /// schema or quarantining valid Energy history.
    var sleepSampleModelVersion: Int?
    /// A legacy staged descriptor has no exact Core/Deep/REM identity. Keep
    /// retrying an unanchored read until HealthKit samples are actually
    /// returned; an empty result may only mean that read access is hidden.
    var sleepStageBackfillPending: Bool?
    /// A privacy reset clears raw descriptors but deliberately retains derived
    /// history. Missing keeps older documents decodable; `true` requires a
    /// nonempty unanchored read before that history may be reconciled.
    var sleepAuthoritativeReadPending: Bool?
    /// Durable, privacy-bounded second-phase requests, including their exact
    /// sorted-key HTTP bodies. The value decoder accepts the legacy typed-only
    /// shape; optional keeps pre-Energy-XP documents source-compatible.
    var xpAttestationOutboxByWorkoutID:
        [String: RecoveryEnergyXPOutboxRequest]?
    /// The server's Energy rules history, from the newest debit page. Missing
    /// means v1 throughout (older documents and servers before rules v2).
    var rulesSchedule: RecoveryEnergyRulesSchedule?
    /// Highest server workout-cost revision applied to `events`. Missing means
    /// none yet, so documents saved before rules v3 decode unchanged.
    var costRevisionCursor: Int64?
    /// Standard nights are credited only for time after this instant. Set when
    /// Sleep recovery is switched off, so nights spent with it on (measured by
    /// Apple Health) are never also credited as assumed. Missing means the
    /// ledger's own activation.
    var standardNightsFrom: Date?
    /// Set once `/energy/workout-cost-revisions` has answered successfully.
    /// That route shipped with the server that accepts the v3 reading fields;
    /// the server before it refuses any reading with keys beyond the nine it
    /// knows, so until this is true readings go without them. Missing in
    /// documents saved before rules v3.
    var serverServesCostRevisions: Bool?
    /// Set when this ledger carries on Energy the account already had. Missing
    /// means it began here at 100, and nothing below differs from before.
    var carriedStart: RecoveryEnergyCarriedStart?
    /// Rows from before the present start, for the Energy page only.
    var pastRows: [RecoveryEnergyPastRow]?
    /// Health has shown this ledger a real night, so real nights count from
    /// then on. A ledger that carried its Energy on keeps the same fact in
    /// `carriedStart`. Missing in documents saved before December 2026.
    var hasSeenRealNight: Bool?
    /// The standard nights that stand in for real ones nobody recorded, by
    /// event ID. Only these give way when the real night turns up. Missing
    /// means none.
    var standInNightIDs: Set<String>?

    var schedule: RecoveryEnergyRulesSchedule { rulesSchedule ?? .v1Only }

    init(activationAt: Date) {
        lastSnapshotUpload = nil
        schemaVersion = Self.currentSchemaVersion
        storeInstanceID = UUID().uuidString.lowercased()
        revision = 0
        self.activationAt = activationAt
        workoutCursor = 0
        lastPassiveIntervalIndex = nil
        events = []
        sleepRecoveryEnabled = false
        sleepPresentationState = .notEnabled
        healthKitAnchor = nil
        sleepSamplesByID = [:]
        lastSleepRefreshFailed = false
        sleepSampleModelVersion = Self.currentSleepSampleModelVersion
        sleepStageBackfillPending = false
        sleepAuthoritativeReadPending = false
        xpAttestationOutboxByWorkoutID = [:]
        rulesSchedule = nil
        costRevisionCursor = nil
        standardNightsFrom = nil
        serverServesCostRevisions = nil
        carriedStart = nil
        pastRows = nil
        hasSeenRealNight = nil
        standInNightIDs = nil
    }

    /// Sleep goes on: by the player's tap, or in a new document that keeps
    /// their saved choice. With no anchor the next refresh reads everything
    /// Health holds since `activationAt`. Each night has one event ID, so
    /// reading a night again replaces its event and never adds another.
    mutating func turnSleepRecoveryOn() {
        sleepRecoveryEnabled = true
        healthKitAnchor = nil
        sleepAuthoritativeReadPending = true
        lastSleepRefreshFailed = false
        sleepPresentationState = .enabledNoData
    }

    func validated() throws -> Self {
        guard schemaVersion == (carriedStart == nil ? Self.currentSchemaVersion : Self.carriedSchemaVersion),
              !storeInstanceID.isEmpty,
              revision >= 0,
              activationAt.timeIntervalSince1970.isFinite,
              workoutCursor >= 0,
              (costRevisionCursor ?? 0) >= 0,
              (standardNightsFrom?.timeIntervalSince1970.isFinite ?? true),
              (lastPassiveIntervalIndex ?? -1) >= -1,
              (1...Self.currentSleepSampleModelVersion).contains(
                  sleepSampleModelVersion ?? 1
              )
        else {
            throw RecoveryEnergyPersistenceError.invalidDocument
        }
        if let lastSnapshotUpload {
            guard lastSnapshotUpload.storeInstanceID == storeInstanceID,
                  lastSnapshotUpload.revision >= 0,
                  lastSnapshotUpload.revision <= revision,
                  lastSnapshotUpload.uploadedAt.timeIntervalSince1970.isFinite else {
                throw RecoveryEnergyPersistenceError.invalidDocument
            }
        }
        do {
            try schedule.validated()
        } catch {
            throw RecoveryEnergyPersistenceError.invalidDocument
        }
        if let carriedStart {
            guard carriedStart.asOf == activationAt,
                  carriedStart.passiveAnchor <= carriedStart.asOf,
                  carriedStart.workoutCursor >= 0, workoutCursor >= carriedStart.workoutCursor,
                  carriedStart.costRevisionCursor >= 0,
                  (costRevisionCursor ?? 0) >= carriedStart.costRevisionCursor,
                  events.allSatisfy({ $0.effectiveAt >= carriedStart.asOf }),
                  carriedStart.standing == .keeping || (xpAttestationOutboxByWorkoutID ?? [:]).isEmpty
            else { throw RecoveryEnergyPersistenceError.invalidDocument }
        }
        guard (pastRows?.count ?? 0) <= Self.maximumPastRows else {
            throw RecoveryEnergyPersistenceError.invalidDocument
        }
        _ = try replay()
        let outbox = xpAttestationOutboxByWorkoutID ?? [:]
        guard outbox.count <= 1_000 else {
            throw RecoveryEnergyPersistenceError.invalidDocument
        }
        for (workoutID, request) in outbox {
            let attestation = request.attestation
            guard workoutID == attestation.workoutID,
                  attestation.storeInstanceID == storeInstanceID,
                  RecoveryEnergyRules.supported(
                    schemaVersion: attestation.energyRulesVersion
                  ) != nil,
                  RecoveryEnergyXPRules.supported(
                    formulaVersion: attestation.formulaVersion,
                    evidenceVersion: attestation.evidenceVersion
                  ) != nil,
                  attestation.ledgerRevision <= revision,
                  attestation.workoutCursor <= workoutCursor,
                  attestation.evidenceStatus == .complete
            else {
                throw RecoveryEnergyPersistenceError.invalidDocument
            }
            do {
                try request.validated()
                try attestation.validated()
            } catch {
                throw RecoveryEnergyPersistenceError.invalidDocument
            }
        }
        return self
    }
}

enum RecoveryEnergyPersistenceError: Error {
    case invalidDocument
    case inactiveScope
    case missingApplicationSupportDirectory
}

actor RecoveryEnergyPersistence {
    enum LoadResult: Sendable {
        case missing
        case loaded(RecoveryEnergyLocalDocument)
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
            let document = try JSONDecoder().decode(
                RecoveryEnergyLocalDocument.self,
                from: data
            )
            return .loaded(try document.validated())
        } catch {
            let quarantine = url
                .deletingPathExtension()
                .appendingPathExtension(
                    "invalid-\(Int(Date().timeIntervalSince1970))-\(UUID().uuidString.lowercased()).json"
                )
            // Only report quarantine after the invalid bytes are safely moved.
            // A move failure propagates so a later save cannot overwrite them.
            try fileManager.moveItem(at: url, to: quarantine)
            return .quarantined
        }
    }

    func save(_ document: RecoveryEnergyLocalDocument, scope: String) throws {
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

    /// Whether any Energy file but this account's own has Sleep recovery on.
    /// Throws when one can't be read to tell, or when no account's file is left:
    /// on a phone set up from a backup the folder is missing, or holds only what
    /// a launch with no connection put there. Files set aside as invalid were
    /// replaced when that happened, so whether they were on doesn't count.
    func anotherFileHasSleepOn(besides scope: String) throws -> Bool {
        let own = try fileURL(scope: scope)
        let folder = own.deletingLastPathComponent()
        let files = try fileManager.contentsOfDirectory(atPath: folder.path)
            .filter { $0.hasPrefix("energy-") && $0.hasSuffix(".json") }
        let unconfigured = "energy-\(Self.scopeToken(RecoveryEnergyScopeIdentity.unconfigured))."
        guard files.contains(where: { !$0.hasPrefix(unconfigured) }) else {
            throw CocoaError(.fileReadNoSuchFile)
        }
        return try files.contains { name in
            guard !name.contains(".invalid-"), name != own.lastPathComponent else { return false }
            let data = try Data(contentsOf: folder.appendingPathComponent(name))
            return try JSONDecoder().decode(RecoveryEnergyLocalDocument.self, from: data)
                .sleepRecoveryEnabled
        }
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
            throw RecoveryEnergyPersistenceError.missingApplicationSupportDirectory
        }

        return root
            .appendingPathComponent("Ironroad", isDirectory: true)
            .appendingPathComponent("RecoveryEnergy", isDirectory: true)
            .appendingPathComponent("energy-\(Self.scopeToken(scope)).json")
    }

    static func scopeToken(_ value: String) -> String {
        var hash: UInt64 = 14_695_981_039_346_656_037
        for byte in value.utf8 {
            hash ^= UInt64(byte)
            hash &*= 1_099_511_628_211
        }
        return String(hash, radix: 16)
    }
}

/// Acknowledges only the facts captured by the successful PUT. Bookkeeping
/// lives outside Energy revision changes, so it cannot create an upload loop.
struct LastSnapshotUpload: Codable, Sendable, Equatable {
    let storeInstanceID: String
    let revision: Int64
    let uploadedAt: Date
    /// What the server was told beyond the revision. Missing in receipts saved
    /// before rules v3, so the first v3 refresh uploads once to state them.
    var costRevisionCursor: Int64?
    var sleepSource: String?

    init(storeInstanceID: String, revision: Int64, uploadedAt: Date,
         costRevisionCursor: Int64? = nil, sleepSource: String? = nil) {
        self.storeInstanceID = storeInstanceID
        self.revision = revision
        self.uploadedAt = uploadedAt
        self.costRevisionCursor = costRevisionCursor
        self.sleepSource = sleepSource
    }
}

struct RecoveryEnergySnapshotUploadPolicy {
    static func shouldUpload(last: LastSnapshotUpload?, storeInstanceID: String, revision: Int64,
                             now: Date, passiveIsDurable: Bool, hasWriteConfiguration: Bool,
                             costRevisionCursor: Int64? = nil, sleepSource: String? = nil) -> Bool {
        guard passiveIsDurable, hasWriteConfiguration else { return false }
        guard let last, last.storeInstanceID == storeInstanceID else { return true }
        // The server ignores a phone reading that predates a cost revision or
        // states a different sleep source, so either change is worth a new one.
        if (last.costRevisionCursor ?? 0) != (costRevisionCursor ?? 0) || last.sleepSource != sleepSource {
            return true
        }
        return revision > last.revision || now.timeIntervalSince(last.uploadedAt) >= 3600
    }

    /// States the rules in force at `asOf` and that era's passive anchor, so
    /// the server's roll-forward ticks exactly where this phone will.
    static func payload(from document: RecoveryEnergyLocalDocument, balance: Int, asOf: Date,
                        snapshotID: String,
                        timeZoneIdentifier: String = TimeZone.current.identifier) -> RecoveryEnergySnapshotUploadPayload {
        let schedule = document.schedule
        let fields = v3Fields(of: document)
        return RecoveryEnergySnapshotUploadPayload(snapshotID: snapshotID, storeInstanceID: document.storeInstanceID,
            ledgerRevision: document.revision,
            energyRulesVersion: schedule.rules(at: asOf).schemaVersion,
            balance: balance, asOf: asOf, workoutCursor: document.workoutCursor,
            passiveAnchor: schedule.passiveAnchor(for: document.passiveAnchor, at: asOf),
            sleepSource: fields?.sleepSource, timeZoneIdentifier: fields.map { _ in timeZoneIdentifier },
            costRevisionCursor: fields?.costRevisionCursor,
            continuesSnapshotID: document.carriedStart.flatMap { $0.standing == .claiming ? $0.confirmedSnapshotID : nil })
    }

    /// The v3 reading fields, or nil while the server has not shown it accepts
    /// them (phone-first rollout: the older server answers 400 to a body with
    /// extra keys, so the reading would be lost).
    static func v3Fields(of document: RecoveryEnergyLocalDocument)
        -> (sleepSource: RecoveryEnergySnapshotUploadPayload.SleepSource, costRevisionCursor: Int64)? {
        guard document.serverServesCostRevisions == true else { return nil }
        return (document.measuresSleep ? .measured : .assumed, document.costRevisionCursor ?? 0)
    }
}
