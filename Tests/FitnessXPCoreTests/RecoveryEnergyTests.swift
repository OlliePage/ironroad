import Foundation
import Testing

@testable import FitnessXPCore

@Suite("Recovery Energy")
struct RecoveryEnergyTests {
    private let origin = Date(timeIntervalSince1970: 1_788_264_000)

    @Test("Every exact balance edge maps to the settled descriptive band")
    func exactBandEdges() {
        for balance in 0...29 {
            #expect(RecoveryEnergyCalculator.band(for: balance) == .low)
        }
        for balance in 30...59 {
            #expect(RecoveryEnergyCalculator.band(for: balance) == .recovering)
        }
        for balance in 60...79 {
            #expect(RecoveryEnergyCalculator.band(for: balance) == .ready)
        }
        for balance in 80...100 {
            #expect(RecoveryEnergyCalculator.band(for: balance) == .energized)
        }
    }

    @Test("Balance clamping is exact at both bounds")
    func clampsBalance() {
        #expect(RecoveryEnergyCalculator.clampedBalance(-1_000) == 0)
        #expect(RecoveryEnergyCalculator.clampedBalance(0) == 0)
        #expect(RecoveryEnergyCalculator.clampedBalance(37) == 37)
        #expect(RecoveryEnergyCalculator.clampedBalance(100) == 100)
        #expect(RecoveryEnergyCalculator.clampedBalance(1_000) == 100)
    }

    @Test("Replay distinguishes requested and post-clamp applied changes")
    func requestedVersusApplied() throws {
        let snapshot = try RecoveryEnergyLedger.replay([
            event(
                id: "workout:w1",
                kind: .workout,
                at: 0,
                delta: -88,
                title: "Push Day"
            ),
            event(
                id: "sleep:v1:1",
                kind: .sleep,
                at: 1,
                delta: 27,
                title: "Sleep",
                sleepDurationSeconds: 27_720
            )
        ])

        #expect(snapshot.balance == 39)
        #expect(snapshot.entries[0].balanceBefore == 100)
        #expect(snapshot.entries[0].requestedDelta == -88)
        #expect(snapshot.entries[0].appliedDelta == -88)
        #expect(snapshot.entries[0].balanceAfter == 12)
        #expect(snapshot.entries[1].requestedDelta == 27)
        #expect(snapshot.entries[1].appliedDelta == 27)
        #expect(snapshot.entries[1].balanceAfter == 39)

        let capped = try RecoveryEnergyLedger.replay([
            event(
                id: "workout:w2",
                kind: .workout,
                at: 0,
                delta: -12,
                title: "Workout"
            ),
            event(
                id: "sleep:v1:2",
                kind: .sleep,
                at: 1,
                delta: 27,
                title: "Sleep",
                sleepDurationSeconds: 27_720
            )
        ])
        #expect(capped.entries[1].requestedDelta == 27)
        #expect(capped.entries[1].appliedDelta == 12)
        #expect(capped.entries[1].balanceBefore == 88)
        #expect(capped.entries[1].balanceAfter == 100)
    }

    @Test("A workout at zero remains visible with an applied change of zero")
    func spendAtZeroIsVisible() throws {
        let snapshot = try RecoveryEnergyLedger.replay([
            event(
                id: "workout:drain",
                kind: .workout,
                at: 0,
                delta: -100,
                title: "First workout"
            ),
            event(
                id: "workout:at-zero",
                kind: .workout,
                at: 1,
                delta: -20,
                title: "Second workout"
            )
        ])

        #expect(snapshot.balance == 0)
        #expect(snapshot.entries.count == 2)
        #expect(snapshot.entries[1].requestedDelta == -20)
        #expect(snapshot.entries[1].appliedDelta == 0)
        #expect(snapshot.entries[1].balanceBefore == 0)
        #expect(snapshot.entries[1].balanceAfter == 0)
    }

    @Test("Late events replay by effective date and stable ID, never insertion order")
    func deterministicLateOrdering() throws {
        let earlyCappedRest = event(
            id: "sleep:v1:early",
            kind: .sleep,
            at: 1,
            delta: 20,
            title: "Sleep",
            sleepDurationSeconds: 21_600
        )
        let laterWorkout = event(
            id: "workout:later",
            kind: .workout,
            at: 2,
            delta: -30,
            title: "Workout"
        )

        let chronological = try RecoveryEnergyLedger.replay([
            earlyCappedRest,
            laterWorkout
        ])
        let lateDelivery = try RecoveryEnergyLedger.replay([
            laterWorkout,
            earlyCappedRest
        ])

        #expect(chronological == lateDelivery)
        #expect(lateDelivery.entries.map(\.id) == [
            "sleep:v1:early", "workout:later"
        ])
        #expect(lateDelivery.balance == 70)

        let sameInstant = try RecoveryEnergyLedger.replay([
            event(id: "b", kind: .workout, at: 3, delta: -10, title: "B"),
            event(id: "a", kind: .workout, at: 3, delta: -10, title: "A")
        ])
        #expect(sameInstant.entries.map(\.id) == ["a", "b"])
    }

    @Test("Exact duplicate insertion is a no-op")
    func exactDuplicateIsNoOp() throws {
        let workout = event(
            id: "workout:w1",
            kind: .workout,
            at: 0,
            delta: -20,
            title: "Workout"
        )
        let once = try RecoveryEnergyLedger.inserting(workout, into: [])
        let twice = try RecoveryEnergyLedger.inserting(workout, into: once)

        #expect(once == twice)
        #expect(twice.count == 1)
        #expect(try RecoveryEnergyLedger.replay([workout, workout]).entries.count == 1)
    }

    @Test("A contradictory immutable event is rejected")
    func contradictoryImmutableDuplicateFails() throws {
        let original = event(
            id: "workout:w1",
            kind: .workout,
            at: 0,
            delta: -20,
            title: "Workout"
        )
        let changed = event(
            id: "workout:w1",
            kind: .workout,
            at: 0,
            delta: -21,
            title: "Workout"
        )

        #expect(throws: RecoveryEnergyValidationError.contradictoryImmutableEvent(
            id: "workout:w1"
        )) {
            try RecoveryEnergyLedger.inserting(changed, into: [original])
        }
        #expect(throws: RecoveryEnergyValidationError.contradictoryImmutableEvent(
            id: "workout:w1"
        )) {
            try RecoveryEnergyLedger.replay([original, changed])
        }
    }

    @Test("Sleep is the only correctable event kind")
    func correctableSleepUpsert() throws {
        let original = event(
            id: "sleep:v1:1",
            kind: .sleep,
            at: 1,
            delta: 20,
            title: "Sleep",
            sleepDurationSeconds: 25_200
        )
        let corrected = event(
            id: "sleep:v1:1",
            kind: .sleep,
            at: 1,
            delta: 10,
            title: "Sleep · corrected",
            sleepDurationSeconds: 21_600
        )

        let replaced = try RecoveryEnergyLedger.upsertingSleepEvent(
            corrected,
            in: [original]
        )
        #expect(replaced == [corrected])
        #expect(try RecoveryEnergyLedger.upsertingSleepEvent(
            corrected,
            in: replaced
        ) == replaced)

        let workout = event(
            id: "workout:w1",
            kind: .workout,
            at: 2,
            delta: -20,
            title: "Workout"
        )
        #expect(throws: RecoveryEnergyValidationError.sleepCorrectionRequiresSleep) {
            try RecoveryEnergyLedger.upsertingSleepEvent(workout, in: [])
        }
    }

    @Test("Correcting sleep replays through an intervening clamp")
    func correctionReplaysInterveningClamp() throws {
        let toNinety = event(
            id: "workout:before",
            kind: .workout,
            at: 0,
            delta: -10,
            title: "Earlier workout"
        )
        let sleep = event(
            id: "sleep:v1:1",
            kind: .sleep,
            at: 1,
            delta: 20,
            title: "Sleep",
            sleepDurationSeconds: 24_000
        )
        let after = event(
            id: "workout:after",
            kind: .workout,
            at: 2,
            delta: -30,
            title: "Later workout"
        )
        let original = [toNinety, sleep, after]
        #expect(try RecoveryEnergyLedger.replay(original).balance == 70)

        let correctedToTen = event(
            id: sleep.id,
            kind: .sleep,
            at: 1,
            delta: 10,
            title: "Sleep · corrected",
            sleepDurationSeconds: 18_000
        )
        let tenEvents = try RecoveryEnergyLedger.upsertingSleepEvent(
            correctedToTen,
            in: original
        )
        #expect(try RecoveryEnergyLedger.replay(tenEvents).balance == 70)

        let correctedToFive = event(
            id: sleep.id,
            kind: .sleep,
            at: 1,
            delta: 5,
            title: "Sleep · corrected",
            sleepDurationSeconds: 9_000
        )
        let fiveEvents = try RecoveryEnergyLedger.upsertingSleepEvent(
            correctedToFive,
            in: original
        )
        #expect(try RecoveryEnergyLedger.replay(fiveEvents).balance == 65)
    }

    @Test(
        "Workout formula v1 matches every binding duration fixture",
        arguments: [
            (20.0, 12),
            (60.0, 20),
            (90.0, 26),
            (180.0, 35)
        ]
    )
    func workoutFormula(minutes: Double, expectedCost: Int) {
        #expect(RecoveryEnergyCalculator.workoutCost(
            startedAt: origin,
            endedAt: origin.addingTimeInterval(minutes * 60)
        ) == expectedCost)
    }

    @Test("Workout halves round away from zero and invalid durations use the fallback")
    func workoutRoundingAndFallback() {
        #expect(RecoveryEnergyCalculator.workoutCost(
            startedAt: origin,
            endedAt: origin.addingTimeInterval(12.5 * 60)
        ) == 11)

        for timestamps in [
            (nil, origin as Date?),
            (origin as Date?, nil),
            (origin as Date?, origin as Date?),
            (origin.addingTimeInterval(1) as Date?, origin as Date?)
        ] {
            #expect(RecoveryEnergyCalculator.workoutCost(
                startedAt: timestamps.0,
                endedAt: timestamps.1
            ) == 15)
        }

        #expect(RecoveryEnergyCalculator.workoutCost(
            startedAt: Date(timeIntervalSince1970: .infinity),
            endedAt: origin
        ) == 15)
    }

    @Test("Workout debit captures immutable source facts and never reads XP")
    func workoutDebit() {
        let debit = RecoveryEnergyCalculator.workoutDebit(
            workoutID: "w1",
            title: "Push Day",
            startedAt: origin,
            endedAt: origin.addingTimeInterval(3_600)
        )

        #expect(debit.workoutID == "w1")
        #expect(debit.occurredAt == origin.addingTimeInterval(3_600))
        #expect(debit.title == "Push Day")
        #expect(debit.cost == 20)
        #expect(debit.formulaVersion == 1)
        #expect(debit.event.requestedDelta == -20)
        #expect(debit.event.kind == .workout)

        let malformed = RecoveryEnergyCalculator.workoutDebit(
            workoutID: "w2",
            title: "Malformed provider time",
            startedAt: origin.addingTimeInterval(2),
            endedAt: origin
        )
        #expect(malformed.startedAt == nil)
        #expect(malformed.occurredAt == origin)
        #expect(malformed.cost == 15)
        #expect((try? malformed.validated()) != nil)
    }

    @Test("Passive recovery materialises only complete intervals and ignores rollback")
    func passiveIntervalsAndClockRollback() {
        #expect(RecoveryEnergyCalculator.passiveEvents(
            activationAt: origin,
            after: nil,
            through: origin.addingTimeInterval(10_799)
        ).isEmpty)

        let first = RecoveryEnergyCalculator.passiveEvents(
            activationAt: origin,
            after: nil,
            through: origin.addingTimeInterval(10_800)
        )
        #expect(first.count == 1)
        #expect(first[0].id.hasSuffix(":0"))
        #expect(first[0].effectiveAt == origin.addingTimeInterval(10_800))
        #expect(first[0].requestedDelta == 1)
        #expect(first[0].kind == .passiveRest)

        let next = RecoveryEnergyCalculator.passiveEvents(
            activationAt: origin,
            after: 0,
            through: origin.addingTimeInterval(32_400)
        )
        #expect(next.count == 2)
        #expect(next.map(\.id).allSatisfy { !$0.hasSuffix(":0") })
        #expect(next.map(\.effectiveAt) == [
            origin.addingTimeInterval(21_600),
            origin.addingTimeInterval(32_400)
        ])

        #expect(RecoveryEnergyCalculator.passiveEvents(
            activationAt: origin,
            after: 2,
            through: origin.addingTimeInterval(-1)
        ).isEmpty)
        #expect(RecoveryEnergyCalculator.passiveEvents(
            activationAt: origin,
            after: 2,
            through: origin.addingTimeInterval(21_600)
        ).isEmpty)
    }

    @Test("Sleep formula v1 yields 27 for 7h42 asleep and 18m awake")
    func sleepFormulaExample() {
        #expect(RecoveryEnergyCalculator.sleepRestoration(
            asleepSeconds: 7 * 3_600 + 42 * 60,
            awakeSeconds: 18 * 60
        ) == 27)
        #expect(RecoveryEnergyCalculator.sleepRestoration(
            asleepSeconds: 7 * 3_600 + 42 * 60,
            awakeSeconds: nil
        ) == 23)
        #expect(RecoveryEnergyCalculator.sleepRestoration(
            asleepSeconds: 0,
            awakeSeconds: 0
        ) == 0)
        #expect(RecoveryEnergyCalculator.sleepRestoration(
            asleepSeconds: .infinity,
            awakeSeconds: 0
        ) == 0)
    }

    @Test("Ninety minutes of Deep sleep adds a rounded ten-percent top-up")
    func deepSleepBonus() {
        #expect(RecoveryEnergyCalculator.deepSleepBonus(
            baseRestoration: 27,
            deepSleepSeconds: 90 * 60
        ) == 3)
        #expect(RecoveryEnergyCalculator.deepSleepBonus(
            baseRestoration: 28,
            deepSleepSeconds: 90 * 60
        ) == 3)
        #expect(RecoveryEnergyCalculator.deepSleepBonus(
            baseRestoration: 27,
            deepSleepSeconds: 90 * 60 - 1
        ) == 0)
        #expect(RecoveryEnergyCalculator.deepSleepBonus(
            baseRestoration: 27,
            deepSleepSeconds: nil
        ) == 0)
        #expect(RecoveryEnergyCalculator.deepSleepBonus(
            baseRestoration: 27,
            deepSleepSeconds: .infinity
        ) == 0)
    }

    private func event(
        id: String,
        kind: RecoveryEnergyEvent.Kind,
        at offset: TimeInterval,
        delta: Int,
        title: String,
        sleepDurationSeconds: Int? = nil
    ) -> RecoveryEnergyEvent {
        RecoveryEnergyEvent(
            id: id,
            kind: kind,
            effectiveAt: origin.addingTimeInterval(offset),
            requestedDelta: delta,
            title: title,
            detail: nil,
            sleepDurationSeconds: sleepDurationSeconds
        )
    }
}
