import CryptoKit
import Foundation
import IronroadCore

struct CachedReadSnapshot<Value: Codable & Sendable>: Codable, Sendable {
    let schemaVersion: Int
    let scope: String
    let savedAt: Date
    let value: Value
    var observedAt: Date? = nil
}

enum ReadSnapshotCacheError: Error, LocalizedError {
    case unreadable
    case cannotSave

    var errorDescription: String? {
        switch self {
        case .unreadable: "Saved results could not be read. Connect to load them again."
        case .cannotSave: "Results updated, but could not be saved for offline use."
        }
    }
}

/// Last successful read, not an event ledger. Invalid data is never displayed;
/// the next valid network read may atomically replace an unreadable snapshot.
struct ReadSnapshotCache<Value: Codable & Sendable>: Sendable {
    private let rootURL: URL
    private let kind: String
    private let validate: @Sendable (Value) throws -> Void
    private let cachedValue: @Sendable (Value) -> Value

    init(kind: String, rootURL: URL? = nil,
         cachedValue: @escaping @Sendable (Value) -> Value = { $0 },
         validate: @escaping @Sendable (Value) throws -> Void) {
        self.kind = kind
        self.rootURL = rootURL ?? FileManager.default.urls(
            for: .applicationSupportDirectory, in: .userDomainMask
        )[0].appendingPathComponent("Ironroad/ReadSnapshots", isDirectory: true)
        self.validate = validate
        self.cachedValue = cachedValue
    }

    func load(scope: String) throws -> CachedReadSnapshot<Value>? {
        let url = fileURL(scope: scope)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        do {
            let record = try JSONDecoder().decode(CachedReadSnapshot<Value>.self,
                                                  from: Data(contentsOf: url))
            guard record.schemaVersion == 1, record.scope == scope,
                  record.savedAt.timeIntervalSinceReferenceDate.isFinite,
                  record.observedAt?.timeIntervalSinceReferenceDate.isFinite != false else {
                throw ReadSnapshotCacheError.unreadable
            }
            let value = cachedValue(record.value)
            try validate(value)
            return .init(schemaVersion: record.schemaVersion, scope: record.scope,
                         savedAt: record.savedAt, value: value, observedAt: record.observedAt)
        } catch {
            throw ReadSnapshotCacheError.unreadable
        }
    }

    func save(_ value: Value, at date: Date, scope: String, observedAt: Date? = nil) throws {
        do {
            let value = cachedValue(value)
            try validate(value)
            guard date.timeIntervalSinceReferenceDate.isFinite,
                  observedAt?.timeIntervalSinceReferenceDate.isFinite != false,
                  scope != "unconfigured" else {
                throw ReadSnapshotCacheError.cannotSave
            }
            let data = try JSONEncoder().encode(CachedReadSnapshot(
                schemaVersion: 1, scope: scope, savedAt: date, value: value, observedAt: observedAt
            ))
            try OutOfBackups.makeFolder(rootURL)
            try data.write(to: fileURL(scope: scope),
                           options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } catch {
            throw ReadSnapshotCacheError.cannotSave
        }
    }

    /// A definite server answer can invalidate a formerly successful read.
    /// Only this kind/account's snapshot is removed; other scopes survive.
    func invalidate(scope: String) throws {
        let url = fileURL(scope: scope)
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        try FileManager.default.removeItem(at: url)
    }

    func fileURL(scope: String) -> URL {
        let digest = SHA256.hash(data: Data(scope.utf8))
            .map { String(format: "%02x", $0) }.joined()
        return rootURL.appendingPathComponent("\(kind)-\(digest).json")
    }
}

enum ReadPayloadValidation {
    static func equipment(_ value: EquipmentStatePayload) throws {
        let worn = value.items.filter(\.isEquipped)
        guard Set(value.items.map(\.id)).count == value.items.count,
              Set(worn.map(\.item.slot)).count == worn.count,
              value.items.allSatisfy({ owned in
                  owned.item == EquipmentCatalog.item(owned.item.id)
                      && !owned.sourceWorkoutID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                      && owned.acquiredAt.timeIntervalSinceReferenceDate.isFinite
              }) else { throw SkillsAPIError.malformedResponse }
    }

    static func syncStatus(_ payload: WorkoutSyncPayload) throws {
        let dates = [payload.connectedAt, payload.bootstrapCompletedAt,
                     payload.lastSourceContactAt, payload.lastCompletedSourceCheckAt,
                     payload.lastSuccessfulImportAt].compactMap { $0 }
        guard payload.schemaVersion == WorkoutSyncPayload.currentSchemaVersion,
              payload.queuedCount >= 0, payload.processingCount >= 0, payload.failedCount >= 0,
              dates.allSatisfy({ $0.timeIntervalSinceReferenceDate.isFinite }) else {
            throw SkillsAPIError.malformedResponse
        }
    }

    static func skills(_ payload: SkillsPayload) throws {
        do { try payload.validateDecayForecast() }
        catch { throw SkillsAPIError.malformedResponse }
        if let wallet = payload.kinetics {
            guard wallet.balance >= 0, (0..<Kinetics.unitsPerCoin).contains(wallet.remainderUnits),
                  wallet.balanceThousandths / Kinetics.thousandthsPerCoin == wallet.balance else {
                throw SkillsAPIError.malformedResponse
            }
        }
        guard Set(payload.skills.map(\.skill)).count == payload.skills.count,
              payload.bestPower.map({ (1...LevelCurve.maximumLevel).contains($0) }) ?? true else {
            throw SkillsAPIError.malformedResponse
        }
        for row in payload.skills {
            guard (1...LevelCurve.maximumLevel).contains(row.level),
                  (1...LevelCurve.maximumLevel).contains(row.peakLevel),
                  (1...LevelCurve.maximumLevel).contains(row.bestHeldLevel ?? row.level),
                  [row.earnedXP, row.grantedXP, row.totalXP, row.decayed]
                    .allSatisfy({ $0.isFinite && $0 >= 0 && $0 < Double(Int.max) }),
                  row.progress.isFinite, (0...1).contains(row.progress),
                  row.xpToNextLevel.map({ $0 >= 0 }) ?? true else {
                throw SkillsAPIError.malformedResponse
            }
        }
    }

    static func workouts(_ payload: WorkoutListPayload) throws {
        guard Set(payload.workouts.map(\.id)).count == payload.workouts.count else {
            throw SkillsAPIError.malformedResponse
        }
        for row in payload.workouts {
            guard !row.id.isEmpty, row.exerciseCount >= 0,
                  row.endedAt.timeIntervalSinceReferenceDate.isFinite,
                  row.totalXP.isFinite, row.totalXP >= 0,
                  Set(row.attributions.map(\.skill)).count == row.attributions.count,
                  row.attributions.allSatisfy({ $0.xp.isFinite && $0.xp >= 0 }) else {
                throw SkillsAPIError.malformedResponse
            }
        }
    }
}

extension ReadSnapshotCache where Value == SkillsPayload {
    static func skills(rootURL: URL? = nil) -> Self {
        .init(kind: "skills", rootURL: rootURL, cachedValue: {
            SkillsPayload(skills: $0.skills, totalLevel: $0.totalLevel, kinetics: $0.kinetics, bestPower: $0.bestPower, worn: $0.worn)
        }, validate: ReadPayloadValidation.skills)
    }
}

extension ReadSnapshotCache where Value == WorkoutListPayload {
    static func history(rootURL: URL? = nil) -> Self {
        .init(kind: "history", rootURL: rootURL, validate: ReadPayloadValidation.workouts)
    }
}

extension ReadSnapshotCache where Value == WorkoutSyncPayload {
    static func syncStatus(rootURL: URL? = nil) -> Self {
        .init(kind: "sync-status", rootURL: rootURL, validate: ReadPayloadValidation.syncStatus)
    }
}
