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

    @Test("A fixture whose end exactly equals its start has no positive duration")
    func zeroDurationIsRejected() {
        // Distinct from the "backwards" case above: this is the boundary of
        // `duration(of:)`'s own `guard seconds > 0`, not a negative result —
        // a plausible captured shape (a workout started and immediately
        // ended) that a `> 0` check must still reject, not merely `>= 0`.
        let zeroDuration = HevyWorkout(
            id: "z",
            startTime: "2026-01-01T00:00:00Z",
            endTime: "2026-01-01T00:00:00Z"
        )
        #expect(throws: FixtureReplay.ReplayError.nonPositiveDuration(id: "z")) {
            try FixtureReplay.duration(of: zeroDuration)
        }
    }

    @Test("A fractional-second capture and a fractional requested end still replay to a whole-second, duration-preserving result")
    func fractionalInputsRoundToWholeSeconds() throws {
        // A real captured shape, not a contrived one: `FixtureCodecTests`
        // already treats "09:00:00.500Z" to "11:15:30.250Z" as realistic,
        // and `HevyTimestamp.parse` accepts fractional seconds by design.
        // The gap between them is 8_129.75s — not a whole number — which
        // Hevy's plain, fractional-free timestamp form cannot carry exactly.
        let fractionalCapture = HevyWorkout(
            id: "fractional",
            startTime: "2026-01-01T09:00:00.500Z",
            endTime: "2026-01-01T11:15:30.250Z"
        )
        let capturedDuration = try FixtureReplay.duration(of: fractionalCapture)
        #expect(capturedDuration == 8_129.75)
        let expectedRoundedDuration: TimeInterval = 8_130

        // A plausible live `end`, e.g. from `Date()`: also fractional, and
        // not a whole number either, so this exercises rounding on both
        // sides of the subtraction independently.
        let end = Date(timeIntervalSince1970: 1_800_000_000.4)
        let expectedEnd = Date(timeIntervalSince1970: 1_800_000_000)

        let rewritten = try FixtureReplay.rewrite(fractionalCapture, endingAt: end, id: "new-id")

        #expect(rewritten.endDate == expectedEnd)
        #expect(rewritten.startDate == expectedEnd.addingTimeInterval(-expectedRoundedDuration))
        #expect(try FixtureReplay.duration(of: rewritten) == expectedRoundedDuration)
    }

    @Test("Every field but id and the two timestamps survives an actual JSON round trip")
    func everyOtherFieldSurvivesAnActualJSONRoundTrip() throws {
        let end = Date(timeIntervalSince1970: 1_800_000_000)
        let rewritten = try FixtureReplay.rewrite(Self.sample, endingAt: end, id: "new-id")

        let original = try jsonObject(for: Self.sample)
        let replayed = try jsonObject(for: rewritten)

        // Catches exactly the gap the field-by-field test above cannot: a
        // field added to `HevyWorkout` after this file was written, which
        // defaults to `nil` and so leaves `rewrite`'s memberwise call
        // compiling unchanged. `HevyWorkout` encodes only present fields
        // (`encodeIfPresent` throughout), so a dropped field's key would be
        // missing here even though `rewrite`'s own hand-written field list
        // can never know to check for a field it doesn't yet know exists.
        #expect(Set(original.keys) == Set(replayed.keys))

        let volatileKeys: Set<String> = ["id", "start_time", "end_time"]
        for key in original.keys where !volatileKeys.contains(key) {
            let originalValue = original[key] as? NSObject
            let replayedValue = replayed[key] as? NSObject
            #expect(
                originalValue == replayedValue,
                "\"\(key)\" changed on replay: \(String(describing: originalValue)) != \(String(describing: replayedValue))"
            )
        }

        // The three excluded keys must actually have changed, so the
        // exclusion above is not silently vacuous — a `rewrite` that (bug)
        // forwarded them unchanged, defeating the entire point of this
        // type, would still pass every assertion before this one.
        #expect(original["id"] as? String != replayed["id"] as? String)
        #expect(original["start_time"] as? String != replayed["start_time"] as? String)
        #expect(original["end_time"] as? String != replayed["end_time"] as? String)
    }

    /// `^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$` — Hevy's plain ISO 8601 form,
    /// with no fractional seconds. `.regularExpression` is used rather than
    /// a Swift regex literal so this test relies only on `NSRegularExpression`
    /// via Foundation, which swift-corelibs-foundation implements on Linux
    /// as well as Darwin.
    private func matchesHevyPlainTimestampForm(_ text: String) -> Bool {
        text.range(of: #"^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$"#, options: .regularExpression) != nil
    }

    /// `workout` encoded via the real `FixtureCodec` — the same encoder that
    /// writes and reads committed fixtures — and decoded back as a plain
    /// JSON object, so `everyOtherFieldSurvivesAnActualJSONRoundTrip`
    /// compares what actually ends up on disk rather than `HevyWorkout`'s
    /// in-memory shape.
    private func jsonObject(for workout: HevyWorkout) throws -> [String: Any] {
        let data = try FixtureCodec.encode(workout)
        let object = try JSONSerialization.jsonObject(with: data)
        guard let dictionary = object as? [String: Any] else {
            Issue.record("Encoded workout did not decode back to a JSON object")
            return [:]
        }
        return dictionary
    }
}
