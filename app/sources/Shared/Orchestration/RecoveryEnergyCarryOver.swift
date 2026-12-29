import IronroadCore
import Foundation

/// Where this device's Energy starts when the account already had some: the
/// reading another device (or an earlier install) last gave the server.
///
/// Absent in every ledger that began on its own, whose saved file, uploads and
/// answers are unchanged by its existence.
public struct RecoveryEnergyCarriedStart: Codable, Sendable, Equatable {
    public enum Standing: String, Codable, Sendable {
        /// Another device keeps this player's Energy; this one shows it.
        case following
        /// This device may take over and has not yet been told that it has.
        case claiming
        /// This device keeps it.
        case keeping
    }

    public var standing: Standing
    /// The newest reading that agreed with this ledger. "As of" shows its
    /// time, and a claim names it as the reading being carried on.
    public var confirmedAt: Date
    public var confirmedSnapshotID: String
    /// Whether real nights count here. False on a device whose Sleep recovery
    /// is on but whose Health has shown it no night since the start: until one
    /// comes, standard nights count, so Energy never drains for want of data.
    public var countsMeasuredSleep: Bool
    /// The workouts added since a reading last agreed, by the order the server
    /// heard of them. One it heard of after a reading is not in that reading,
    /// however early the workout was.
    public var workoutsSince: [String: Int64] = [:]
    public let snapshotID: String
    public let balance: Int
    public let asOf: Date
    public let workoutCursor: Int64
    public let costRevisionCursor: Int64
    public let passiveAnchor: Date
    public let sleepSource: RecoveryEnergySnapshotUploadPayload.SleepSource?
    public let timeZoneIdentifier: String?

    public init(_ reading: RecoveryEnergyReadingPayload.Reading, standing: Standing,
                countsMeasuredSleep: Bool) {
        self.standing = standing
        self.countsMeasuredSleep = countsMeasuredSleep
        confirmedAt = reading.asOf
        confirmedSnapshotID = reading.snapshotID
        snapshotID = reading.snapshotID
        balance = reading.balance
        asOf = reading.asOf
        workoutCursor = reading.workoutCursor
        costRevisionCursor = reading.costRevisionCursor ?? 0
        passiveAnchor = reading.passiveAnchor
        sleepSource = reading.sleepSource
        timeZoneIdentifier = reading.timeZoneIdentifier
    }

    public var timeZone: TimeZone? { timeZoneIdentifier.flatMap(TimeZone.init(identifier:)) }
}

/// The rules for carrying Energy from one device to another. Pure, so the
/// Swift package can test them without a phone.
public enum RecoveryEnergyCarryOver {
    public enum Role: Sendable, Equatable { case keeps, follows, claims }

    /// `hasFreshNight` is a real night in this device's Health, not merely the
    /// Sleep recovery switch being on.
    public static func role(
        ownStoreInstanceID: String,
        reading: RecoveryEnergyReadingPayload,
        sleepRecoveryEnabled: Bool,
        hasFreshNight: Bool,
        now: Date
    ) -> Role {
        guard let keeper = reading.keeper, keeper.storeInstanceID != ownStoreInstanceID else { return .keeps }
        let claimant: RecoveryEnergySnapshotUploadPayload.SleepSource =
            sleepRecoveryEnabled && hasFreshNight ? .measured : .assumed
        return RecoveryEnergyKeeping.mayTakeOver(
            claimant: claimant, keeper: keeper.sleepSource,
            keeperSilentFor: now.timeIntervalSince(keeper.heardFromAt)) ? .claims : .follows
    }

    /// Long enough after waking for the keeper to have reported the night
    /// itself, and for iCloud to have brought all of it to this device.
    public static let nightSettles: TimeInterval = 60 * 60
    /// How far before the reading a night in progress may have begun.
    public static let healthReadsBefore: TimeInterval = 24 * 60 * 60
    /// A reading this close before 07:00 was probably taken after waking, so
    /// that morning's sleep may already be in it.
    static let mayAlreadyHaveWoken: TimeInterval = 3 * 60 * 60

    /// When the night worth taking over for ended, if this device holds one.
    /// Against a keeper that measures sleep it must be one the keeper has not
    /// counted: one that ended after `sleepKnownThrough`. Against one that does
    /// not, any night from the last day will do.
    public static func freshNight(
        samples: [SleepRecoverySample], reading: RecoveryEnergyReadingPayload.Reading,
        sleepKnownThrough: Date, now: Date
    ) -> Date? {
        let newest = SleepRecoveryReconciler.nights(from: samples).map(\.end)
            .filter { $0 <= now.addingTimeInterval(-nightSettles) }.max()
        guard let newest,
              now.timeIntervalSince(newest) <= RecoveryEnergyRefreshOrchestration.sleepEvidenceMaximumAge
        else { return nil }
        return reading.sleepSource == .measured && newest <= sleepKnownThrough ? nil : newest
    }

    /// Measured nights ending at or before this are already in the start.
    public static func measuredSleepFloor(
        start: RecoveryEnergyCarriedStart, schedule: RecoveryEnergyRulesSchedule
    ) -> Date {
        guard start.sleepSource == .assumed, let zone = start.timeZone else { return start.asOf }
        let credited = schedule.assumedNightEvents(
            timeZone: zone, after: start.asOf.addingTimeInterval(-48 * 3_600), through: start.asOf,
            sleepRecoveryEnabled: false).last
        return credited.map { $0.effectiveAt.addingTimeInterval(RecoveryEnergyRefreshOrchestration.sameNightWindow) }
            ?? start.asOf
    }

    /// Where standard nights begin on a device that keeps the Energy itself.
    public static func standardNightsFrom(
        start: RecoveryEnergyCarriedStart, schedule: RecoveryEnergyRulesSchedule, timeZone: TimeZone
    ) -> Date? {
        if start.sleepSource != .assumed { return start.asOf.addingTimeInterval(mayAlreadyHaveWoken) }
        guard let zone = start.timeZone, zone.identifier != timeZone.identifier else { return nil }
        // The reading's own date may already be credited, and this device's
        // 07:00 on that date may still be to come.
        let own = RecoveryEnergyRulesSchedule.assumedNightID(localDateOf: start.asOf, in: zone)
        return schedule.assumedNightEvents(
            timeZone: timeZone, after: start.asOf, through: start.asOf.addingTimeInterval(48 * 3_600),
            sleepRecoveryEnabled: false).last { $0.id <= own }?.effectiveAt
    }

    /// The mornings the start already holds. After a flight west the same date
    /// comes to 07:00 a second time, and is not owed a second night.
    public static func nightIDs(in start: RecoveryEnergyCarriedStart,
                                schedule: RecoveryEnergyRulesSchedule) -> Set<String> {
        guard let zone = start.timeZone else { return [] }
        return Set(schedule.assumedNightEvents(
            timeZone: zone, after: start.asOf.addingTimeInterval(-48 * 3_600),
            through: start.sleepSource == .assumed ? start.asOf : start.asOf.addingTimeInterval(mayAlreadyHaveWoken),
            sleepRecoveryEnabled: false).map(\.id))
    }

    /// The samples whose sleep the start cannot already contain. A sleep that
    /// had ended when a measuring device took the reading is in it; one still
    /// going on is not, so it counts whole.
    public static func samplesNotInStart(
        _ samples: [String: SleepRecoverySample], start: RecoveryEnergyCarriedStart
    ) -> [String: SleepRecoverySample] {
        guard start.sleepSource != .assumed else { return samples }
        let kept = sleeps(in: samples.values).filter { $0.contains { $0.end > start.asOf } }
        return Dictionary(uniqueKeysWithValues: kept.joined().map { ($0.id, $0) })
    }

    /// Each sleep on its own, as one source recorded it: samples with no more
    /// than `gapBetweenSleeps` between them.
    public static func sleeps(in samples: some Sequence<SleepRecoverySample>,
                              gapBetweenSleeps: TimeInterval = 30 * 60) -> [[SleepRecoverySample]] {
        var sleeps: [[SleepRecoverySample]] = []
        for source in Dictionary(grouping: samples, by: \.sourceKey).values {
            var end: Date?
            for sample in source.sorted(by: { ($0.start, $0.id) < ($1.start, $1.id) }) {
                if let last = end, sample.start.timeIntervalSince(last) <= gapBetweenSleeps {
                    sleeps[sleeps.count - 1].append(sample)
                    end = max(last, sample.end)
                } else {
                    sleeps.append([sample])
                    end = sample.end
                }
            }
        }
        return sleeps
    }

    /// The Energy a workout costs a ledger that began at `start`, or nil when
    /// the start already holds it. The same placement as the server's own
    /// roll-forward, so both give the same balance.
    public static func event(
        for debit: RecoveryEnergyWorkoutDebitPayload, start: RecoveryEnergyCarriedStart
    ) -> RecoveryEnergyEvent? {
        guard debit.sequence > start.workoutCursor, debit.occurredAt >= start.passiveAnchor else { return nil }
        return debit.event.movedNoEarlierThan(start.asOf)
    }
}

extension RecoveryEnergyEvent {
    /// The same fact, placed inside a ledger that began at `start`.
    public func movedNoEarlierThan(_ start: Date) -> Self {
        guard effectiveAt < start else { return self }
        return Self(id: id, kind: kind, effectiveAt: start, requestedDelta: requestedDelta, title: title,
                    detail: detail, sleepDurationSeconds: sleepDurationSeconds)
    }
}

/// A row the Energy page keeps from before the present start. Display only:
/// nothing is ever computed from it.
public struct RecoveryEnergyPastRow: Codable, Sendable, Equatable, Identifiable {
    public enum Kind: String, Codable, Sendable { case change, carriedOver, updated }
    public let id: String
    public let kind: Kind
    public let at: Date
    /// Nil for the row that says where Energy was carried over from.
    public let balanceBefore: Int?
    public let balanceAfter: Int
    public let entry: RecoveryEnergyLedgerEntry?
}
