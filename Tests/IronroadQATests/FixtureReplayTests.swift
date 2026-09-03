import Foundation
import Testing
import HevyKit

@testable import IronroadQA

@Suite("FixtureReplay")
struct FixtureReplayTests {

    /// A fully populated 65-minute workout, so equality assertions on the
    /// fields `rewrite` must leave untouched compare real, non-nil,
    /// non-empty values rather than two nils that would pass no matter what
    /// `rewrite` actually did.
    private static let sample = HevyWorkout(
        id: "captured-id",
        title: "Push Day",
        routineID: "routine-1",
        description: "Heavy bench, then accessory work.",
        startTime: "2026-01-01T00:00:00Z",
        endTime: "2026-01-01T01:05:00Z",
        updatedAt: "2026-01-01T02:00:00Z",
        createdAt: "2025-12-31T23:00:00Z",
        exercises: [
            HevyExercise(
                title: "Bench Press (Barbell)",
                exerciseTemplateID: "05293BCA",
                sets: [HevySet(type: .normal, weightKg: 100, reps: 5)]
            )
        ]
    )

    /// `sample`'s own captured duration, asserted once here rather than
    /// restated as a bare `3_900` everywhere below, so a typo in the fixture
    /// above cannot silently desynchronise from the literal the other tests
    /// compare against.
    private static let sampleDurationSeconds: TimeInterval = 65 * 60

    @Test("The rewrite keeps the captured duration and ends at the requested instant")
    func rewriteKeepsCapturedDurationAndEndsAtRequestedInstant() throws {
        let end = Date(timeIntervalSince1970: 1_800_000_000)

        let rewritten = try FixtureReplay.rewrite(Self.sample, endingAt: end, id: "new-id")

        #expect(rewritten.endDate == end)
        #expect(rewritten.startDate == end.addingTimeInterval(-Self.sampleDurationSeconds))
        #expect(try FixtureReplay.duration(of: rewritten) == Self.sampleDurationSeconds)
    }

    @Test("The rewrite replaces only the identifier and the two timestamps")
    func rewriteReplacesOnlyIdentifierAndTimestamps() throws {
        let end = Date(timeIntervalSince1970: 1_800_000_000)

        let rewritten = try FixtureReplay.rewrite(Self.sample, endingAt: end, id: "new-id")

        #expect(rewritten.id == "new-id")
        #expect(rewritten.title == Self.sample.title)
        #expect(rewritten.description == Self.sample.description)
        #expect(rewritten.routineID == Self.sample.routineID)
        #expect(rewritten.createdAt == Self.sample.createdAt)
        #expect(rewritten.updatedAt == Self.sample.updatedAt)
        #expect(rewritten.exercises == Self.sample.exercises)
    }

    @Test("Rewritten timestamps are in Hevy's plain ISO 8601 form")
    func rewrittenTimestampsAreInHevyPlainForm() throws {
        let end = Date(timeIntervalSince1970: 1_800_000_000)

        let rewritten = try FixtureReplay.rewrite(Self.sample, endingAt: end, id: "new-id")

        let startTime = try #require(rewritten.startTime)
        let endTime = try #require(rewritten.endTime)
        #expect(matchesHevyPlainTimestampForm(startTime))
        #expect(matchesHevyPlainTimestampForm(endTime))
        #expect(rewritten.startDate != nil)
        #expect(rewritten.endDate != nil)
    }

    @Test("Minted identifiers are lower-case UUIDs and unique")
    func mintedIdentifiersAreLowerCaseUUIDsAndUnique() {
        let first = FixtureReplay.mintID()
        let second = FixtureReplay.mintID()

        #expect(first.count == 36)
        #expect(first == first.lowercased())
        #expect(UUID(uuidString: first) != nil)
        #expect(second.count == 36)
        #expect(second == second.lowercased())
        #expect(UUID(uuidString: second) != nil)
        #expect(first != second)
    }

    @Test("A fixture without parseable timestamps cannot be replayed")
    func fixtureWithoutParseableTimestampsCannotBeReplayed() {
        let unparseable = HevyWorkout(id: "x", startTime: "not a date")
        #expect(throws: FixtureReplay.ReplayError.unparseableTimestamps(id: "x")) {
            try FixtureReplay.duration(of: unparseable)
        }

        let backwards = HevyWorkout(
            id: "y",
            startTime: "2026-01-01T01:00:00Z",
            endTime: "2026-01-01T00:00:00Z"
        )
        #expect(throws: FixtureReplay.ReplayError.nonPositiveDuration(id: "y")) {
            try FixtureReplay.duration(of: backwards)
        }
    }

    /// `^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$` — Hevy's plain ISO 8601 form,
    /// with no fractional seconds. `.regularExpression` is used rather than
    /// a Swift regex literal so this test relies only on `NSRegularExpression`
    /// via Foundation, which swift-corelibs-foundation implements on Linux
    /// as well as Darwin.
    private func matchesHevyPlainTimestampForm(_ text: String) -> Bool {
        text.range(of: #"^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$"#, options: .regularExpression) != nil
    }
}
