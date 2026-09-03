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

    @Test("A sub-half-second captured duration still rounds up to a replayable, positive duration")
    func subSecondCapturedDurationRoundsUpToOneSecond() throws {
        // 0.3s, comfortably below the 0.5s rounding threshold: a plain
        // nearest-rounding `.rounded()` would floor this to zero, producing
        // a replay whose own start_time equals its end_time — a shape
        // `duration(of:)` would itself reject. Not realistic Hevy data, but
        // `rewrite` must never manufacture a shape its own sibling rejects.
        let subSecondCapture = HevyWorkout(
            id: "instant",
            startTime: "2026-01-01T00:00:00.100Z",
            endTime: "2026-01-01T00:00:00.400Z"
        )
        let capturedDuration = try FixtureReplay.duration(of: subSecondCapture)
        // Not an exact-value assertion (fractional-second arithmetic derived
        // from date parsing, not a literal, so binary floating-point
        // representation shouldn't be assumed exact) — only what actually
        // matters here: it is positive and strictly below the threshold that
        // would floor to zero.
        #expect(capturedDuration > 0)
        #expect(capturedDuration < 0.5)

        let end = Date(timeIntervalSince1970: 1_800_000_000)
        let rewritten = try FixtureReplay.rewrite(subSecondCapture, endingAt: end, id: "new-id")

        #expect(rewritten.startTime != rewritten.endTime)
        #expect(try FixtureReplay.duration(of: rewritten) == 1)
    }

    @Test("Every field but id and the two timestamps survives an actual JSON round trip")
    func everyOtherFieldSurvivesAnActualJSONRoundTrip() throws {
        let end = Date(timeIntervalSince1970: 1_800_000_000)
        let rewritten = try FixtureReplay.rewrite(Self.sample, endingAt: end, id: "new-id")

        let original = try jsonObject(for: Self.sample)
        let replayed = try jsonObject(for: rewritten)

        // Pins the wire shape a fully populated `HevyWorkout` encodes today.
        // This, together with the round-trip comparison below, is honestly
        // scoped in `rewrite`'s own doc comment: it proves every field
        // `sample` actually populates survives replay unchanged, and it
        // fails the moment this fixture's encoded key set changes at all —
        // but it cannot notice a field added to `HevyWorkout` and left
        // unpopulated here, since an absent optional encodes to nothing on
        // both sides regardless.
        #expect(Set(original.keys) == Self.expectedHevyWorkoutJSONKeys)
        #expect(Set(original.keys) == Set(replayed.keys))

        // Canonicalised, re-encoded JSON (sorted keys, so structurally equal
        // trees are byte-identical) rather than a per-key `NSObject`
        // comparison: `NSObject` bridging for JSON-decoded values differs
        // between Darwin and swift-corelibs-foundation, and this suite's CI
        // runs the whole target on Linux. Comparing `Data` never touches
        // that bridging at all, and it walks the nested `exercises`
        // array-of-dictionaries correctly without bespoke recursive
        // comparison code.
        let volatileKeys: Set<String> = ["id", "start_time", "end_time"]
        let canonicalOriginal = try canonicalJSON(original, excluding: volatileKeys)
        let canonicalReplayed = try canonicalJSON(replayed, excluding: volatileKeys)
        #expect(canonicalOriginal == canonicalReplayed)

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

    /// The exact set of JSON keys `FixtureCodec.encode` writes for a fully
    /// populated `HevyWorkout` today — `id`, `title`, `description`,
    /// `exercises`, and the four snake-case keys `HevyWorkout.CodingKeys`
    /// renames (`routine_id`, `start_time`, `end_time`, `updated_at`,
    /// `created_at`). A field added to the model, once `sample` above is
    /// updated to populate it as a "fully populated" fixture should be,
    /// changes this set and fails `everyOtherFieldSurvivesAnActualJSONRoundTrip`
    /// immediately — the prompt to update this literal and `rewrite`'s field
    /// list together.
    private static let expectedHevyWorkoutJSONKeys: Set<String> = [
        "id", "title", "description", "exercises",
        "routine_id", "start_time", "end_time", "updated_at", "created_at"
    ]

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

    /// `object` with `excluding` removed, re-encoded through
    /// `JSONSerialization`'s `.sortedKeys` option so two structurally equal
    /// JSON trees always produce byte-identical `Data`. Used instead of a
    /// per-key dynamic-type comparison — see the comment at this helper's
    /// call site for why.
    private func canonicalJSON(_ object: [String: Any], excluding: Set<String>) throws -> Data {
        let filtered = object.filter { !excluding.contains($0.key) }
        return try JSONSerialization.data(withJSONObject: filtered, options: [.sortedKeys])
    }
}
