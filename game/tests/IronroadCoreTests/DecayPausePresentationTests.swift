import Foundation
import Testing
@testable import IronroadCore

@Suite("Pause curtain protection policy")
struct DecayPausePresentationTests {
    private let instant = Date(timeIntervalSince1970: 1_800_000_000)

    private func state(remaining: Double = 3_600, cutoff: Date? = nil) -> DecayPauseStatePayload {
        .init(active: .init(pauseID: "pause", startedAt: instant.addingTimeInterval(-600),
                            endsByAllowanceAt: cutoff), year: 2027, asOf: instant,
              allowanceSeconds: 28 * 86_400, remainingSeconds: remaining, pausesThisYear: [])
    }

    @Test("An ongoing server pause derives its exact deadline from the remaining allowance")
    func derivesDeadline() {
        let result = DecayPausePresentation(snapshot: state(), isLastKnown: false, now: instant)
        #expect(result.isClosed)
        #expect(result.isConfirmed)
        #expect(result.deadline == Date(timeIntervalSince1970: 1_800_003_600))
    }

    @Test("Restored and offline pauses keep the curtain without promising current protection")
    func savedStateIsUnconfirmed() {
        let result = DecayPausePresentation(snapshot: state(), isLastKnown: true, now: instant)
        #expect(result.isClosed)
        #expect(!result.isConfirmed)
    }

    @Test("Protection ends at the exact allowance boundary even while the raw pause stays open")
    func expiryBoundary() {
        #expect(DecayPausePresentation(snapshot: state(), isLastKnown: false,
            now: instant.addingTimeInterval(3_599)).isClosed)
        let expired = DecayPausePresentation(snapshot: state(), isLastKnown: false,
            now: instant.addingTimeInterval(3_600))
        #expect(!expired.isClosed)
        #expect(!expired.isConfirmed)
    }

    @Test("A historical server cutoff overrides a still-open pause row")
    func historicalCutoff() {
        let result = DecayPausePresentation(snapshot: state(cutoff: instant.addingTimeInterval(-1)),
            isLastKnown: false, now: instant)
        #expect(!result.isClosed)
    }

    @Test("Invalid or exhausted allowance never closes a protective curtain",
          arguments: [0.0, -1.0, Double.infinity, Double.nan, 29 * 86_400.0])
    func invalidAllowance(remaining: Double) {
        let result = DecayPausePresentation(snapshot: state(remaining: remaining),
            isLastKnown: false, now: instant)
        #expect(!result.isClosed)
        #expect(!result.isConfirmed)
    }

    @Test("An absent state never implies a pause")
    func unknownState() {
        #expect(!DecayPausePresentation(snapshot: nil, isLastKnown: true, now: instant).isClosed)
    }

    @Test("A new UTC year's allowance is never inferred from last year's snapshot")
    func yearRollover() {
        let dec31 = Date(timeIntervalSince1970: 1_798_758_000) // 2026-12-31 23:00 UTC
        let jan1 = Date(timeIntervalSince1970: 1_798_761_600)
        let payload = DecayPauseStatePayload(active: .init(pauseID: "december", startedAt: dec31,
            endsByAllowanceAt: nil), year: 2026, asOf: dec31, allowanceSeconds: 28 * 86_400,
            remainingSeconds: 2 * 86_400, pausesThisYear: [])
        let before = DecayPausePresentation(snapshot: payload, isLastKnown: false, now: dec31)
        #expect(before.deadline == jan1)
        #expect(before.isClosed)
        #expect(!DecayPausePresentation(snapshot: payload, isLastKnown: true, now: jan1).isClosed)
    }
}
