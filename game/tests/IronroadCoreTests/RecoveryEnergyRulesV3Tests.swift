import Foundation
import Testing
@testable import IronroadCore

/// Energy rules v3 (Ollie, 14 Oct 2026): v1 prices and passive rate again,
/// plus a standard night each morning while Sleep recovery is off.
@Suite("Recovery Energy rules v3")
struct RecoveryEnergyRulesV3Tests {
    private func utc(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0, _ min: Int = 0) -> Date {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }

    private let london = TimeZone(identifier: "Europe/London")!
    private let newYork = TimeZone(identifier: "America/New_York")!

    private func schedule(v3From: Date) -> RecoveryEnergyRulesSchedule {
        RecoveryEnergyRulesSchedule(epochs: [
            .init(schemaVersion: 2, effectiveFrom: utc(2026, 10, 10)),
            .init(schemaVersion: 3, effectiveFrom: v3From),
        ])
    }

    @Test func v3HoldsTheAgreedConstantsAndV1V2AreUntouched() throws {
        let v3 = RecoveryEnergyRules.v3
        #expect(v3.schemaVersion == 3 && v3.workoutFormulaVersion == 1)
        #expect(v3.passiveInterval == 3 * 3_600 && v3.passivePointsPerInterval == 1)
        #expect(v3.minimumBalance == -25 && v3.effortReferenceCost == nil)
        #expect(v3.minimumWorkoutCost == 8 && v3.maximumWorkoutCost == 35)
        #expect(v3.assumedNightPoints == 24)
        #expect(RecoveryEnergyRules.v1.assumedNightPoints == 0)
        #expect(RecoveryEnergyRules.v2.assumedNightPoints == 0)
        #expect(RecoveryEnergyRules.v2.passiveInterval == 6 * 3_600)
        // 24 is what 8 hours asleep with unknown awake time restores.
        #expect(RecoveryEnergyCalculator.sleepRestoration(
            asleepSeconds: 8 * 3_600, awakeSeconds: nil, rules: .v3) == 24)
        #expect(RecoveryEnergyRules.supported(schemaVersion: 3) == .v3)
        #expect(try schedule(v3From: utc(2026, 10, 14)).validated().latestRules == .v3)
    }

    @Test func passiveRecoverySwitchesFromSixToThreeHoursAtTheEpoch() {
        let epoch = utc(2026, 10, 14, 12)
        let events = schedule(v3From: epoch).passiveEvents(
            anchor: utc(2026, 10, 14, 0), after: utc(2026, 10, 14, 0), through: utc(2026, 10, 14, 24))
        let times = events.map { Int($0.effectiveAt.timeIntervalSince(utc(2026, 10, 14)) / 3_600) }
        // v2 ticks at 06 and 12 (the 12:00 tick belongs to the v2 era's end), v3 every 3 h after.
        #expect(times == [6, 15, 18, 21, 24])
        #expect(events.map { $0.id.prefix(11) } == ["passive:v2:", "passive:v3:", "passive:v3:", "passive:v3:", "passive:v3:"])
    }

    @Test func aV2LedgerReplaysIdenticallyUnderTheSchedule() throws {
        let v2Only = RecoveryEnergyRulesSchedule(epochs: [.init(schemaVersion: 2, effectiveFrom: utc(2026, 10, 10))])
        let withV3 = schedule(v3From: utc(2026, 10, 15))
        let events = [
            RecoveryEnergyWorkoutDebit(workoutID: "a", occurredAt: utc(2026, 10, 13, 17), title: "A",
                                       cost: 107, formulaVersion: 2).event,
        ]
        let a = try RecoveryEnergyLedger.replay(events, schedule: v2Only, startingBalance: 77)
        let b = try RecoveryEnergyLedger.replay(events, schedule: withV3, startingBalance: 77)
        #expect(a == b)
        #expect(a.balance == -25)
    }

    // MARK: Standard nights

    @Test func oneNightPerLocalDayAtSevenWithStableIDs() {
        let s = schedule(v3From: utc(2026, 10, 14))
        let nights = s.assumedNightEvents(
            timeZone: london, after: utc(2026, 10, 14, 8), through: utc(2026, 10, 17, 8),
            sleepRecoveryEnabled: false)
        #expect(nights.map(\.id) == ["sleep:assumed:2026-10-15", "sleep:assumed:2026-10-16", "sleep:assumed:2026-10-17"])
        #expect(nights.map(\.effectiveAt) == [utc(2026, 10, 15, 6), utc(2026, 10, 16, 6), utc(2026, 10, 17, 6)])
        #expect(nights.allSatisfy { $0.requestedDelta == 24 && $0.title == "Standard night" })
        #expect(nights.allSatisfy { $0.isAssumedNight && !$0.isDeepSleepBonus && $0.kind == .sleep })
        // Splitting the window at a watermark neither repeats nor skips a night.
        let first = s.assumedNightEvents(timeZone: london, after: utc(2026, 10, 14, 8),
                                         through: utc(2026, 10, 16, 6), sleepRecoveryEnabled: false)
        let second = s.assumedNightEvents(timeZone: london, after: utc(2026, 10, 16, 6),
                                          through: utc(2026, 10, 17, 8), sleepRecoveryEnabled: false)
        #expect(first + second == nights)
    }

    @Test func nothingWhileSleepRecoveryIsOn() {
        let s = schedule(v3From: utc(2026, 10, 14))
        #expect(s.assumedNightEvents(timeZone: london, after: utc(2026, 10, 14, 8),
                                     through: utc(2026, 10, 20), sleepRecoveryEnabled: true).isEmpty)
    }

    @Test func noStandardNightsBeforeV3() {
        let v3From = utc(2026, 10, 16, 12)
        let s = schedule(v3From: v3From)
        let nights = s.assumedNightEvents(timeZone: london, after: utc(2026, 10, 12),
                                          through: utc(2026, 10, 19, 12), sleepRecoveryEnabled: false)
        // The 16 Oct 07:00 night falls in the v2 era; 17, 18 and 19 Oct are v3.
        #expect(nights.map(\.id) == ["sleep:assumed:2026-10-17", "sleep:assumed:2026-10-18", "sleep:assumed:2026-10-19"])
        let v1v2 = RecoveryEnergyRulesSchedule(epochs: [.init(schemaVersion: 2, effectiveFrom: utc(2026, 10, 10))])
        #expect(v1v2.assumedNightEvents(timeZone: london, after: utc(2026, 10, 12),
                                        through: utc(2026, 10, 19, 12), sleepRecoveryEnabled: false).isEmpty)
    }

    @Test func daylightSavingChangeKeepsSevenLocalAndOneNightPerDate() {
        // Clocks go back at 02:00 BST on Sunday 25 October 2026.
        let s = schedule(v3From: utc(2026, 10, 1))
        let nights = s.assumedNightEvents(timeZone: london, after: utc(2026, 10, 23, 12),
                                          through: utc(2026, 10, 27, 12), sleepRecoveryEnabled: false)
        #expect(nights.map(\.id) == [
            "sleep:assumed:2026-10-24", "sleep:assumed:2026-10-25",
            "sleep:assumed:2026-10-26", "sleep:assumed:2026-10-27",
        ])
        // 07:00 BST is 06:00 UTC before the change and 07:00 UTC (GMT) from the 25th.
        #expect(nights.map(\.effectiveAt) == [
            utc(2026, 10, 24, 6), utc(2026, 10, 25, 7), utc(2026, 10, 26, 7), utc(2026, 10, 27, 7),
        ])
        #expect(Set(nights.map(\.id)).count == nights.count)
    }

    @Test func timeZoneChangeNeverProducesAContradictoryTwin() throws {
        let s = schedule(v3From: utc(2026, 10, 1))
        // Credited in London for 20 Oct (06:00 UTC), then the player flies to New York.
        let london20 = s.assumedNightEvents(timeZone: london, after: utc(2026, 10, 19, 12),
                                            through: utc(2026, 10, 20, 8), sleepRecoveryEnabled: false)
        #expect(london20.map(\.id) == ["sleep:assumed:2026-10-20"])
        // New York's 20 Oct 07:00 (11:00 UTC) is later than the watermark, so without the
        // existing-ID guard the same date would be credited a second time at a different instant.
        let unguarded = s.assumedNightEvents(timeZone: newYork, after: utc(2026, 10, 20, 8),
                                             through: utc(2026, 10, 21, 12), sleepRecoveryEnabled: false)
        #expect(unguarded.map(\.id) == ["sleep:assumed:2026-10-20", "sleep:assumed:2026-10-21"])
        let guarded = s.assumedNightEvents(timeZone: newYork, after: utc(2026, 10, 20, 8),
                                           through: utc(2026, 10, 21, 12), sleepRecoveryEnabled: false,
                                           existingIDs: Set(london20.map(\.id)))
        #expect(guarded.map(\.id) == ["sleep:assumed:2026-10-21"])
        #expect(guarded[0].effectiveAt == utc(2026, 10, 21, 11)) // 07:00 EDT
        // The combined ledger is accepted: no duplicate IDs, every event validates.
        let ledger = try RecoveryEnergyLedger.replay(london20 + guarded, schedule: s, startingBalance: 10)
        #expect(ledger.balance == 58)
    }

    @Test func assumedNightsAreSleepFactsThatCannotBePassedOffAsAMeasuredNight() throws {
        let s = schedule(v3From: utc(2026, 10, 1))
        let night = s.assumedNightEvents(timeZone: london, after: utc(2026, 10, 20),
                                         through: utc(2026, 10, 21), sleepRecoveryEnabled: false)[0]
        try night.validated(rules: .v3)
        let measured = RecoveryEnergyEvent(id: "sleep:2026-10-21", kind: .sleep, effectiveAt: night.effectiveAt,
                                           requestedDelta: 24, title: "Sleep", detail: nil,
                                           sleepDurationSeconds: 28_800)
        #expect(!measured.isAssumedNight)
        // Codable shape is unchanged: an older document round-trips and a stored night stays recognisable.
        let data = try JSONEncoder().encode(night)
        let decoded = try JSONDecoder().decode(RecoveryEnergyEvent.self, from: data)
        #expect(decoded == night && decoded.isAssumedNight)
    }

    // MARK: Cost revision

    private func pricedLedger(minutes: Int, v2Cost: Int)
        throws -> (events: [RecoveryEnergyEvent], schedule: RecoveryEnergyRulesSchedule, v1Cost: Int) {
        let start = utc(2026, 10, 13, 16, 20)
        let end = start.addingTimeInterval(Double(minutes) * 60)
        let v1Cost = RecoveryEnergyCalculator.workoutCost(startedAt: start, endedAt: end, rules: .v1)
        let s = schedule(v3From: utc(2026, 10, 14))
        let event = RecoveryEnergyWorkoutDebit(workoutID: "w1", startedAt: start, occurredAt: end,
                                               title: "Day 1: Upper", cost: v2Cost, formulaVersion: 2).event
        return ([event], s, v1Cost)
    }

    @Test func revisingThe13OctWorkoutGives57NotTheFloor() throws {
        let (events, s, v1Cost) = try pricedLedger(minutes: 61, v2Cost: 107)
        #expect(v1Cost == 20)
        #expect(try RecoveryEnergyLedger.replay(events, schedule: s, startingBalance: 77).balance == -25)
        let revised = try RecoveryEnergyLedger.revisingWorkoutCost(
            workoutID: "w1", to: v1Cost, formulaVersion: 1, in: events, schedule: s)
        #expect(try RecoveryEnergyLedger.replay(revised, schedule: s, startingBalance: 77).balance == 57)
        #expect(events[0].requestedDelta == -107) // the input is not mutated
    }

    @Test func revisingThe14OctWorkoutFrom122To19() throws {
        let (events, s, v1Cost) = try pricedLedger(minutes: 55, v2Cost: 122)
        #expect(v1Cost == 19)
        let revised = try RecoveryEnergyLedger.revisingWorkoutCost(
            workoutID: "w1", to: 19, formulaVersion: 1, in: events, schedule: s)
        #expect(revised[0].requestedDelta == -19)
        #expect(try RecoveryEnergyLedger.replay(revised, schedule: s, startingBalance: 59).balance == 40)
    }

    @Test func revisionIsIdempotentAndRefusesAnUnknownWorkout() throws {
        let (events, s, _) = try pricedLedger(minutes: 61, v2Cost: 107)
        let once = try RecoveryEnergyLedger.revisingWorkoutCost(
            workoutID: "w1", to: 20, formulaVersion: 1, in: events, schedule: s)
        let twice = try RecoveryEnergyLedger.revisingWorkoutCost(
            workoutID: "w1", to: 20, formulaVersion: 1, in: once, schedule: s)
        #expect(once == twice)
        #expect(throws: RecoveryEnergyValidationError.unknownWorkout("nope")) {
            try RecoveryEnergyLedger.revisingWorkoutCost(
                workoutID: "nope", to: 20, formulaVersion: 1, in: events, schedule: s)
        }
        // A v1-formula cost above the v1 range is refused rather than stored.
        #expect(throws: RecoveryEnergyValidationError.invalidWorkoutCost(101)) {
            try RecoveryEnergyLedger.revisingWorkoutCost(
                workoutID: "w1", to: 101, formulaVersion: 1, in: events, schedule: s)
        }
    }
}
