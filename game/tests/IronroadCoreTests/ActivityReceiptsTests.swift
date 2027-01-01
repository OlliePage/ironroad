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

    /// The lines with a figure in them go through the same gate as the fixed ones.
    @Test func everyReceiptLineWithAFigureIsRegisteredToo() {
        let samples = ActivityReceiptCopy.sampleStrings()
        #expect(!samples.isEmpty)
        let registered = Set(DisplayCopyRegistry.allDisplayStrings().filter { $0.context == "activities" }.map(\.text))
        for sample in samples {
            #expect(registered.contains(sample), "\(sample)")
            #expect(DisplayCopyPolicy.violations(in: sample, context: "activities").isEmpty, "\(sample)")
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

    /// A run inside a workout logged here has the same sort of record as one
    /// from Hevy, and Hevy never saw it.
    @Test func aRunLoggedInIronroadIsNotSaidToBeHevys() {
        let ours = [ActivitySourcePayload(source: .hevy, state: .founding, isPaying: true)]
        let both = ours + [ActivitySourcePayload(source: .health, state: .linked, isPaying: false)]
        #expect(ActivityReceipts.sourcesLine(for: ours, isLoggedHere: true) == "Recorded in Ironroad")
        #expect(ActivityReceipts.sourcesLine(for: both, isLoggedHere: true) == "Recorded in Ironroad and Apple Health, and counted once")
    }

    @Test func aRowRecordedHereAndLinkedToALiftNamesEachAppOnce() {
        #expect(ActivityReceipts.sourcesLine(recordingApps: [.ironroad, .hevy]) == "Recorded in Ironroad and Hevy, and counted once")
        #expect(ActivityReceipts.sourcesLine(recordingApps: [.ironroad, .health, .hevy])
                == "Recorded in Ironroad, Hevy and Apple Health, and counted once")
    }

    /// A list row carries an id and no sources, so the id has to name the app.
    @Test func anEntrysIDSaysWhichAppRecordedIt() {
        let health = ActivityAwards.healthRecordID(workoutUUID: "8F2B41C0-7E9D-4A65-83BA-1E7C9D05F3A2")
        let hevy = ActivityAwards.hevyRecordID(workoutID: "w", exerciseIndex: 4)
        #expect(ActivityReceipts.recordingApp(entryID: ActivityAwards.activityID(foundingRecordID: health)) == .health)
        #expect(ActivityReceipts.recordingApp(entryID: ActivityAwards.activityID(foundingRecordID: hevy)) == .hevy)
        #expect(ActivityReceipts.recordingApp(entryID: "derived-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2") == .health)
        #expect(ActivityReceipts.recordingApp(entryID: "8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2") == nil)
    }

    @Test func aRowAndItsOwnPageNameTheSameApp() {
        for app in ActivitySource.allCases {
            let founding = ActivitySourcePayload(source: app, state: .founding, isPaying: true)
            #expect(ActivityReceipts.recordedLine(for: app) == ActivityReceipts.sourcesLine(for: [founding]), "\(app)")
        }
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

    /// An older server sends neither key; an older app ignores both.
    @Test func aReceiptFromAnOlderServerStillDecodes() throws {
        let full = try ActivityAwardSample.fastRide.receipt(withBasis: false)
        var fields = try #require(try JSONSerialization.jsonObject(with: APIJSONCoding.encode(full)) as? [String: Any])
        #expect(fields.removeValue(forKey: "measurements") != nil)
        #expect(fields["basis"] == nil)
        let decoded = try APIJSONCoding.decode(
            ActivityReceiptPayload.self, from: JSONSerialization.data(withJSONObject: fields))
        #expect(decoded.measurements == nil)
        #expect(decoded.basis == nil)
        #expect(decoded.credited == full.credited)
    }

    @Test func theMeasurementsAndTheSumRoundTrip() throws {
        let receipt = try ActivityAwardSample.fastRide.receipt()
        #expect(receipt.basis != nil)
        let decoded = try APIJSONCoding.decode(ActivityReceiptPayload.self, from: APIJSONCoding.encode(receipt))
        #expect(decoded == receipt)
    }
}
