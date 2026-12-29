import Foundation
import Testing
@testable import IronroadCore

@Suite("Recovery Energy roll-forward")
struct RecoveryEnergyRollForwardTests {
    private let anchor = Date(timeIntervalSince1970: 1_789_881_000) // 20 September 06:10 BST
    private func at(_ hours: Double) -> Date { anchor.addingTimeInterval(hours * 3_600) }
    private func snapshot(_ balance: Int, _ hours: Double, cursor: Int64 = 0) -> RecoveryEnergyRollForward.Snapshot {
        .init(balance: balance, asOf: at(hours), workoutCursor: cursor, passiveAnchor: anchor)
    }
    private func debit(_ id: String, _ hours: Double, _ cost: Int, sequence: Int64 = 1) -> RecoveryEnergyRollForward.Debit {
        .init(sequence: sequence, workoutID: id, occurredAt: at(hours), cost: cost)
    }
    private func estimate(_ snapshot: RecoveryEnergyRollForward.Snapshot, start: Double,
                          debits: [RecoveryEnergyRollForward.Debit] = []) throws -> Int {
        try RecoveryEnergyRollForward.balance(from: snapshot, debits: debits,
                                               excludingWorkoutID: "target", workoutStartedAt: at(start))
    }

    @Test func startingBalanceDefaultMatchesExistingReplay() throws {
        // Existing ledger fixture shapes: saturation, empty, duplicate, tie, drain and sleep.
        let drain = workoutEvent(debit("drain", 1, 88))
        let sleep = sleepEvent("sleep:v1:1", at(2), 27)
        let tick = RecoveryEnergyCalculator.passiveEvents(activationAt: anchor, after: nil, through: at(3))
        let fixtures: [[RecoveryEnergyEvent]] = [[], [drain, sleep], [sleep, drain],
            [drain, drain], tick + [workoutEvent(debit("tie", 3, 100))],
            [workoutEvent(debit("cap", 1, 12)), sleep]]
        for events in fixtures {
            #expect(try RecoveryEnergyLedger.replay(events) == RecoveryEnergyLedger.replay(events, startingBalance: 100))
        }
        let rules = RecoveryEnergyRules(initialBalance: 37)
        #expect(try RecoveryEnergyLedger.replay([drain, sleep], rules: rules) ==
                RecoveryEnergyLedger.replay([drain, sleep], rules: rules, startingBalance: 37))
    }
    @Test func startingBalanceClampsPerEvent() throws {
        let events = [sleepEvent("sleep", at(1), 27), workoutEvent(debit("spend", 2, 22))]
        let replay = try RecoveryEnergyLedger.replay(events, startingBalance: 95)
        #expect(replay.balance == 78)
        #expect(replay.entries.map(\.balanceBefore) == [95, 100])
    }
    @Test(arguments: [-1, 101]) func startingBalanceRejectsOutOfRange(value: Int) {
        #expect(throws: RecoveryEnergySnapshotValidationError.self) {
            try RecoveryEnergyLedger.replay([], startingBalance: value)
        }
    }
    @Test func workedExampleOne() throws { #expect(try estimate(snapshot(41, 15.5), start: 25 + 1.0/3) == 44) }
    @Test func workedExampleTwo() throws { #expect(try estimate(snapshot(88, 16 + 1.0/12), start: 24 + 5.0/6) == 91) }
    @Test func workedExampleThree() throws { #expect(try estimate(snapshot(18, 14 + 5.0/6), start: 24 + 1.0/3) == 22) }
    @Test func workedExampleFour() throws {
        #expect(try estimate(snapshot(62, 5 + 5.0/6, cursor: 120), start: 13 + 1.0/3,
                             debits: [debit("A", 12, 22, sequence: 121)]) == 43)
    }
    @Test func ticksAreStrictlyBetweenAsOfAndStart() throws {
        #expect(try estimate(snapshot(41, 3), start: 9) == 42)
    }
    @Test func debitBeforeAnchorIsIgnored() throws {
        #expect(try estimate(snapshot(41, 1), start: 2, debits: [debit("old", -1, 35)]) == 41)
    }
    @Test func targetWorkoutIsExcluded() throws {
        #expect(try estimate(snapshot(41, 1), start: 2, debits: [debit("target", 1.5, 35)]) == 41)
    }
    @Test func debitAfterStartIsIgnored() throws {
        #expect(try estimate(snapshot(41, 1), start: 2,
                             debits: [debit("equal", 2, 35), debit("later", 3, 35, sequence: 2)]) == 41)
    }
    @Test func includedDebitIsNotCountedTwice() throws {
        #expect(try estimate(snapshot(41, 1, cursor: 2), start: 2,
                             debits: [debit("already", 1.5, 35, sequence: 1), debit("cursor", 1.5, 35, sequence: 2)]) == 41)
        let repeated = debit("repeat", 1.5, 8)
        #expect(try estimate(snapshot(41, 1), start: 2, debits: [repeated, repeated]) == 33)
    }
    @Test func lateDebitBeforeAsOfIsAppliedAtAsOf() throws {
        // Had this been placed before asOf, the tick already represented by the snapshot is double counted.
        #expect(try estimate(snapshot(62, 3), start: 6.5, debits: [debit("late", 2, 22)]) == 41)
    }
    @Test func passivePrecedesDebitAtSameTimeAndClamps() throws {
        #expect(try estimate(snapshot(100, 1), start: 4, debits: [debit("tie", 3, 22)]) == 78)
        #expect(try estimate(snapshot(0, 1), start: 4, debits: [debit("tie", 3, 22)]) == 0)
    }
    @Test func shuffledDebitsReplayDeterministically() throws {
        let debits = [debit("z", 1.5, 22, sequence: 2), debit("a", 3, 35)]
        #expect(try estimate(snapshot(50, 1), start: 4, debits: debits) == estimate(snapshot(50, 1), start: 4, debits: debits.reversed()))
    }
    @Test(arguments: [1.0, 2.0]) func rejectsSnapshotAtOrAfterStart(asOf: Double) {
        #expect(throws: RecoveryEnergySnapshotValidationError.self) { try estimate(snapshot(41, asOf), start: 1) }
    }
    @Test func rejectsInvalidSnapshotAndDebitInputs() {
        for invalid in [snapshot(-1, 1), snapshot(101, 1), snapshot(41, -1), snapshot(41, 1, cursor: -1)] {
            #expect(throws: RecoveryEnergySnapshotValidationError.self) { try estimate(invalid, start: 2) }
        }
        for invalid in [debit("", 1.5, 8), debit("bad", 1.5, -1), debit("bad", 1.5, 101), debit("bad", 1.5, 8, sequence: 0)] {
            #expect(throws: (any Error).self) { try estimate(snapshot(41, 1), start: 2, debits: [invalid]) }
        }
        #expect(throws: RecoveryEnergySnapshotValidationError.self) {
            try estimate(snapshot(41, 1), start: .infinity)
        }
    }
    @Test func estimateNeverExceedsFullReplay() throws {
        var random = SeededGenerator(seed: 0xe4_2026_1005)
        var strictLowerBounds = 0
        for iteration in 0..<2_000 {
            let asOfHours = Double(3 + random.next(45))
            let startHours = asOfHours + Double(1 + random.next(48))
            let asOf = at(asOfHours), start = at(startHours)
            var events = RecoveryEnergyCalculator.passiveEvents(activationAt: anchor, after: nil, through: start)
            // The snapshot is a truthful complete prefix, without revised sleep or omitted known debits.
            events.append(workoutEvent(debit("initial", 0, random.next(101))))
            var debits: [RecoveryEnergyRollForward.Debit] = []
            var cursor: Int64 = 0
            for index in 0..<20 {
                let hour = Double(index) * startHours / 20
                let debit = debit("w-\(iteration)-\(index)", hour, 8 + random.next(28), sequence: Int64(index + 1))
                debits.append(debit)
                events.append(workoutEvent(debit))
                if debit.occurredAt <= asOf { cursor = debit.sequence }
                if random.next(3) != 0 {
                    events.append(sleepEvent("sleep-\(index)", at(hour + 0.125), 1 + random.next(28)))
                }
            }
            // Include the target defensively, plus an event exactly at its start; neither is eligible.
            let target = debit("target", startHours - 0.25, 35, sequence: 100)
            debits.append(target)
            events.append(workoutEvent(target))
            events.append(sleepEvent("boundary", start, 28))
            let prefix = try RecoveryEnergyLedger.replay(events.filter { $0.effectiveAt <= asOf })
            let snapshot = RecoveryEnergyRollForward.Snapshot(balance: prefix.balance, asOf: asOf,
                                                               workoutCursor: cursor, passiveAnchor: anchor)
            let estimated = try RecoveryEnergyRollForward.balance(from: snapshot, debits: debits.reversed(),
                                                                  excludingWorkoutID: "target", workoutStartedAt: start)
            let truth = try RecoveryEnergyLedger.replayImmediatelyBeforeWorkout(
                startedAt: start, excludingWorkoutID: "target", events: events
            ).balance
            #expect(estimated <= truth, "seed case \(iteration): \(estimated) > \(truth)")
            if estimated < truth { strictLowerBounds += 1 }
        }
        #expect(strictLowerBounds > 500) // Sleep omission must be exercised, not only equal/no-op cases.
    }
    private func workoutEvent(_ debit: RecoveryEnergyRollForward.Debit) -> RecoveryEnergyEvent {
        RecoveryEnergyWorkoutDebit(workoutID: debit.workoutID, occurredAt: debit.occurredAt,
                                  title: "Workout", cost: debit.cost, formulaVersion: 1).event
    }
    private func sleepEvent(_ id: String, _ date: Date, _ delta: Int) -> RecoveryEnergyEvent {
        .init(id: id, kind: .sleep, effectiveAt: date, requestedDelta: delta,
              title: "Sleep", detail: nil, sleepDurationSeconds: 28_800)
    }
}

private struct SeededGenerator {
    var seed: UInt64
    mutating func next(_ upper: Int) -> Int {
        seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return Int((seed >> 32) % UInt64(upper))
    }
}
