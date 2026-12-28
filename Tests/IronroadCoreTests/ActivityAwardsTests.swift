import Foundation
import Testing
@testable import IronroadCore

@Suite("Activity award identity and titles")
struct ActivityAwardsTests {

    @Test func idsAreStableAndPrefixed() {
        let hevy = ActivityAwards.hevyRecordID(workoutID: "00000000-0000-0000-0000-000000000000", exerciseIndex: 4)
        #expect(hevy == "hevy-00000000-0000-0000-0000-000000000000-4")
        let health = ActivityAwards.healthRecordID(workoutUUID: "8F2B41C0-7E9D-4A65-83BA-1E7C9D05F3A2")
        #expect(health == "health-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2")
        let activity = ActivityAwards.activityID(foundingRecordID: hevy)
        #expect(ActivityAwards.workoutID(foundingActivityID: activity) == "00000000-0000-0000-0000-000000000000")
        for other in ["activity-health-0a", "activity-hevy--3", "activity-hevy-w", "w"] { #expect(ActivityAwards.workoutID(foundingActivityID: other) == nil) }
        #expect(activity == "activity-hevy-00000000-0000-0000-0000-000000000000-4")
        #expect(ActivityAwards.isActivityAwardID(activity))
        #expect(!ActivityAwards.isActivityAwardID("derived-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2"))
        #expect(!DerivedAwards.isDerivedAwardID(activity))
    }

    /// embeddedCardioUsesItsOwnEvidence: a Hevy record never carries the
    /// enclosing session's length as elapsed time.
    @Test func recordEvidenceCarriesOnlyItsOwnFigures() {
        let record = ActivityRecord(
            recordID: "hevy-w-4", source: .hevy, sourceWorkoutID: "w", activity: .rowing,
            windowStart: Date(timeIntervalSince1970: 0), windowEnd: Date(timeIntervalSince1970: 5400),
            windowIsExact: false, occurredAt: Date(timeIntervalSince1970: 5400),
            activeSeconds: 300, elapsedSeconds: nil, distanceMetres: 1000, averageWatts: nil
        )
        let evidence = record.evidence()
        #expect(evidence.activeSeconds == 300)
        #expect(evidence.elapsedSeconds == nil)
        #expect(evidence.distanceMetres == 1000)
        #expect(evidence.source == .hevy)
        #expect(evidence.flexibilityMinutesEarlierToday == 0)
    }

    @Test func everyActivityHasARegisteredTitle() {
        let registered = Set(DisplayCopyRegistry.allDisplayStrings().filter { $0.context == "activities" }.map(\.text))
        for activity in ActivityType.allCases {
            let title = ActivityDisplayCopy.title(for: activity)
            #expect(!title.isEmpty)
            #expect(registered.contains(title), "\(activity) title is not registered")
        }
    }

    @Test func separateActivityMessageIsIngestCopy() {
        let ingest = Set(DisplayCopyRegistry.allDisplayStrings().filter { $0.context == "ingest" }.map(\.text))
        #expect(ingest.contains(IngestCopy.scoredAsSeparateActivity.message))
    }
}
