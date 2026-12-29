import Foundation
import Testing
@testable import IronroadCore

/// Energy rules v2 (TestFlight 8 Oct 2026, decisions of 10 Oct 2026): workout
/// cost follows effort relative to the player's own recent sessions, the
/// balance may fall to -25, and passive recovery slows to one point per six
/// hours. v1 stays frozen and every v1 ledger replays exactly as before.
@Suite("Recovery Energy rules v2")
struct RecoveryEnergyRulesV2Tests {
    private let origin = Date(timeIntervalSince1970: 1_791_590_400) // 10 October 2026 01:00 BST
    private func at(_ hours: Double) -> Date { origin.addingTimeInterval(hours * 3_600) }
    private let reference = [50_000.0, 50_000.0, 50_000.0]

    private func cost(_ effort: Double?, references: [Double]? = nil, minutes: Double = 54) -> Int {
        RecoveryEnergyCalculator.workoutCost(
            effortXP: effort, referenceEfforts: references ?? reference,
            startedAt: at(0), endedAt: at(minutes / 60), rules: .v2
        ).cost
    }

    private func workout(_ id: String, _ hours: Double, _ cost: Int) -> RecoveryEnergyEvent {
        RecoveryEnergyWorkoutDebit(workoutID: id, occurredAt: at(hours), title: id, cost: cost,
                                   formulaVersion: 2).event
    }

    private func sleep(_ id: String, _ hours: Double, _ points: Int) -> RecoveryEnergyEvent {
        RecoveryEnergyEvent(id: id, kind: .sleep, effectiveAt: at(hours), requestedDelta: points,
                            title: "Sleep", detail: nil, sleepDurationSeconds: 28_800)
    }

    private var v2Only: RecoveryEnergyRulesSchedule {
        RecoveryEnergyRulesSchedule(epochs: [.init(schemaVersion: 2, effectiveFrom: at(-1_000))])
    }

    // MARK: Rules

    /// 11 Oct 2026: the Linux x86-64 release build returned from `validated()`
    /// with Swift's error register still holding a scratch pointer whenever the
    /// schedule had an epoch. Callers saw a phantom thrown error, and the server
    /// crashed on its first boot with rules v2. Only an optimised x86-64 build
    /// shows it (`swift test -c release -Xswiftc -enable-testing` on linux/amd64).
    @Test func validatingAScheduleWithEpochsReturnsItUnchanged() throws {
        let one = RecoveryEnergyRulesSchedule(epochs: [.init(schemaVersion: 2, effectiveFrom: at(-1))])
        #expect(try one.validated() == one)
        #expect(try one.validated().latestRules.schemaVersion == 2)
        let two = RecoveryEnergyRulesSchedule(epochs: [.init(schemaVersion: 2, effectiveFrom: at(-2)),
                                                       .init(schemaVersion: 1, effectiveFrom: at(-1))])
        #expect(try two.validated() == two)
    }

    @Test func v1IsFrozenAndV2HoldsTheAgreedConstants() {
        #expect(RecoveryEnergyRules.v1.minimumBalance == 0)
        #expect(RecoveryEnergyRules.v1.passiveInterval == 3 * 3_600)
        #expect(RecoveryEnergyRules.v1.maximumWorkoutCost == 35)
        let v2 = RecoveryEnergyRules.v2
        #expect(v2.schemaVersion == 2 && v2.workoutFormulaVersion == 2)
        #expect(v2.minimumBalance == -25 && v2.maximumBalance == 100)
        #expect(v2.passiveInterval == 6 * 3_600)
        #expect(v2.minimumWorkoutCost == 2 && v2.maximumWorkoutCost == 150)
        #expect(v2.effortReferenceCost == 110)
        #expect(v2.effortReferenceSessionCount == 10)
        #expect(v2.effortReferenceWindow == 42 * 86_400)
        #expect(v2.effortReferenceMinimumSessions == 3)
        // Sleep is unchanged (Ollie, 10 Oct 2026).
        #expect(v2.sleepDurationMaximumPoints == RecoveryEnergyRules.v1.sleepDurationMaximumPoints)
        #expect(v2.sleepContinuityMaximumPoints == RecoveryEnergyRules.v1.sleepContinuityMaximumPoints)
        #expect(RecoveryEnergyRules.supported(schemaVersion: 1) == .v1)
        #expect(RecoveryEnergyRules.supported(schemaVersion: 2) == .v2)
        #expect(RecoveryEnergyRules.supported(schemaVersion: 3) == .v3)
        #expect(RecoveryEnergyRules.supported(schemaVersion: 4) == nil)
        #expect(RecoveryEnergyRules.supported(workoutFormulaVersion: 2) == .v2)
        #expect(RecoveryEnergyRules.supportedBalanceRange == -25...100)
    }

    // MARK: Effort cost

    @Test func effortCostMatchesThePlanWorkedExamples() {
        #expect(cost(48_230) == 106)
        #expect(cost(59_043) == 130)
        #expect(cost(4_000) == 9)
        #expect(cost(25_000) == 55)
    }

    @Test func effortCostIsClampedToTwoThroughOneHundredAndFifty() {
        #expect(cost(1) == 2)
        #expect(cost(500_000) == 150)
    }

    @Test func referenceIsTheMedianOfTheSessionsSupplied() {
        // Median of 40k, 50k, 90k is 50k; even counts average the middle pair.
        #expect(cost(50_000, references: [90_000, 40_000, 50_000]) == 110)
        #expect(cost(55_000, references: [40_000, 50_000, 60_000, 90_000]) == 110)
        let result = RecoveryEnergyCalculator.workoutCost(
            effortXP: 48_230, referenceEfforts: reference, startedAt: at(0), endedAt: at(0.9), rules: .v2)
        #expect(result.reference == 50_000)
    }

    @Test func fewerThanThreeReferencesOrNoEffortFallsBackToTheV1DurationCost() {
        #expect(cost(48_230, references: [50_000, 50_000]) == 19)
        #expect(cost(0) == 19)
        #expect(cost(nil) == 19)
        #expect(cost(.nan) == 19)
        let fallback = RecoveryEnergyCalculator.workoutCost(
            effortXP: 48_230, referenceEfforts: [], startedAt: at(0), endedAt: at(0.9), rules: .v2)
        #expect(fallback.reference == nil)
    }

    @Test func v1DurationCostIsUnchanged() {
        for (minutes, expected) in [(30.0, 14), (54.0, 19), (90.0, 26)] {
            #expect(RecoveryEnergyCalculator.workoutCost(startedAt: at(0), endedAt: at(minutes / 60)) == expected)
            // v1 ignores effort entirely.
            #expect(RecoveryEnergyCalculator.workoutCost(
                effortXP: 48_230, referenceEfforts: reference, startedAt: at(0),
                endedAt: at(minutes / 60), rules: .v1).cost == expected)
        }
    }

    @Test func referenceSampleIsTheLastTenPositiveSessionsWithinFortyTwoDays() {
        let start = at(0)
        var history: [RecoveryEnergyEffortSample] = (1...14).map {
            .init(startedAt: start.addingTimeInterval(-Double($0) * 86_400), effortXP: Double($0) * 1_000)
        }
        history.append(.init(startedAt: start.addingTimeInterval(-3_600), effortXP: 0))
        history.append(.init(startedAt: start.addingTimeInterval(-43 * 86_400), effortXP: 99_000))
        history.append(.init(startedAt: start, effortXP: 77_000)) // not strictly before
        let sample = RecoveryEnergyCalculator.effortReferenceSample(history: history, before: start, rules: .v2)
        #expect(sample == (1...10).map { Double($0) * 1_000 })
    }

    @Test func v2DebitStoresEffortAndReference() {
        let debit = RecoveryEnergyCalculator.workoutDebit(
            workoutID: "w", title: "Lower", startedAt: at(0), endedAt: at(0.9),
            effortXP: 48_230, referenceEfforts: reference, rules: .v2)
        #expect(debit.cost == 106)
        #expect(debit.formulaVersion == 2)
        #expect(debit.effortXP == 48_230)
        #expect(debit.effortReferenceXP == 50_000)
        #expect((try? debit.validated()) != nil)
        let tooHigh = RecoveryEnergyWorkoutDebit(workoutID: "w", occurredAt: at(1), title: "W", cost: 151, formulaVersion: 2)
        #expect(throws: RecoveryEnergyValidationError.self) { try tooHigh.validated() }
        let v1TooHigh = RecoveryEnergyWorkoutDebit(workoutID: "w", occurredAt: at(1), title: "W", cost: 101, formulaVersion: 1)
        #expect(throws: RecoveryEnergyValidationError.self) { try v1TooHigh.validated() }
    }

    // MARK: Ledger and debt

    @Test func aHardSessionLeavesLowEnergyAfterOneNightAndADay() throws {
        // Start 100, debit 130, one ordinary night (+31) and four six-hour ticks.
        let schedule = v2Only
        var events = [workout("upper", 1, 130), sleep("sleep:night", 9, 31)]
        events += schedule.passiveEvents(anchor: at(0), after: at(0), through: at(24))
        #expect(events.filter { $0.kind == .passiveRest }.count == 4)
        let replay = try RecoveryEnergyLedger.replay(events, schedule: schedule)
        #expect(replay.entries[0].balanceAfter == -25)
        #expect(replay.balance == 10)
        #expect(RecoveryEnergyXPCalculator.tier(for: replay.balance) == .lowEnergy)
        // A second hard session goes back to the floor, never below it.
        let again = try RecoveryEnergyLedger.replay(events + [workout("lower", 25, 106)], schedule: schedule)
        #expect(again.balance == -25)
        #expect(again.band == .low)
        #expect(RecoveryEnergyXPCalculator.tier(for: again.balance) == .exhausted)
    }

    @Test func v2PassiveEmitsOnePointPerSixHoursWithItsOwnIdentity() {
        let events = v2Only.passiveEvents(anchor: at(0), after: at(0), through: at(18))
        #expect(events.map(\.effectiveAt) == [at(6), at(12), at(18)])
        #expect(events.allSatisfy { $0.requestedDelta == 1 && $0.detail == "Six hours elapsed" })
        #expect(events.allSatisfy { $0.id.hasPrefix("passive:v2:") })
    }

    @Test func aV1OnlyScheduleReproducesTheLegacyPassiveEventsExactly() {
        let legacy = RecoveryEnergyCalculator.passiveEvents(activationAt: at(0), after: nil, through: at(30))
        let scheduled = RecoveryEnergyRulesSchedule.v1Only.passiveEvents(anchor: at(0), after: at(0), through: at(30))
        #expect(scheduled == legacy)
        let resumed = RecoveryEnergyRulesSchedule.v1Only.passiveEvents(anchor: at(0), after: at(9), through: at(30))
        #expect(resumed == Array(legacy.dropFirst(3)))
    }

    @Test func passiveAcrossTheSwitchNeverReissuesAV1Index() {
        // Switch at 10 h: v1 ticks at 3, 6, 9; v2 ticks from the switch at 16, 22.
        let schedule = RecoveryEnergyRulesSchedule(epochs: [.init(schemaVersion: 2, effectiveFrom: at(10))])
        let events = schedule.passiveEvents(anchor: at(0), after: at(0), through: at(23))
        #expect(events.map(\.effectiveAt) == [at(3), at(6), at(9), at(16), at(22)])
        #expect(events.prefix(3).allSatisfy { $0.id.hasPrefix("passive:v1:") && $0.detail == "Three hours elapsed" })
        #expect(events.suffix(2).allSatisfy { $0.id.hasPrefix("passive:v2:") && $0.detail == "Six hours elapsed" })
        #expect(Set(events.map(\.id)).count == events.count)
        // An activation after the switch anchors v2 at the activation.
        let late = schedule.passiveEvents(anchor: at(11), after: at(11), through: at(23))
        #expect(late.map(\.effectiveAt) == [at(17), at(23)])
    }

    @Test func anExistingV1LedgerReplaysIdenticallyAfterUpgrading() throws {
        // A v1 history that hit the floor keeps its clamp; only later events use v2.
        let v1Events = [workout("a", 1, 35), workout("b", 2, 35), workout("c", 3, 35), sleep("s", 4, 10)]
        let before = try RecoveryEnergyLedger.replay(v1Events)
        let schedule = RecoveryEnergyRulesSchedule(epochs: [.init(schemaVersion: 2, effectiveFrom: at(10))])
        let after = try RecoveryEnergyLedger.replay(v1Events, schedule: schedule)
        #expect(after.entries == before.entries)
        #expect(after.balance == before.balance)
        #expect(before.entries[2].balanceAfter == 0)
        // The first v2 debit may go below zero.
        let extended = try RecoveryEnergyLedger.replay(v1Events + [workout("d", 11, 40)], schedule: schedule)
        #expect(extended.balance == -25)
        #expect(extended.schemaVersion == 2)
    }

    @Test func returningToFloorZeroRulesNeverDeepensDebt() throws {
        let schedule = RecoveryEnergyRulesSchedule(epochs: [
            .init(schemaVersion: 2, effectiveFrom: at(0)), .init(schemaVersion: 1, effectiveFrom: at(5))
        ])
        let replay = try RecoveryEnergyLedger.replay(
            [workout("hard", 1, 120), workout("later", 6, 20), sleep("s", 7, 10)], schedule: schedule)
        #expect(replay.entries.map(\.balanceAfter) == [-20, -20, -10])
    }

    @Test func scheduleValidationRejectsUnsupportedOrUnorderedEpochs() {
        #expect(throws: RecoveryEnergyValidationError.self) {
            try RecoveryEnergyRulesSchedule(epochs: [.init(schemaVersion: 9, effectiveFrom: at(0))]).validated()
        }
        #expect(throws: RecoveryEnergyValidationError.self) {
            try RecoveryEnergyRulesSchedule(epochs: [
                .init(schemaVersion: 2, effectiveFrom: at(5)), .init(schemaVersion: 1, effectiveFrom: at(1))
            ]).validated()
        }
        #expect(throws: RecoveryEnergyValidationError.self) {
            try RecoveryEnergyRulesSchedule(epochs: [.init(schemaVersion: 1, effectiveFrom: at(5))]).validated()
        }
        #expect((try? v2Only.validated()) != nil)
        #expect(v2Only.rules(at: at(0)) == .v2)
        #expect(RecoveryEnergyRulesSchedule.v1Only.rules(at: at(0)) == .v1)
    }

    @Test func scheduleRoundTripsThroughJSON() throws {
        let schedule = RecoveryEnergyRulesSchedule(epochs: [.init(schemaVersion: 2, effectiveFrom: at(10))])
        let data = try JSONEncoder().encode(schedule)
        #expect(try JSONDecoder().decode(RecoveryEnergyRulesSchedule.self, from: data) == schedule)
    }

    // MARK: Roll-forward across the switch

    @Test func aV1SnapshotProjectsAcrossTheSwitch() throws {
        // Snapshot 40 at 1 h (anchor 0, v1); switch at 10 h; workout starts at 30 h.
        // v1 ticks at 3, 6, 9 (+3); v2 ticks at 16, 22, 28 (+3); a v2 debit of 120 at 12 h.
        let schedule = RecoveryEnergyRulesSchedule(epochs: [.init(schemaVersion: 2, effectiveFrom: at(10))])
        let snapshot = RecoveryEnergyRollForward.Snapshot(balance: 40, asOf: at(1), workoutCursor: 0, passiveAnchor: at(0))
        let projection = try RecoveryEnergyRollForward.projection(
            from: snapshot, debits: [.init(sequence: 1, workoutID: "hard", occurredAt: at(12), cost: 120)],
            excludingWorkoutID: "target", workoutStartedAt: at(30), schedule: schedule)
        // 40 + 3 = 43; -120 floors at -25; +3 = -22.
        #expect(projection.balance == -22)
        #expect(projection.passiveTicks == 6)
        #expect(RecoveryEnergyXPCalculator.tier(for: projection.balance) == .exhausted)
    }

    @Test func aNegativeV2SnapshotIsAccepted() throws {
        let snapshot = RecoveryEnergyRollForward.Snapshot(balance: -20, asOf: at(1), workoutCursor: 0, passiveAnchor: at(0))
        let balance = try RecoveryEnergyRollForward.balance(
            from: snapshot, debits: [], excludingWorkoutID: "t", workoutStartedAt: at(13), schedule: v2Only)
        #expect(balance == -18)
        let payload = RecoveryEnergySnapshotUploadPayload(
            snapshotID: UUID().uuidString.lowercased(), storeInstanceID: "store", ledgerRevision: 1,
            energyRulesVersion: 2, balance: -25, asOf: at(1), workoutCursor: 0, passiveAnchor: at(0))
        #expect((try? payload.validated()) != nil)
        let tooLow = RecoveryEnergySnapshotUploadPayload(
            snapshotID: UUID().uuidString.lowercased(), storeInstanceID: "store", ledgerRevision: 1,
            energyRulesVersion: 2, balance: -26, asOf: at(1), workoutCursor: 0, passiveAnchor: at(0))
        #expect(throws: RecoveryEnergySnapshotValidationError.self) { try tooLow.validated() }
    }

    // MARK: Wire boundaries

    @Test func attestationAndDeviceSnapshotCarryDebt() throws {
        let attestation = RecoveryEnergyXPAttestationPayload(
            workoutID: "w", challenge: "c", preWorkoutBalance: -25, energyRulesVersion: 2,
            storeInstanceID: "s", ledgerRevision: 1, workoutCursor: 1, computedAt: at(0), evidenceStatus: .complete)
        #expect((try? attestation.validated()) != nil)
        let replay = try RecoveryEnergyLedger.replay([workout("hard", 1, 130)], schedule: v2Only)
        let device = RecoveryEnergyDeviceSnapshot(
            storeInstanceID: "s", revision: 1, balance: replay.balance, band: replay.band,
            entries: replay.entries, sleepState: .notEnabled, refreshedAt: at(2))
        #expect((try? device.validated()) != nil)
        #expect(device.balance == -25 && device.band == .low)
    }

    @Test func debitPageCarriesTheRulesSchedule() throws {
        let page = RecoveryEnergyWorkoutDebitPagePayload(
            debits: [.init(sequence: 1, workoutID: "w", occurredAt: at(12), title: "W", cost: 130, formulaVersion: 2)],
            nextCursor: 1, hasMore: false,
            energyRulesEpochs: [.init(schemaVersion: 2, effectiveFrom: at(10))])
        let decoded = try JSONDecoder().decode(RecoveryEnergyWorkoutDebitPagePayload.self,
                                               from: JSONEncoder().encode(page))
        #expect(try decoded.validated(after: 0).energyRulesSchedule
                == RecoveryEnergyRulesSchedule(epochs: [.init(schemaVersion: 2, effectiveFrom: at(10))]))
        // A page from an older server has no schedule at all.
        let legacy = RecoveryEnergyWorkoutDebitPagePayload(debits: [], nextCursor: 0, hasMore: false)
        #expect(legacy.energyRulesSchedule == nil)
    }
}
