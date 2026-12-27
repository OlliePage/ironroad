import Foundation
import IronroadCore
import Testing
@testable import IronroadAppOrchestration

/// One device carrying on another's Energy: who may, from where, and what is
/// already counted in the reading it starts from.
@Suite struct RecoveryEnergyCarryOverTests {
    private typealias Carry = RecoveryEnergyCarryOver
    private typealias Source = RecoveryEnergySnapshotUploadPayload.SleepSource
    private static let hour: TimeInterval = 3_600
    /// 20 November 2026, 18:00 in London.
    private static let asOf = Date(timeIntervalSince1970: 1_795_197_600)
    private static let schedule = RecoveryEnergyRulesSchedule(epochs: [
        .init(schemaVersion: 2, effectiveFrom: Date(timeIntervalSince1970: 1_791_720_000)),
        .init(schemaVersion: 3, effectiveFrom: Date(timeIntervalSince1970: 1_791_975_600)),
    ])

    private func reading(_ source: Source? = .measured, asOf: Date = Self.asOf) -> RecoveryEnergyReadingPayload.Reading {
        .init(snapshotID: "s", storeInstanceID: "iphone", energyRulesVersion: 3, balance: 40, asOf: asOf, workoutCursor: 5,
              passiveAnchor: asOf.addingTimeInterval(-24 * Self.hour), sleepSource: source,
              timeZoneIdentifier: "Europe/London", costRevisionCursor: 2, receivedAt: asOf)
    }

    private func role(_ keeper: Source?, sleepOn: Bool, night: Bool, silentFor hours: Double, own: String = "ipad") -> Carry.Role {
        Carry.role(ownStoreInstanceID: own,
                   reading: .init(keeper: .init(storeInstanceID: "iphone", sleepSource: keeper, heardFromAt: Self.asOf), reading: reading(keeper)),
                   sleepRecoveryEnabled: sleepOn, hasFreshNight: night, now: Self.asOf.addingTimeInterval(hours * Self.hour))
    }

    private func night(_ from: Double, _ to: Double, _ id: String = "n") -> SleepRecoverySample {
        .init(id: id, start: Self.asOf.addingTimeInterval(from * Self.hour), end: Self.asOf.addingTimeInterval(to * Self.hour),
              value: .asleep, stage: .core, sourceKey: "watch", isUserEntered: false, hasSleepStage: true, isAppleWatchSource: true)
    }

    @Test func onlyAnotherDevicesEnergyIsFollowed() {
        #expect(role(.measured, sleepOn: true, night: true, silentFor: 0, own: "iphone") == .keeps)
        #expect(Carry.role(ownStoreInstanceID: "ipad", reading: .init(keeper: nil, reading: nil), sleepRecoveryEnabled: false,
                           hasFreshNight: false, now: Self.asOf) == .keeps)
    }

    @Test func aDeviceThatKnowsAsMuchTakesOverAfterEightHours() {
        #expect(role(.assumed, sleepOn: false, night: false, silentFor: 7.9) == .follows)
        #expect(role(.assumed, sleepOn: false, night: false, silentFor: 8.1) == .claims)
        // The switch is on, but Health holds no night: it knows no more than one with it off.
        #expect(role(.assumed, sleepOn: true, night: false, silentFor: 7.9) == .follows)
        #expect(role(.assumed, sleepOn: true, night: false, silentFor: 8.1) == .claims)
    }

    @Test func aDeviceWithLastNightsSleepTakesOverAtOnceAndOneWithoutItWaitsEightHours() {
        #expect(role(.assumed, sleepOn: true, night: true, silentFor: 0) == .claims)
        #expect(role(.measured, sleepOn: true, night: true, silentFor: 0) == .claims)
        #expect(role(.measured, sleepOn: false, night: false, silentFor: 7.9) == .follows)
        #expect(role(.measured, sleepOn: false, night: false, silentFor: 8.1) == .claims)
        #expect(role(.measured, sleepOn: true, night: false, silentFor: 7.9) == .follows)
    }

    @Test func aNightCountsAnHourAfterWakingAndOnlyIfTheKeeperLacksIt() {
        let after = { (hours: Double) in Self.asOf.addingTimeInterval(hours * Self.hour) }
        func counts(_ samples: [SleepRecoverySample], _ source: Source = .measured, knownThrough: Double = 0, now: Double) -> Bool {
            Carry.freshNight(samples: samples, reading: reading(source), sleepKnownThrough: after(knownThrough), now: after(now)) != nil
        }
        let samples = [night(5, 13)]
        #expect(!counts(samples, now: 13.5))
        #expect(counts(samples, now: 14.1))
        #expect(!counts(samples, knownThrough: 13.2, now: 14.1))
        #expect(counts(samples, .assumed, knownThrough: 13.2, now: 14.1))
        #expect(!counts([], .assumed, now: 14.1))
    }

    @Test func aSleepStillGoingOnAtTheReadingCountsWholeAndAFinishedOneNotAtAll() {
        let samples = [night(-9, -3, "finished"), night(-1, 0.2, "going"), night(0.3, 6, "on")]
        let start = RecoveryEnergyCarriedStart(reading(), standing: .keeping, countsMeasuredSleep: true)
        let kept = Carry.samplesNotInStart(Dictionary(uniqueKeysWithValues: samples.map { ($0.id, $0) }), start: start)
        #expect(Set(kept.keys) == ["going", "on"])
    }

    @Test func aWorkoutTheReadingHoldsIsNeverChargedAgain() throws {
        func debit(_ sequence: Int64, endedAt hours: Double) -> RecoveryEnergyWorkoutDebitPayload {
            let end = Self.asOf.addingTimeInterval(hours * Self.hour)
            return .init(sequence: sequence, workoutID: "w", startedAt: end.addingTimeInterval(-Self.hour), occurredAt: end,
                         title: "Push", cost: 20, formulaVersion: 1)
        }
        let start = RecoveryEnergyCarriedStart(reading(), standing: .keeping, countsMeasuredSleep: true)
        #expect(Carry.event(for: debit(5, endedAt: 1), start: start) == nil)
        #expect(Carry.event(for: debit(6, endedAt: -25), start: start) == nil)
        // It reached the server late, so the reading knew nothing of it.
        #expect(Carry.event(for: debit(6, endedAt: -2), start: start)?.effectiveAt == Self.asOf)
        #expect(Carry.event(for: debit(6, endedAt: 2), start: start)?.effectiveAt == Self.asOf.addingTimeInterval(2 * Self.hour))
    }

    @Test func aStandardMorningIsNotCreditedAgainInAnotherTimeZone() throws {
        let morning = Date(timeIntervalSince1970: 1_795_251_600) // 21 November, 09:00 in London
        let start = RecoveryEnergyCarriedStart(reading(.assumed, asOf: morning), standing: .keeping, countsMeasuredSleep: true)
        let newYork = try #require(TimeZone(identifier: "America/New_York")), london = try #require(TimeZone(identifier: "Europe/London"))
        let from = try #require(Carry.standardNightsFrom(start: start, schedule: Self.schedule, timeZone: newYork))
        #expect(from == Date(timeIntervalSince1970: 1_795_262_400)) // 07:00 in New York that day, already credited
        #expect(Carry.standardNightsFrom(start: start, schedule: Self.schedule, timeZone: london) == nil)
        // A measuring device's morning reading may already hold that morning's sleep.
        #expect(Carry.standardNightsFrom(start: .init(reading(asOf: morning), standing: .keeping, countsMeasuredSleep: true), schedule: Self.schedule,
                                         timeZone: london) == morning.addingTimeInterval(3 * Self.hour))
        // The player may fly later: the start remembers which mornings it holds.
        func held(_ source: Source, at hours: Double) -> Set<String> {
            let asOf = morning.addingTimeInterval(hours * Self.hour)
            return Carry.nightIDs(in: .init(reading(source, asOf: asOf), standing: .keeping, countsMeasuredSleep: false), schedule: Self.schedule)
        }
        let saturday = RecoveryEnergyRulesSchedule.assumedNightID(localDateOf: morning, in: london)
        #expect(held(.assumed, at: 0).contains(saturday) && held(.measured, at: 0).contains(saturday))
        // At 06:00 nobody has credited the morning; at 04:30 a measured sleep may have ended.
        #expect(!held(.assumed, at: -3).contains(saturday))
        #expect(held(.measured, at: -4.5).contains(saturday) && !held(.measured, at: -5.5).contains(saturday))
    }
}
