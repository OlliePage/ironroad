import Foundation
import Testing
@testable import IronroadCore

/// Rules v3's server side in Core: the snapshot fields a v3 phone adds, the
/// roll-forward crediting standard nights, and the cost revision feed.
@Suite("Recovery Energy v3 snapshots and cost revisions")
struct RecoveryEnergyV3SnapshotTests {
    private func utc(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0, _ min: Int = 0) -> Date {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }

    private let v3From = Date(timeIntervalSince1970: 1_792_000_000) // 14 Oct 2026 17:46:40 UTC
    private var schedule: RecoveryEnergyRulesSchedule {
        RecoveryEnergyRulesSchedule(epochs: [.init(schemaVersion: 3, effectiveFrom: v3From)])
    }

    private func payload(sleepSource: RecoveryEnergySnapshotUploadPayload.SleepSource? = nil,
                         zone: String? = nil, revisionCursor: Int64? = nil) -> RecoveryEnergySnapshotUploadPayload {
        .init(snapshotID: "6d70a9e5-3f73-4d55-bb55-8f904873c36c", storeInstanceID: "phone", ledgerRevision: 1,
              energyRulesVersion: 3, balance: 40, asOf: utc(2026, 10, 16, 12), workoutCursor: 0,
              passiveAnchor: utc(2026, 10, 16), sleepSource: sleepSource, timeZoneIdentifier: zone,
              costRevisionCursor: revisionCursor)
    }

    @Test func anOlderPhoneBodyStillDecodesAndOmittedFieldsStayAbsent() throws {
        let old = Data("""
            {"schemaVersion":1,"snapshotID":"6d70a9e5-3f73-4d55-bb55-8f904873c36c","storeInstanceID":"phone",
             "ledgerRevision":1,"energyRulesVersion":2,"balance":-23,"asOf":"2026-10-14T08:49:51Z",
             "workoutCursor":12,"passiveAnchor":"2026-10-11T17:12:24Z"}
            """.utf8)
        let decoded = try APIJSONCoding.decode(RecoveryEnergySnapshotUploadPayload.self, from: old)
        #expect(decoded.sleepSource == nil && decoded.timeZoneIdentifier == nil && decoded.costRevisionCursor == nil)
        #expect((try? decoded.validated()) != nil)
        // A phone that sets none of them sends the same nine keys as before.
        let encoded = try JSONSerialization.jsonObject(with: APIJSONCoding.encode(payload())) as? [String: Any]
        #expect(encoded?.keys.contains("sleepSource") == false)
        #expect(encoded?.count == 9)
    }

    @Test func v3FieldsValidate() {
        #expect((try? payload(sleepSource: .assumed, zone: "Europe/London", revisionCursor: 2).validated()) != nil)
        #expect((try? payload(sleepSource: .measured).validated()) != nil)
        #expect((try? payload(zone: "America/Argentina/Buenos_Aires").validated()) != nil)
        #expect(throws: RecoveryEnergySnapshotValidationError.invalidSleepSource) {
            try payload(sleepSource: .assumed).validated()
        }
        for zone in ["", "Europe London", String(repeating: "A", count: 65), "Europe/Lönd"] {
            #expect(throws: RecoveryEnergySnapshotValidationError.invalidTimeZone) { try payload(zone: zone).validated() }
        }
        #expect(throws: RecoveryEnergySnapshotValidationError.invalidCursor(-1)) {
            try payload(revisionCursor: -1).validated()
        }
    }

    /// A reading from a ledger crediting standard nights rolls forward with
    /// the nights it has not yet counted, at local 07:00, before the start only.
    @Test func anAssumedSleepReadingAddsTheStandardNightsAfterIt() throws {
        let london = TimeZone(identifier: "Europe/London")!
        // 16 Oct 12:00 UTC reading; workout 18 Oct 06:00 UTC (07:00 BST): the
        // 17 Oct night counts, the 18 Oct night is exactly at the start and does not.
        let start = utc(2026, 10, 18, 6)
        let measured = RecoveryEnergyRollForward.Snapshot(balance: 40, asOf: utc(2026, 10, 16, 12),
            workoutCursor: 0, passiveAnchor: utc(2026, 10, 16))
        let assumed = RecoveryEnergyRollForward.Snapshot(balance: 40, asOf: utc(2026, 10, 16, 12),
            workoutCursor: 0, passiveAnchor: utc(2026, 10, 16), assumedNightTimeZone: london)
        let without = try RecoveryEnergyRollForward.projection(from: measured, debits: [], excludingWorkoutID: "w",
                                                               workoutStartedAt: start, schedule: schedule)
        let with = try RecoveryEnergyRollForward.projection(from: assumed, debits: [], excludingWorkoutID: "w",
                                                            workoutStartedAt: start, schedule: schedule)
        #expect(without.assumedNights == 0)
        #expect(with.assumedNights == 1)
        #expect(with.passiveTicks == without.passiveTicks)
        // 40 + 13 passive points (3-hourly from midnight, after the reading) + 24.
        #expect(without.balance == 40 + without.passiveTicks)
        #expect(with.balance == min(100, without.balance + 24))
    }

    /// The phone credited 17 Oct at 07:00 in London, then flew to New York.
    /// Its first reading there is 05:00 on the 17th local time, before New
    /// York's 07:00, but the phone will never credit the 17th twice (the ID
    /// names the date), so the server must not either. The same rule leaves a
    /// small-hours reading at home without that morning's night: an estimate
    /// that errs low, which the phone's next reading or Energy check repairs.
    @Test func aReadingsOwnLocalDateIsNeverCreditedAfterIt() throws {
        let newYork = TimeZone(identifier: "America/New_York")!
        let london = TimeZone(identifier: "Europe/London")!
        func nights(_ zone: TimeZone, asOf: Date, start: Date) throws -> Int {
            try RecoveryEnergyRollForward.projection(
                from: .init(balance: 40, asOf: asOf, workoutCursor: 0, passiveAnchor: utc(2026, 10, 16),
                            assumedNightTimeZone: zone),
                debits: [], excludingWorkoutID: "w", workoutStartedAt: start, schedule: schedule).assumedNights
        }
        // Westward: 17 Oct 09:00 UTC is 05:00 in New York; the workout is 10:00 there.
        #expect(try nights(newYork, asOf: utc(2026, 10, 17, 9), start: utc(2026, 10, 17, 14)) == 0)
        // The next New York morning is a new date and counts.
        #expect(try nights(newYork, asOf: utc(2026, 10, 17, 9), start: utc(2026, 10, 18, 14)) == 1)
        // At home, a reading at 03:00 leaves that morning to the phone.
        #expect(try nights(london, asOf: utc(2026, 10, 17, 2), start: utc(2026, 10, 17, 9)) == 0)
        // A reading late the evening before still adds the night.
        #expect(try nights(london, asOf: utc(2026, 10, 16, 21), start: utc(2026, 10, 17, 9)) == 1)
    }

    @Test func nightsBeforeTheV3EpochAreNeverCredited() throws {
        let zone = TimeZone(identifier: "Europe/London")!
        let snapshot = RecoveryEnergyRollForward.Snapshot(balance: 10, asOf: utc(2026, 10, 12, 12),
            workoutCursor: 0, passiveAnchor: utc(2026, 10, 12), assumedNightTimeZone: zone)
        let projection = try RecoveryEnergyRollForward.projection(from: snapshot, debits: [], excludingWorkoutID: "w",
            workoutStartedAt: utc(2026, 10, 14, 12), schedule: RecoveryEnergyRulesSchedule(epochs: [
                .init(schemaVersion: 2, effectiveFrom: utc(2026, 10, 11))]))
        #expect(projection.assumedNights == 0)
    }

    @Test func revisionPagesKeepTheCursorContract() throws {
        let one = RecoveryEnergyWorkoutCostRevisionPayload(sequence: 1, workoutID: "a", cost: 20, formulaVersion: 1)
        let two = RecoveryEnergyWorkoutCostRevisionPayload(sequence: 2, workoutID: "b", cost: 19, formulaVersion: 1)
        #expect((try? RecoveryEnergyWorkoutCostRevisionPagePayload(revisions: [one, two], nextCursor: 2, hasMore: false)
            .validated(after: 0)) != nil)
        #expect((try? RecoveryEnergyWorkoutCostRevisionPagePayload(revisions: [], nextCursor: 2, hasMore: false)
            .validated(after: 2)) != nil)
        let invalid: [(RecoveryEnergyWorkoutCostRevisionPagePayload, Int64)] = [
            (.init(revisions: [two, one], nextCursor: 1, hasMore: false), 0),
            (.init(revisions: [one], nextCursor: 1, hasMore: false), 1),
            (.init(revisions: [one], nextCursor: 2, hasMore: false), 0),
            (.init(revisions: [], nextCursor: 0, hasMore: true), 0),
            (.init(revisions: [], nextCursor: 1, hasMore: false), 0),
            (.init(revisions: [.init(sequence: 1, workoutID: "a", cost: 101, formulaVersion: 1)], nextCursor: 1, hasMore: false), 0),
            (.init(revisions: [.init(sequence: 1, workoutID: "a", cost: 20, formulaVersion: 9)], nextCursor: 1, hasMore: false), 0)
        ]
        for (page, after) in invalid {
            #expect(throws: RecoveryEnergyValidationError.self) { try page.validated(after: after) }
        }
    }
}
