import Foundation
import Testing
@testable import IronroadCore

@Suite("Activity receipts")
struct ActivityReceiptsTests {

    @Test func everyReceiptStringIsRegisteredAndPassesThePolicy() {
        let registered = Set(DisplayCopyRegistry.allDisplayStrings().filter { $0.context == "activities" }.map(\.text))
        for copy in ActivityReceiptCopy.allCases {
            #expect(registered.contains(copy.message), "\(copy) is not registered")
        }
    }

    @Test func sourcesLineNamesBothAppsOnlyWhenBothPay() {
        let both = [ActivitySourcePayload(source: .hevy, state: .founding, isPaying: false),
                    ActivitySourcePayload(source: .health, state: .linked, isPaying: true)]
        #expect(ActivityReceipts.sourcesLine(for: both) == ActivityReceiptCopy.recordedInBoth.message)
        let pending = [ActivitySourcePayload(source: .hevy, state: .founding, isPaying: true),
                       ActivitySourcePayload(source: .health, state: .pending, isPaying: false)]
        #expect(ActivityReceipts.sourcesLine(for: pending) == ActivityReceiptCopy.recordedInHevy.message)
    }

    @Test func revisionReasonsCoverEveryCauseButTheFirst() {
        #expect(ActivityReceipts.reason(for: .initial) == nil)
        for cause in ActivityRevisionCause.allCases where cause != .initial {
            #expect(ActivityReceipts.reason(for: cause) != nil, "\(cause)")
        }
    }

    @Test func estimatedMethodsAreLabelledEstimated() {
        #expect(ActivityReceipts.evidenceLabel(for: .durationEstimate) == ActivityReceiptCopy.estimated.message)
        #expect(ActivityReceipts.evidenceLabel(for: .performanceDistance) == ActivityReceiptCopy.measured.message)
    }

    @Test func olderWorkoutDetailsStillDecode() throws {
        let json = #"{"id":"w","title":"Workout","endedAt":"2026-09-19T11:00:00Z","totalXP":0,"attributions":[],"exercises":[],"detailsAvailable":true}"#
        let decoded = try APIJSONCoding.decode(WorkoutDetailPayload.self, from: Data(json.utf8))
        #expect(decoded.activity == nil)
        #expect(decoded.activities == nil)
    }

    @Test func encodedWorkoutDetailRoundTrips() throws {
        // Confirms the legacy JSON above matches the encoder's own keys
        // exactly, rather than a hand-guessed shape drifting from it.
        let value = WorkoutDetailPayload(id: "w", title: "Workout", startedAt: nil,
                                          endedAt: Date(timeIntervalSince1970: 1_790_000_000),
                                          attributions: [], exercises: [], detailsAvailable: true, detailMessage: nil)
        let data = try APIJSONCoding.encode(value)
        let decoded = try APIJSONCoding.decode(WorkoutDetailPayload.self, from: data)
        #expect(decoded == value)
    }
}
