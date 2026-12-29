import Foundation

/// Structural failures at a snapshot or roll-forward boundary. Relative clock
/// freshness and the account's debit high-water are checked by the server.
public enum RecoveryEnergySnapshotValidationError: Error, Sendable, Equatable {
    case unsupportedSchemaVersion(Int)
    case unsupportedEnergyRulesVersion(Int)
    case invalidSnapshotID
    case invalidStoreInstanceID
    case invalidLedgerRevision(Int64)
    case invalidBalance(Int)
    case invalidCursor(Int64)
    case invalidDate
    case invalidTemporalOrdering
    case invalidSleepSource
    case invalidTimeZone
}

/// One dated statement of the iPhone's Energy. Only derived values travel;
/// sleep samples, stages, sources and HealthKit anchors remain on the phone.
public struct RecoveryEnergySnapshotUploadPayload: Codable, Sendable, Equatable {
    public static let currentSchemaVersion = 1
    public let schemaVersion: Int
    public let snapshotID: String
    public let storeInstanceID: String
    public let ledgerRevision: Int64
    public let energyRulesVersion: Int
    public let balance: Int
    public let asOf: Date
    public let workoutCursor: Int64
    public let passiveAnchor: Date
    /// Rules v3: whether this ledger counts measured sleep or credits the
    /// "standard night" while Sleep recovery is off. Absent from phones that
    /// predate v3, which the server reads as today's behaviour (no nights).
    public let sleepSource: SleepSource?
    /// The phone's time zone, which places each standard night at local 07:00.
    public let timeZoneIdentifier: String?
    /// The highest workout cost revision this ledger had applied. A reading
    /// that contains a debit at its old price is not a valid starting point
    /// for a server replay; absent means no revision was applied.
    public let costRevisionCursor: Int64?
    /// The reading this ledger carried on from when it took over from another
    /// device. Sent only while taking over; absent from every older build.
    public let continuesSnapshotID: String?

    public enum SleepSource: String, Codable, Sendable, Equatable {
        case measured, assumed
    }

    public init(
        schemaVersion: Int = Self.currentSchemaVersion,
        snapshotID: String,
        storeInstanceID: String,
        ledgerRevision: Int64,
        energyRulesVersion: Int = RecoveryEnergyRules.default.schemaVersion,
        balance: Int,
        asOf: Date,
        workoutCursor: Int64,
        passiveAnchor: Date,
        sleepSource: SleepSource? = nil,
        timeZoneIdentifier: String? = nil,
        costRevisionCursor: Int64? = nil,
        continuesSnapshotID: String? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.snapshotID = snapshotID
        self.storeInstanceID = storeInstanceID
        self.ledgerRevision = ledgerRevision
        self.energyRulesVersion = energyRulesVersion
        self.balance = balance
        self.asOf = asOf
        self.workoutCursor = workoutCursor
        self.passiveAnchor = passiveAnchor
        self.sleepSource = sleepSource
        self.timeZoneIdentifier = timeZoneIdentifier
        self.costRevisionCursor = costRevisionCursor
        self.continuesSnapshotID = continuesSnapshotID
    }

    /// The optional fields a v3 phone adds. The upload route accepts exactly
    /// the required keys plus any of these, so older phones stay valid.
    public static let optionalKeys: Set<String> = ["sleepSource", "timeZoneIdentifier", "costRevisionCursor", "continuesSnapshotID"]

    @discardableResult
    public func validated() throws -> Self {
        guard schemaVersion == Self.currentSchemaVersion else {
            throw RecoveryEnergySnapshotValidationError.unsupportedSchemaVersion(schemaVersion)
        }
        guard RecoveryEnergyRules.supported(schemaVersion: energyRulesVersion) != nil else {
            throw RecoveryEnergySnapshotValidationError.unsupportedEnergyRulesVersion(energyRulesVersion)
        }
        guard let id = UUID(uuidString: snapshotID), id.uuidString.lowercased() == snapshotID else {
            throw RecoveryEnergySnapshotValidationError.invalidSnapshotID
        }
        if let continuesSnapshotID {
            guard let id = UUID(uuidString: continuesSnapshotID), id.uuidString.lowercased() == continuesSnapshotID else {
                throw RecoveryEnergySnapshotValidationError.invalidSnapshotID
            }
        }
        guard !storeInstanceID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              storeInstanceID.utf8.count <= 256 else {
            throw RecoveryEnergySnapshotValidationError.invalidStoreInstanceID
        }
        guard ledgerRevision >= 0 else {
            throw RecoveryEnergySnapshotValidationError.invalidLedgerRevision(ledgerRevision)
        }
        // Any supported balance: a ledger carries its debt across a switch.
        try validateSnapshot(balance: balance, asOf: asOf, cursor: workoutCursor,
                             anchor: passiveAnchor, range: RecoveryEnergyRules.supportedBalanceRange)
        if let costRevisionCursor, costRevisionCursor < 0 {
            throw RecoveryEnergySnapshotValidationError.invalidCursor(costRevisionCursor)
        }
        // Shape only: whether a zone resolves depends on the host's time zone
        // data, and a reading must never be refused for the server's sake.
        if let timeZoneIdentifier {
            guard (1...64).contains(timeZoneIdentifier.utf8.count),
                  timeZoneIdentifier.utf8.allSatisfy({ byte in
                      (48...57).contains(byte) || (65...90).contains(byte) || (97...122).contains(byte)
                          || byte == 47 || byte == 95 || byte == 43 || byte == 45
                  }) else {
                throw RecoveryEnergySnapshotValidationError.invalidTimeZone
            }
        }
        // A standard night is placed in local time, so it needs the zone.
        if sleepSource == .assumed, timeZoneIdentifier == nil {
            throw RecoveryEnergySnapshotValidationError.invalidSleepSource
        }
        return self
    }
}

public struct RecoveryEnergySnapshotReceiptPayload: Codable, Sendable, Equatable {
    public enum Disposition: String, Codable, Sendable { case stored, duplicate }
    public let snapshotID: String
    public let disposition: Disposition
    public let receivedAt: Date

    public init(snapshotID: String, disposition: Disposition, receivedAt: Date) {
        self.snapshotID = snapshotID
        self.disposition = disposition
        self.receivedAt = receivedAt
    }
}

/// A conservative estimate from a truthful snapshot and all known debits.
/// Omitting subsequent positive sleep recovery gives a lower bound; later
/// downward sleep revisions, ledger resets or still-missing debits do not.
public enum RecoveryEnergyRollForward {
    public struct Snapshot: Sendable, Equatable {
        public let balance: Int
        public let asOf: Date
        public let workoutCursor: Int64
        public let passiveAnchor: Date
        /// Set when the reading came from a ledger crediting standard nights
        /// (Sleep recovery off, rules v3). Those nights are as certain as
        /// passive ticks, so the roll-forward adds them; measured sleep is
        /// still never counted.
        public let assumedNightTimeZone: TimeZone?

        public init(balance: Int, asOf: Date, workoutCursor: Int64, passiveAnchor: Date,
                    assumedNightTimeZone: TimeZone? = nil) {
            self.balance = balance
            self.asOf = asOf
            self.workoutCursor = workoutCursor
            self.passiveAnchor = passiveAnchor
            self.assumedNightTimeZone = assumedNightTimeZone
        }
    }

    public struct Debit: Sendable, Equatable {
        public let sequence: Int64
        public let workoutID: String
        public let occurredAt: Date
        public let cost: Int

        public init(sequence: Int64, workoutID: String, occurredAt: Date, cost: Int) {
            self.sequence = sequence
            self.workoutID = workoutID
            self.occurredAt = occurredAt
            self.cost = cost
        }
    }

    /// The balance immediately before the target workout, never counting
    /// measured sleep.
    public static func balance(
        from snapshot: Snapshot,
        debits: [Debit],
        excludingWorkoutID: String,
        workoutStartedAt: Date,
        rules: RecoveryEnergyRules = .default
    ) throws -> Int {
        try projection(from: snapshot, debits: debits, excludingWorkoutID: excludingWorkoutID,
                       workoutStartedAt: workoutStartedAt, schedule: RecoveryEnergyRulesSchedule(base: rules)).balance
    }

    public static func balance(
        from snapshot: Snapshot,
        debits: [Debit],
        excludingWorkoutID: String,
        workoutStartedAt: Date,
        schedule: RecoveryEnergyRulesSchedule
    ) throws -> Int {
        try projection(from: snapshot, debits: debits, excludingWorkoutID: excludingWorkoutID,
                       workoutStartedAt: workoutStartedAt, schedule: schedule).balance
    }

    /// The roll-forward under the rules in force at each moment: passive ticks
    /// follow each era's interval and anchor, and every debit clamps to its
    /// own era's floor, so a snapshot taken before a switch projects across it.
    public static func projection(
        from snapshot: Snapshot,
        debits: [Debit],
        excludingWorkoutID: String,
        workoutStartedAt: Date,
        schedule: RecoveryEnergyRulesSchedule
    ) throws -> (balance: Int, passiveTicks: Int, assumedNights: Int) {
        try validateSnapshot(balance: snapshot.balance, asOf: snapshot.asOf,
                             cursor: snapshot.workoutCursor, anchor: snapshot.passiveAnchor,
                             range: schedule.balanceRange)
        guard workoutStartedAt.timeIntervalSince1970.isFinite else {
            throw RecoveryEnergySnapshotValidationError.invalidDate
        }
        // At equality a snapshot may contain the start tick, which a
        // pre-workout replay excludes. A balance cannot be unwound through clamps.
        guard snapshot.asOf < workoutStartedAt else {
            throw RecoveryEnergySnapshotValidationError.invalidTemporalOrdering
        }

        let shortestInterval = ([schedule.base] + RecoveryEnergyRules.allSupported).map(\.passiveInterval).min()!
        let completedAtStart = floor(workoutStartedAt.timeIntervalSince(snapshot.passiveAnchor) / shortestInterval)
        guard completedAtStart.isFinite, completedAtStart < Double(Int.max) else {
            throw RecoveryEnergySnapshotValidationError.invalidDate
        }
        var events = schedule.passiveEvents(anchor: snapshot.passiveAnchor, after: snapshot.asOf,
                                            through: workoutStartedAt)
            .filter { $0.effectiveAt < workoutStartedAt }
        let passiveTicks = events.count
        // The snapshot balance already holds every night up to `asOf`, so only
        // later ones are added. Same strict start boundary as passive ticks.
        // Nor is the reading's own local date ever added, even before its
        // 07:00: a phone that moved westward has already credited that date
        // in the zone it left (IDs name the date, so it never credits it
        // twice), and the server cannot tell. Leaving it out errs low, the
        // side a server estimate already errs on (measured sleep is never
        // counted); the phone's next reading or Energy check supplies it.
        let nights: [RecoveryEnergyEvent] = snapshot.assumedNightTimeZone.map { zone in
            let readingDate = RecoveryEnergyRulesSchedule.assumedNightID(localDateOf: snapshot.asOf, in: zone)
            return schedule.assumedNightEvents(timeZone: zone, after: snapshot.asOf, through: workoutStartedAt,
                                               sleepRecoveryEnabled: false)
                .filter { $0.effectiveAt < workoutStartedAt && $0.id > readingDate }
        } ?? []
        events += nights

        for debit in debits {
            guard debit.sequence > 0 else {
                throw RecoveryEnergyValidationError.invalidSequence(debit.sequence)
            }
            let formulaVersion = schedule.rules(at: debit.occurredAt).workoutFormulaVersion
            let source = RecoveryEnergyWorkoutDebit(
                workoutID: debit.workoutID, occurredAt: debit.occurredAt,
                title: "Workout", cost: debit.cost, formulaVersion: formulaVersion
            )
            try source.validated()
            guard debit.sequence > snapshot.workoutCursor,
                  debit.workoutID != excludingWorkoutID,
                  debit.occurredAt >= snapshot.passiveAnchor,
                  debit.occurredAt < workoutStartedAt else { continue }
            events.append(RecoveryEnergyWorkoutDebit(
                workoutID: debit.workoutID, occurredAt: max(snapshot.asOf, debit.occurredAt),
                title: source.title, cost: debit.cost, formulaVersion: formulaVersion
            ).event)
        }
        let balance = try RecoveryEnergyLedger.replay(events, schedule: schedule,
                                                      startingBalance: snapshot.balance).balance
        return (balance, passiveTicks, nights.count)
    }
}

private func validateSnapshot(
    balance: Int, asOf: Date, cursor: Int64, anchor: Date, range: ClosedRange<Int>
) throws {
    guard range.contains(balance) else {
        throw RecoveryEnergySnapshotValidationError.invalidBalance(balance)
    }
    guard cursor >= 0 else {
        throw RecoveryEnergySnapshotValidationError.invalidCursor(cursor)
    }
    guard asOf.timeIntervalSince1970.isFinite, anchor.timeIntervalSince1970.isFinite else {
        throw RecoveryEnergySnapshotValidationError.invalidDate
    }
    guard anchor <= asOf else {
        throw RecoveryEnergySnapshotValidationError.invalidTemporalOrdering
    }
}
