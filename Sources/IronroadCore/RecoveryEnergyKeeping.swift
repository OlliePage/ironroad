import Foundation

/// Which ledger keeps a player's Energy when they have more than one device.
/// The server decides; a device uses the same rule to know when to ask.
public enum RecoveryEnergyKeeping {
    /// Between two devices that both assume their nights, the other waits this
    /// long: neither has anything the keeper lacks.
    public static let equalSilence: TimeInterval = 8 * 3_600
    /// A device that knows less, or does not say, waits this long.
    public static let longSilence: TimeInterval = 36 * 3_600

    public static func requiredSilence(
        claimant: RecoveryEnergySnapshotUploadPayload.SleepSource?,
        keeper: RecoveryEnergySnapshotUploadPayload.SleepSource?
    ) -> TimeInterval {
        switch (claimant, keeper) {
        // A device says it measured only when Health has shown it a night the
        // keeper has not counted. Waiting would price the morning's workout
        // without it: iCloud can bring it to the keeper days late.
        case (.measured, .assumed), (.measured, .measured): 0
        case (.assumed, .assumed): equalSilence
        case (.assumed, .measured), (nil, _), (_, nil): longSilence
        }
    }

    public static func mayTakeOver(
        claimant: RecoveryEnergySnapshotUploadPayload.SleepSource?,
        keeper: RecoveryEnergySnapshotUploadPayload.SleepSource?,
        keeperSilentFor silence: TimeInterval
    ) -> Bool {
        silence >= requiredSilence(claimant: claimant, keeper: keeper)
    }
}

/// What `GET /energy/reading` answers. `reading` is null for a player with none.
public struct RecoveryEnergyReadingPayload: Codable, Sendable, Equatable {
    public static let currentSchemaVersion = 1

    public struct Keeper: Codable, Sendable, Equatable {
        public let storeInstanceID: String
        public let sleepSource: RecoveryEnergySnapshotUploadPayload.SleepSource?
        /// When the server last stored a reading from this ledger.
        public let heardFromAt: Date

        public init(storeInstanceID: String, sleepSource: RecoveryEnergySnapshotUploadPayload.SleepSource?,
                    heardFromAt: Date) {
            self.storeInstanceID = storeInstanceID
            self.sleepSource = sleepSource
            self.heardFromAt = heardFromAt
        }
    }

    public struct Reading: Codable, Sendable, Equatable {
        public let snapshotID: String
        public let storeInstanceID: String
        public let energyRulesVersion: Int
        public let balance: Int
        public let asOf: Date
        public let workoutCursor: Int64
        public let passiveAnchor: Date
        public let sleepSource: RecoveryEnergySnapshotUploadPayload.SleepSource?
        public let timeZoneIdentifier: String?
        public let costRevisionCursor: Int64?
        public let receivedAt: Date

        public init(snapshotID: String, storeInstanceID: String, energyRulesVersion: Int, balance: Int,
                    asOf: Date, workoutCursor: Int64, passiveAnchor: Date,
                    sleepSource: RecoveryEnergySnapshotUploadPayload.SleepSource?,
                    timeZoneIdentifier: String?, costRevisionCursor: Int64?, receivedAt: Date) {
            self.snapshotID = snapshotID
            self.storeInstanceID = storeInstanceID
            self.energyRulesVersion = energyRulesVersion
            self.balance = balance
            self.asOf = asOf
            self.workoutCursor = workoutCursor
            self.passiveAnchor = passiveAnchor
            self.sleepSource = sleepSource
            self.timeZoneIdentifier = timeZoneIdentifier
            self.costRevisionCursor = costRevisionCursor
            self.receivedAt = receivedAt
        }
    }

    public let schemaVersion: Int
    public let keeper: Keeper?
    public let reading: Reading?

    public init(schemaVersion: Int = Self.currentSchemaVersion, keeper: Keeper?, reading: Reading?) {
        self.schemaVersion = schemaVersion
        self.keeper = keeper
        self.reading = reading
    }

    private enum CodingKeys: String, CodingKey { case schemaVersion, keeper, reading }

    /// `reading` and `keeper` are always written, as null when there is none.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(schemaVersion, forKey: .schemaVersion)
        try container.encode(keeper, forKey: .keeper)
        try container.encode(reading, forKey: .reading)
    }

    @discardableResult
    public func validated() throws -> Self {
        guard schemaVersion == Self.currentSchemaVersion else {
            throw RecoveryEnergySnapshotValidationError.unsupportedSchemaVersion(schemaVersion)
        }
        guard (keeper == nil) == (reading == nil) else {
            throw RecoveryEnergySnapshotValidationError.invalidStoreInstanceID
        }
        if let reading {
            try RecoveryEnergySnapshotUploadPayload(
                snapshotID: reading.snapshotID, storeInstanceID: reading.storeInstanceID, ledgerRevision: 0,
                energyRulesVersion: reading.energyRulesVersion, balance: reading.balance, asOf: reading.asOf,
                workoutCursor: reading.workoutCursor, passiveAnchor: reading.passiveAnchor,
                sleepSource: reading.sleepSource, timeZoneIdentifier: reading.timeZoneIdentifier,
                costRevisionCursor: reading.costRevisionCursor).validated()
        }
        return self
    }
}

extension RecoveryEnergyXPOutcomePayload {
    /// The answer to a device that does not keep this player's Energy: nothing
    /// was decided on its word, and the question stays open for the keeper.
    public func waitingForTheKeeper() -> Self {
        .init(status: .pending, preWorkoutBalance: nil, tier: nil,
              multiplier: .init(numerator: 1, denominator: 1), formulaVersion: formulaVersion,
              baseXP: baseXP, awardedXP: baseXP, finalizationPolicy: finalizationPolicy,
              evidenceSource: evidenceSource)
    }
}
