import Foundation

/// Honest connection states for optional sleep recovery. HealthKit does not
/// reveal read denial, so no state claims that the app can distinguish it.
public enum SleepRecoveryConnectionState: String, Codable, Sendable, Equatable {
    case notEnabled
    case unavailable
    case enabledNoData
    case active
    case needsAttention
}

public enum RecoveryEnergyDeviceSnapshotError: Error, Sendable, Equatable {
    case unsupportedSchemaVersion(Int)
    case invalidStoreInstanceID
    case invalidRevision(Int64)
    case invalidBalance(Int)
    case inconsistentBand
    case tooManyEntries(Int)
    case inconsistentEntries
}

/// The privacy-bounded latest-state value copied from iPhone to Apple Watch.
/// Raw sleep samples, UUIDs, stages, sources, and query anchors are absent by
/// construction and must remain absent from future schema versions.
public struct RecoveryEnergyDeviceSnapshot: Codable, Sendable, Equatable {
    public static let schemaVersion = 1
    public static let maximumEntryCount = 20

    public let schemaVersion: Int
    public let storeInstanceID: String
    public let revision: Int64
    public let balance: Int
    public let band: RecoveryEnergyBand
    public let entries: [RecoveryEnergyLedgerEntry]
    public let sleepState: SleepRecoveryConnectionState
    public let refreshedAt: Date
    /// Whether the reading this Energy carries on from counts the player's real
    /// nights, on another device. Nil from an iPhone app that did not say.
    public let sleepCountsElsewhere: Bool?
    /// The Energy a usual night gives this player, which the few entries here
    /// cannot tell. Nil until enough have been measured, and from an older app.
    public let usualNight: Int?

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case storeInstanceID
        case revision
        case balance
        case band
        case entries
        case sleepState
        case refreshedAt
        case sleepCountsElsewhere
        case usualNight
    }

    public init(
        schemaVersion: Int = Self.schemaVersion,
        storeInstanceID: String,
        revision: Int64,
        balance: Int,
        band: RecoveryEnergyBand,
        entries: [RecoveryEnergyLedgerEntry],
        sleepState: SleepRecoveryConnectionState,
        refreshedAt: Date,
        sleepCountsElsewhere: Bool? = nil,
        usualNight: Int? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.storeInstanceID = storeInstanceID
        self.revision = revision
        self.balance = balance
        self.band = band
        self.entries = Array(entries.suffix(Self.maximumEntryCount)).map(
            Self.privacyBoundedReplicaEntry
        )
        self.sleepState = sleepState
        self.refreshedAt = refreshedAt
        self.sleepCountsElsewhere = sleepCountsElsewhere
        self.usualNight = usualNight
    }

    /// Decoding is itself a privacy boundary. The public initializer already
    /// removes sleep duration, stage wording and detail, but synthesized Codable
    /// would otherwise bypass that initializer and admit those fields from a
    /// persisted or transferred payload.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        storeInstanceID = try container.decode(
            String.self,
            forKey: .storeInstanceID
        )
        revision = try container.decode(Int64.self, forKey: .revision)
        balance = try container.decode(Int.self, forKey: .balance)
        band = try container.decode(RecoveryEnergyBand.self, forKey: .band)
        entries = try container.decode(
            [RecoveryEnergyLedgerEntry].self,
            forKey: .entries
        ).map(Self.privacyBoundedReplicaEntry)
        sleepState = try container.decode(
            SleepRecoveryConnectionState.self,
            forKey: .sleepState
        )
        refreshedAt = try container.decode(Date.self, forKey: .refreshedAt)
        sleepCountsElsewhere = try container.decodeIfPresent(Bool.self, forKey: .sleepCountsElsewhere)
        usualNight = try container.decodeIfPresent(Int.self, forKey: .usualNight)
    }

    /// "Not enabled" and "no sleep data yet" are about this iPhone, and would
    /// say too much while the reading it follows counts real nights.
    public var sleepIsInLatestReading: Bool {
        sleepCountsElsewhere == true && (sleepState == .notEnabled || sleepState == .enabledNoData)
    }

    public static func initial(now: Date = Date()) -> Self {
        Self(
            storeInstanceID: "uninitialised",
            revision: 0,
            balance: RecoveryEnergyRules.default.initialBalance,
            band: .energized,
            entries: [],
            sleepState: .notEnabled,
            refreshedAt: now
        )
    }

    /// False for `initial`, which stands where no iPhone has counted any Energy yet.
    public var isFromAStore: Bool { storeInstanceID != "uninitialised" }

    @discardableResult
    public func validated() throws -> Self {
        guard schemaVersion == Self.schemaVersion else {
            throw RecoveryEnergyDeviceSnapshotError.unsupportedSchemaVersion(
                schemaVersion
            )
        }
        guard !storeInstanceID.isEmpty else {
            throw RecoveryEnergyDeviceSnapshotError.invalidStoreInstanceID
        }
        guard revision >= 0 else {
            throw RecoveryEnergyDeviceSnapshotError.invalidRevision(revision)
        }
        guard RecoveryEnergyRules.supportedBalanceRange.contains(balance) else {
            throw RecoveryEnergyDeviceSnapshotError.invalidBalance(balance)
        }
        guard RecoveryEnergyCalculator.band(for: balance) == band else {
            throw RecoveryEnergyDeviceSnapshotError.inconsistentBand
        }
        guard entries.count <= Self.maximumEntryCount else {
            throw RecoveryEnergyDeviceSnapshotError.tooManyEntries(entries.count)
        }

        for entry in entries {
            // The replica does not carry the rules schedule, so each row is
            // checked against the widest supported bounds.
            try entry.event.validated(rules: RecoveryEnergyRules.widestEventBounds)
            guard RecoveryEnergyRules.supportedBalanceRange.contains(entry.balanceBefore),
                  RecoveryEnergyRules.supportedBalanceRange.contains(entry.balanceAfter),
                  entry.appliedDelta == entry.balanceAfter - entry.balanceBefore
            else {
                throw RecoveryEnergyDeviceSnapshotError.inconsistentEntries
            }
        }
        for pair in zip(entries, entries.dropFirst()) {
            guard pair.0.balanceAfter == pair.1.balanceBefore else {
                throw RecoveryEnergyDeviceSnapshotError.inconsistentEntries
            }
        }
        if let latest = entries.last, latest.balanceAfter != balance {
            throw RecoveryEnergyDeviceSnapshotError.inconsistentEntries
        }
        guard refreshedAt.timeIntervalSince1970.isFinite else {
            throw RecoveryEnergyDeviceSnapshotError.inconsistentEntries
        }
        return self
    }

    public func canReplace(_ current: Self) -> Bool {
        guard (try? validated()) != nil else { return false }
        if storeInstanceID != current.storeInstanceID { return true }
        return revision > current.revision
    }

    public var latestEntry: RecoveryEnergyLedgerEntry? { entries.last }

    /// Watch needs the visible cause and applied Energy delta, not exact
    /// HealthKit-derived durations or stage detail. Phone history retains the
    /// richer local row; the replica deliberately reduces it at construction.
    private static func privacyBoundedReplicaEntry(
        _ entry: RecoveryEnergyLedgerEntry
    ) -> RecoveryEnergyLedgerEntry {
        guard entry.kind == .sleep else { return entry }
        let isBonus = entry.isDeepSleepBonus
        let event = RecoveryEnergyEvent(
            id: isBonus
                ? entry.id.replacingOccurrences(
                    of: ":deep-bonus",
                    with: ":bonus"
                )
                : entry.id,
            kind: .sleep,
            effectiveAt: entry.effectiveAt,
            requestedDelta: entry.requestedDelta,
            // A standard night carries no measured sleep, so its name is safe to
            // keep and tells the player where the points came from.
            title: isBonus ? "Sleep bonus" : entry.isAssumedNight ? "Standard night" : "Sleep recovery",
            detail: nil,
            sleepDurationSeconds: nil
        )
        return RecoveryEnergyLedgerEntry(
            event: event,
            balanceBefore: entry.balanceBefore,
            appliedDelta: entry.appliedDelta,
            balanceAfter: entry.balanceAfter
        )
    }
}
