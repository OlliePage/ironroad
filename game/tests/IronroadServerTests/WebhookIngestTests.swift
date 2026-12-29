import Foundation
import Testing

@testable import IronroadServer

private func decode(_ json: String) throws -> WebhookPayload {
    try WebhookPayload.decode(from: Data(json.utf8))
}

@Suite("Webhook payload decoding")
struct WebhookPayloadTests {

    // Hevy's payload shape is undocumented, so every plausible shape is
    // accepted and the matched one is reported. When a real webhook lands,
    // pin the primary path and demote the rest.

    @Test("Bare id")
    func topLevelID() throws {
        let payload = try decode(#"{"id":"b459cba5-cd6d-463c-abd6-54f8eafcadcb"}"#)
        #expect(payload.workoutID == "b459cba5-cd6d-463c-abd6-54f8eafcadcb")
        #expect(payload.matchedShape == .topLevelID)
    }

    @Test("workoutId and workout_id both read", arguments: ["workoutId", "workout_id"])
    func topLevelWorkoutID(key: String) throws {
        let payload = try decode(#"{"\#(key)":"w1"}"#)
        #expect(payload.workoutID == "w1")
        #expect(payload.matchedShape == .topLevelWorkoutID)
    }

    @Test("Nested payload object")
    func nestedPayload() throws {
        let payload = try decode(#"{"event":"workout.completed","payload":{"workoutId":"w2"}}"#)
        #expect(payload.workoutID == "w2")
        #expect(payload.matchedShape == .nestedPayload)
    }

    @Test("Nested workout object")
    func nestedWorkout() throws {
        let payload = try decode(#"{"workout":{"id":"w3","title":"Legs"}}"#)
        #expect(payload.workoutID == "w3")
        #expect(payload.matchedShape == .nestedWorkout)
    }

    @Test("Nested data object")
    func nestedData() throws {
        let payload = try decode(#"{"data":{"id":"w4"}}"#)
        #expect(payload.workoutID == "w4")
        #expect(payload.matchedShape == .nestedData)
    }

    @Test("A specific key wins over a bare id")
    func specificKeyPreferred() throws {
        // A bare `id` could be an event ID, so it is the weakest signal and
        // must lose to anything explicitly naming a workout.
        let payload = try decode(#"{"id":"event-99","workoutId":"w5"}"#)
        #expect(payload.workoutID == "w5")
        #expect(payload.matchedShape == .topLevelWorkoutID)
    }

    @Test("An empty string is not an ID")
    func emptyStringRejected() {
        #expect(throws: WebhookPayloadError.self) {
            try decode(#"{"id":""}"#)
        }
    }

    @Test("A non-JSON body is reported as such")
    func notJSON() {
        #expect(throws: WebhookPayloadError.notJSON) {
            try decode("not json at all")
        }
    }

    @Test("An unrecognised shape names the keys it saw")
    func unrecognisedShape() throws {
        // The error has to be diagnosable: this is what tells us the real
        // shape the first time Hevy sends something unexpected.
        let error = #expect(throws: WebhookPayloadError.self) {
            try decode(#"{"eventType":"finished","sessionRef":"abc"}"#)
        }
        #expect(error == .noWorkoutIdentifier(keysSeen: ["eventType", "sessionRef"]))
    }
}

@Suite("Ingest ledger")
struct IngestLedgerTests {

    @Test("A first delivery claims")
    func firstClaimSucceeds() async throws {
        let ledger = InMemoryIngestLedger()
        #expect(try await ledger.claim(workoutID: "w1"))
    }

    @Test("A retry arriving mid-flight does not double-process")
    func inFlightBlocksRetry() async throws {
        // Hevy resends when it does not get a 200 in five seconds, so this is
        // routine. Two claims succeeding would award XP twice, and appended
        // XP cannot be corrected afterwards.
        let ledger = InMemoryIngestLedger()
        #expect(try await ledger.claim(workoutID: "w1"))
        #expect(!(try await ledger.claim(workoutID: "w1")))
        #expect(!(try await ledger.claim(workoutID: "w1")))
    }

    @Test("A completed workout is never re-claimable")
    func completedIsTerminal() async throws {
        let ledger = InMemoryIngestLedger()
        _ = try await ledger.claim(workoutID: "w1")
        await ledger.markCompleted(workoutID: "w1")

        let reclaimed = try await ledger.claim(workoutID: "w1")
        #expect(!reclaimed)
        // Even long past the staleness window.
        let reclaimedPastWindow = try await ledger.claim(workoutID: "w1", staleAfter: 0)
        #expect(!reclaimedPastWindow)
    }

    @Test("A failed workout can be retried")
    func failedIsReclaimable() async throws {
        let ledger = InMemoryIngestLedger()
        _ = try await ledger.claim(workoutID: "w1")
        await ledger.markFailed(workoutID: "w1", error: "Hevy 503")

        #expect(try await ledger.claim(workoutID: "w1"))
    }

    @Test("A periodic retry claim never steals in-flight work")
    func failedOnlyClaimDoesNotStealInFlightWork() async throws {
        let clock = MutableClock(now: Date(timeIntervalSince1970: 1_000))
        let ledger = InMemoryIngestLedger(now: { clock.value })

        _ = try await ledger.claim(workoutID: "active")
        _ = try await ledger.claim(workoutID: "failed")
        await ledger.markFailed(workoutID: "failed", error: "Hevy 503")

        // Move far beyond the ordinary stale-claim window. Periodic recovery
        // still must not take work which is merely long-running; only startup
        // recovery is allowed to force an in-flight claim.
        clock.value = Date(timeIntervalSince1970: 100_000)

        let failedIDs: [String] = try await ledger.claimFailedWorkoutIDs()
        #expect(failedIDs == ["failed"])
        if case .inFlight = await ledger.status(workoutID: "active") {} else {
            Issue.record("The active workout must remain in flight")
        }
    }

    @Test("A stale in-flight claim is recoverable")
    func staleInFlightIsReclaimable() async throws {
        // Otherwise a crash mid-ingest strands that workout permanently and
        // the session is silently never scored.
        let clock = MutableClock(now: Date(timeIntervalSince1970: 1_000))
        let ledger = InMemoryIngestLedger(now: { clock.value })

        let firstClaim = try await ledger.claim(workoutID: "w1", staleAfter: 300)
        #expect(firstClaim)

        clock.value = Date(timeIntervalSince1970: 1_200)
        let withinWindow = try await ledger.claim(workoutID: "w1", staleAfter: 300)
        #expect(!withinWindow, "200s in, still within the window")

        clock.value = Date(timeIntervalSince1970: 1_400)
        let pastWindow = try await ledger.claim(workoutID: "w1", staleAfter: 300)
        #expect(pastWindow, "400s in, past the window")
    }

    @Test("A zero staleness window forcibly reclaims during startup")
    func zeroWindowForcesReclaim() async throws {
        let clock = MutableClock(now: Date(timeIntervalSince1970: 1_000))
        let ledger = InMemoryIngestLedger(now: { clock.value })

        let firstClaim = try await ledger.claim(workoutID: "w1")
        #expect(firstClaim)
        let forcedReclaim = try await ledger.claim(workoutID: "w1", staleAfter: 0)
        #expect(forcedReclaim, "Startup recovery must not need a clock tick or a sleep")
        let reclaimedAgain = try await ledger.claim(workoutID: "w1")
        #expect(!reclaimedAgain)
    }

    @Test("Concurrent claims yield exactly one winner")
    func concurrentClaims() async throws {
        let ledger = InMemoryIngestLedger()

        let winners = await withTaskGroup(of: Bool.self) { group in
            for _ in 0..<50 {
                group.addTask { (try? await ledger.claim(workoutID: "w1")) ?? false }
            }
            var count = 0
            for await claimed in group where claimed { count += 1 }
            return count
        }

        #expect(winners == 1, "Exactly one caller may process a given workout")
    }

    @Test("Distinct workouts do not block each other")
    func distinctWorkouts() async throws {
        let ledger = InMemoryIngestLedger()
        #expect(try await ledger.claim(workoutID: "w1"))
        #expect(try await ledger.claim(workoutID: "w2"))
    }

    @Test("Failures are listed newest first for the loud-failure surface")
    func failuresAreSurfaced() async throws {
        let clock = MutableClock(now: Date(timeIntervalSince1970: 1_000))
        let ledger = InMemoryIngestLedger(now: { clock.value })

        _ = try await ledger.claim(workoutID: "w1")
        await ledger.markFailed(workoutID: "w1", error: "key expired")

        clock.value = Date(timeIntervalSince1970: 2_000)
        _ = try await ledger.claim(workoutID: "w2")
        await ledger.markFailed(workoutID: "w2", error: "Hevy 503")

        _ = try await ledger.claim(workoutID: "w3")
        await ledger.markCompleted(workoutID: "w3")

        let failures = await ledger.failures()
        #expect(failures.map(\.workoutID) == ["w2", "w1"])
        #expect(failures.first?.error == "Hevy 503")
    }

    @Test("Recovery lists failed and in-flight workouts oldest first")
    func recoverableWorkouts() async throws {
        let clock = MutableClock(now: Date(timeIntervalSince1970: 1_000))
        let ledger = InMemoryIngestLedger(now: { clock.value })

        _ = try await ledger.claim(workoutID: "in-flight")
        clock.value = Date(timeIntervalSince1970: 2_000)
        _ = try await ledger.claim(workoutID: "failed")
        await ledger.markFailed(workoutID: "failed", error: "Hevy 503")
        clock.value = Date(timeIntervalSince1970: 3_000)
        _ = try await ledger.claim(workoutID: "completed")
        await ledger.markCompleted(workoutID: "completed")

        let recoverableIDs: [String] = try await ledger.recoverableWorkoutIDs()
        #expect(recoverableIDs == ["in-flight", "failed"])
    }
}

/// A settable clock, so staleness is tested by moving time rather than sleeping.
private final class MutableClock: @unchecked Sendable {
    var value: Date
    init(now: Date) { self.value = now }
}
