import Foundation
import Testing

@testable import IronroadCore

@Suite("Strength standards")
struct StrengthStandardsTests {

    // MARK: - Fixtures

    private static let day: Double = 86_400
    private static let firstDay = Date(timeIntervalSince1970: 1_700_000_000)

    private func standard(_ id: String) -> StrengthStandardDefinition {
        // swiftlint:disable:next force_unwrapping
        StrengthStandardsRegistry.standards.first { $0.id == id }!
    }

    private func observation(
        workoutID: String = "w1",
        endedAt: Date = StrengthStandardsTests.firstDay,
        exerciseIndex: Int = 0,
        setIndex: Int = 0,
        templateID: String = "t1",
        templateTitle: String = "t1",
        weight: Double? = 100,
        repetitions: Double? = 5,
        setType: String = "normal"
    ) -> StrengthStandardObservation {
        StrengthStandardObservation(
            workoutID: workoutID,
            endedAt: endedAt,
            exerciseIndex: exerciseIndex,
            setIndex: setIndex,
            templateID: templateID,
            templateTitle: templateTitle,
            weightKilograms: weight,
            repetitions: repetitions,
            setType: setType
        )
    }

    private func configured(_ kilograms: Double) -> (Date) -> BodyMassReading? {
        { _ in BodyMassReading(kilograms: kilograms, measuredAt: nil, source: .configured) }
    }

    // MARK: - Registry

    @Test("The registry holds the spec's five standards, in spec order, with the spec's numbers")
    func registryShapeAndOrder() {
        let ids = StrengthStandardsRegistry.standards.map(\.id)
        #expect(ids == ["bench-press", "overhead-press", "squat", "deadlift", "pull-up"])

        #expect(standard("bench-press").requirement == .bodyMassRatio(1.0))
        #expect(standard("bench-press").skill == .chest)
        #expect(standard("overhead-press").requirement == .bodyMassRatio(1.0))
        #expect(standard("overhead-press").skill == .shoulders)
        #expect(standard("squat").requirement == .bodyMassRatio(1.5))
        #expect(standard("squat").skill == .quads)
        #expect(standard("deadlift").requirement == .bodyMassRatio(2.0))
        #expect(standard("deadlift").skill == .back)
        #expect(standard("pull-up").requirement == .repetitions(10))
        #expect(standard("pull-up").skill == .back)
    }

    @Test("Default constants are the spec's numbers")
    func defaultConstants() {
        #expect(StrengthStandardsConstants.default.minimumRepetitions == 2)
        #expect(StrengthStandardsConstants.default.bodyMassStaleAfterDays == 14)
    }

    // MARK: - Matcher: bench press

    @Test(
        "The bench press matcher separates the barbell lift from its variants and custom entries",
        arguments: [
            ("Bench Press (Barbell)", "weight_reps", "chest", false, true),
            ("Incline Bench Press (Barbell)", "weight_reps", "chest", false, false),
            ("Decline Bench Press (Barbell)", "weight_reps", "chest", false, false),
            ("Close Grip Bench Press (Barbell)", "weight_reps", "chest", false, false),
            ("Bench Press (Dumbbell)", "weight_reps", "chest", false, false),
            ("Bench Press (Barbell)", "weight_reps", "chest", true, false),
            ("Bench Press (Barbell)", "reps_only", "chest", false, false),
            ("Bench Press (Barbell)", "weight_reps", "shoulders", false, false)
        ]
    )
    func benchPressMatcher(
        title: String, type: String, group: String, isCustom: Bool, expected: Bool
    ) {
        let matches = standard("bench-press").matcher.matches(
            title: title, type: type, primaryMuscleGroup: group, isCustom: isCustom
        )
        #expect(matches == expected)
    }

    // MARK: - Matcher: overhead press

    @Test(
        "The overhead press matcher accepts either wording and excludes seated/push-press variants",
        arguments: [
            ("Overhead Press (Barbell)", true),
            ("Military Press (Barbell)", true),
            ("Seated Overhead Press (Barbell)", false),
            ("Push Press (Barbell)", false),
            ("Overhead Press (Dumbbell)", false)
        ]
    )
    func overheadPressMatcher(title: String, expected: Bool) {
        let matches = standard("overhead-press").matcher.matches(
            title: title, type: "weight_reps", primaryMuscleGroup: "shoulders", isCustom: false
        )
        #expect(matches == expected)
    }

    // MARK: - Matcher: squat

    @Test(
        "The squat matcher excludes every named variant",
        arguments: [
            ("Squat (Barbell)", true),
            ("Front Squat (Barbell)", false),
            ("Box Squat (Barbell)", false),
            ("Pause Squat (Barbell)", false),
            ("Hack Squat (Barbell)", false),
            ("Split Squat (Barbell)", false),
            ("Bulgarian Split Squat (Barbell)", false),
            ("Goblet Squat (Barbell)", false),
            ("Zercher Squat (Barbell)", false)
        ]
    )
    func squatMatcher(title: String, expected: Bool) {
        let matches = standard("squat").matcher.matches(
            title: title, type: "weight_reps", primaryMuscleGroup: "quadriceps", isCustom: false
        )
        #expect(matches == expected)
    }

    // MARK: - Matcher: deadlift

    @Test(
        "The deadlift matcher accepts any of its primary groups and excludes every named variant",
        arguments: [
            ("Deadlift (Barbell)", "glutes", true),
            ("Deadlift (Barbell)", "lower_back", true),
            ("Deadlift (Barbell)", "hamstrings", true),
            ("Romanian Deadlift (Barbell)", "hamstrings", false),
            ("Stiff Leg Deadlift (Barbell)", "hamstrings", false),
            ("Sumo Deadlift (Barbell)", "lower_back", false),
            ("Deficit Deadlift (Barbell)", "lower_back", false),
            ("Trap Bar Deadlift", "lower_back", false),
            ("Hex Bar Deadlift", "lower_back", false),
            ("Single Leg Deadlift (Barbell)", "hamstrings", false),
            ("RDL (Barbell)", "hamstrings", false)
        ]
    )
    func deadliftMatcher(title: String, group: String, expected: Bool) {
        let matches = standard("deadlift").matcher.matches(
            title: title, type: "weight_reps", primaryMuscleGroup: group, isCustom: false
        )
        #expect(matches == expected)
    }

    // MARK: - Matcher: pull-up

    @Test(
        "The pull-up matcher accepts any spelling and excludes assisted, weighted and chin-up variants",
        arguments: [
            ("Pull Up", true),
            ("Pull-up", true),
            ("Pullup", true),
            ("Chin Up", false),
            ("Assisted Pull Up", false),
            ("Weighted Pull Up", false),
            ("Band Assisted Pull Up", false),
            ("Machine Pull Up", false),
            ("Negative Pull Up", false)
        ]
    )
    func pullUpMatcher(title: String, expected: Bool) {
        let matches = standard("pull-up").matcher.matches(
            title: title, type: "bodyweight_reps", primaryMuscleGroup: "lats", isCustom: false
        )
        #expect(matches == expected)
    }

    @Test("templateIDs collects every matched id and ignores the rest")
    func templateIDsFiltersTheLibrary() {
        let library: [(id: String, title: String, type: String?, primaryMuscleGroup: String?, isCustom: Bool)] = [
            (id: "a", title: "Bench Press (Barbell)", type: "weight_reps", primaryMuscleGroup: "chest", isCustom: false),
            (id: "b", title: "Incline Bench Press (Barbell)", type: "weight_reps", primaryMuscleGroup: "chest", isCustom: false),
            (id: "c", title: "Bench Press (Barbell)", type: "weight_reps", primaryMuscleGroup: "chest", isCustom: true)
        ]
        let ids = StrengthStandards.templateIDs(for: standard("bench-press"), templates: library)
        #expect(ids == ["a"])
    }

    // MARK: - Matcher: the owner's captured Hevy library

    /// A minimal decode of `qa/fixtures/exercise-templates.json`'s rows: the
    /// same five fields production reads back from the `exercise_template`
    /// cache. Test-only: production code must never read this fixture.
    private struct FixtureRow: Decodable {
        let id: String
        let title: String
        let type: String?
        let primaryMuscleGroup: String?
        let isCustom: Bool

        enum CodingKeys: String, CodingKey {
            case id, title, type
            case primaryMuscleGroup = "primary_muscle_group"
            case isCustom = "is_custom"
        }
    }

    private static let fixtureURL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()   // IronroadCoreTests
        .deletingLastPathComponent()   // Tests
        .deletingLastPathComponent()   // repository root
        .appendingPathComponent("qa", isDirectory: true)
        .appendingPathComponent("fixtures", isDirectory: true)
        .appendingPathComponent("exercise-templates.json", isDirectory: false)

    // The Linux CI image copies only Sources and Tests (Dockerfile), so the
    // library test runs where the fixture exists and is skipped there, as
    // `CommittedFixturesTests` is, rather than failing for want of a file.
    static var fixtureExists: Bool {
        FileManager.default.fileExists(atPath: fixtureURL.path)
    }

    private static func capturedLibrary() throws -> [FixtureRow] {
        try JSONDecoder().decode([FixtureRow].self, from: Data(contentsOf: fixtureURL))
    }

    /// The matcher tables above pair titles with the muscle groups their
    /// author expected; Hevy's own library files `Deadlift (Barbell)` under
    /// `glutes`, which no pair tried, so the 2× deadlift could never be
    /// awarded while every one of them passed. Each row names the templates
    /// a standard counts and the library lookalikes it must turn away.
    @Test(
        "Each standard accepts exactly its own lift from the owner's captured Hevy library",
        .enabled(if: StrengthStandardsTests.fixtureExists,
                 "qa/fixtures/exercise-templates.json is not present in this checkout (the Linux CI image copies Sources and Tests only)"),
        arguments: [
            (
                "bench-press",
                ["Bench Press (Barbell)"],
                [
                    "Bench Press - Wide Grip (Barbell)", "Feet Up Bench Press (Barbell)",
                    "Bench Press - Close Grip (Barbell)", "Incline Bench Press (Barbell)",
                    "Decline Bench Press (Barbell)", "Bench Press (Dumbbell)",
                    "Bench Press (Smith Machine)", "Bench Press (Cable)"
                ]
            ),
            (
                "overhead-press",
                ["Overhead Press (Barbell)", "Standing Military Press (Barbell)"],
                [
                    "Seated Overhead Press (Barbell)", "Push Press",
                    "Overhead Press (Dumbbell)", "Overhead Press (Smith Machine)"
                ]
            ),
            (
                "squat",
                ["Squat (Barbell)"],
                [
                    "Sumo Squat (Barbell)", "Box Squat (Barbell)", "Pause Squat (Barbell)",
                    "Bulgarian Split Squat (Barbell)", "Front Squat", "Full Squat",
                    "Overhead Squat", "Zercher Squat", "Squat (Smith Machine)"
                ]
            ),
            (
                "deadlift",
                ["Deadlift (Barbell)"],
                [
                    "Romanian Deadlift (Barbell)", "Sumo Deadlift", "Deadlift (Trap bar)",
                    "Single Leg Romanian Deadlift (Barbell)", "Straight Leg Deadlift",
                    "Deadlift High Pull", "Clean Pull", "Deadlift (Dumbbell)",
                    "Deadlift (Smith Machine)"
                ]
            ),
            (
                "pull-up",
                ["Pull Up"],
                [
                    "Kipping Pull Up", "Scapular Pull Ups", "Wide Pull Up", "Ring Pull Up",
                    "Sternum Pull up (Gironda)", "Chin Up", "Pull Up (Assisted)",
                    "Pull Up (Band)", "Pull Up (Weighted)", "Negative Pull Up"
                ]
            )
        ] as [(String, [String], [String])]
    )
    func matchersAgainstTheCapturedLibrary(id: String, accepted: [String], turnedAway: [String]) throws {
        let library = try Self.capturedLibrary()
        let matchedIDs = StrengthStandards.templateIDs(
            for: standard(id),
            templates: library.map {
                (id: $0.id, title: $0.title, type: $0.type,
                 primaryMuscleGroup: $0.primaryMuscleGroup, isCustom: $0.isCustom)
            }
        )
        // Sorted titles rather than a set, so two templates sharing a title
        // cannot hide an over-match behind one name.
        let matchedTitles = library.filter { matchedIDs.contains($0.id) }.map(\.title).sorted()
        #expect(matchedTitles == accepted.sorted())

        // Every lookalike named here really is in the library, so its
        // absence from the matched set above is a rejection, not a typo.
        let libraryTitles = Set(library.map(\.title))
        #expect(Set(turnedAway).subtracting(libraryTitles).isEmpty)
    }

    // MARK: - Ratio standards: singles, timing, body mass by date

    @Test("A single never qualifies a ratio standard, however heavy")
    func singleNeverQualifies() {
        let payload = StrengthStandards.evaluate(
            standard("bench-press"),
            observations: [observation(weight: 200, repetitions: 1)],
            bodyMass: configured(80)
        )
        #expect(payload.achieved == false)
        #expect(payload.progress == 0)
        #expect(payload.bestLift == nil)
    }

    @Test("The first qualifying set in time wins; a later, heavier set does not move achievedAt")
    func firstQualifyingSetWins() {
        let early = StrengthStandardsTests.firstDay
        let later = early.addingTimeInterval(30 * StrengthStandardsTests.day)
        let payload = StrengthStandards.evaluate(
            standard("bench-press"),
            observations: [
                observation(workoutID: "w1", endedAt: early, weight: 80, repetitions: 5),
                observation(workoutID: "w2", endedAt: later, weight: 120, repetitions: 5)
            ],
            bodyMass: configured(70)
        )
        #expect(payload.achieved)
        #expect(payload.achievedAt == early)
        #expect(payload.qualifyingLift?.workoutID == "w1")
        // The best lift can still move on to the later, heavier set.
        #expect(payload.bestLift?.workoutID == "w2")
    }

    @Test("Ties within a workout are broken by exercise index then set index")
    func tieBreakWithinAWorkout() {
        // Both sets qualify on their own; only the earlier exercise index
        // should be reported as the qualifying lift, whichever order the
        // store handed the observations in.
        let payload = StrengthStandards.evaluate(
            standard("bench-press"),
            observations: [
                observation(workoutID: "w1", exerciseIndex: 1, setIndex: 0, templateID: "later", weight: 90, repetitions: 5),
                observation(workoutID: "w1", exerciseIndex: 0, setIndex: 0, templateID: "earlier", weight: 80, repetitions: 5)
            ],
            bodyMass: configured(70)
        )
        #expect(payload.achieved)
        #expect(payload.qualifyingLift?.templateID == "earlier")
    }

    @Test("Body mass is looked up by the set's own date, never today's")
    func bodyMassLookedUpByDate() {
        let early = StrengthStandardsTests.firstDay
        let later = early.addingTimeInterval(30 * StrengthStandardsTests.day)
        // e1RM of 70kg×5 reps: enough against the earlier, lighter 70kg mass
        // (ratio 1.0) but not against today's heavier 90kg mass.
        func massByDate(_ date: Date) -> BodyMassReading? {
            if date == early {
                return BodyMassReading(kilograms: 70, measuredAt: nil, source: .configured)
            }
            return BodyMassReading(kilograms: 90, measuredAt: nil, source: .configured)
        }
        let payload = StrengthStandards.evaluate(
            standard("bench-press"),
            observations: [observation(endedAt: early, weight: 70, repetitions: 5)],
            bodyMass: massByDate
        )
        #expect(payload.achieved)
        #expect(payload.qualifyingLift?.bodyMassKilograms == 70)
    }

    @Test("Repetitions exactly at the minimum qualify a ratio standard")
    func exactlyMinimumRepetitionsQualifies() {
        let payload = StrengthStandards.evaluate(
            standard("bench-press"),
            observations: [
                observation(weight: 200, repetitions: StrengthStandardsConstants.default.minimumRepetitions)
            ],
            bodyMass: configured(80)
        )
        #expect(payload.achieved)
    }

    @Test("An assisted pull-up set with negative weight does not qualify")
    func assistedPullUpDoesNotQualify() {
        let payload = StrengthStandards.evaluate(
            standard("pull-up"),
            observations: [observation(weight: -20, repetitions: 10)],
            bodyMass: { _ in nil }
        )
        #expect(payload.achieved == false)
    }

    // MARK: - Qualifying set types

    @Test("A warm-up set of ten pull-ups does not achieve the pull-up standard")
    func warmupSetDoesNotAchievePullUp() {
        let payload = StrengthStandards.evaluate(
            standard("pull-up"),
            observations: [observation(weight: nil, repetitions: 10, setType: "warmup")],
            bodyMass: { _ in nil }
        )
        #expect(payload.achieved == false)
        #expect(payload.progress == 0)
    }

    @Test("An unrecognised set type does not qualify")
    func unrecognisedSetTypeDoesNotQualify() {
        let payload = StrengthStandards.evaluate(
            standard("pull-up"),
            observations: [observation(weight: nil, repetitions: 10, setType: "myorep")],
            bodyMass: { _ in nil }
        )
        #expect(payload.achieved == false)
    }

    @Test("A dropset qualifies")
    func dropsetQualifies() {
        let payload = StrengthStandards.evaluate(
            standard("pull-up"),
            observations: [observation(weight: nil, repetitions: 10, setType: "dropset")],
            bodyMass: { _ in nil }
        )
        #expect(payload.achieved)
    }

    // MARK: - Verified / stale body mass

    @Test("A stale measured body mass still shows the standard as achieved, but not awarded")
    func staleMeasuredMassIsUnverified() {
        let liftDate = StrengthStandardsTests.firstDay
        let measuredAt = liftDate.addingTimeInterval(-20 * StrengthStandardsTests.day)
        let payload = StrengthStandards.evaluate(
            standard("bench-press"),
            observations: [observation(endedAt: liftDate, weight: 80, repetitions: 5)],
            bodyMass: { _ in BodyMassReading(kilograms: 70, measuredAt: measuredAt, source: .measured) }
        )
        #expect(payload.achieved)
        #expect(payload.verified == false)
        #expect(payload.awarded == false)
        #expect(payload.bodyMassSource == "measured")
    }

    @Test("The payload's awarded count reflects the achieved-but-unverified distinction")
    func standardsPayloadCountsAwarded() {
        let liftDate = StrengthStandardsTests.firstDay
        let measuredAt = liftDate.addingTimeInterval(-20 * StrengthStandardsTests.day)
        let staleAward = StrengthStandards.evaluate(
            standard("bench-press"),
            observations: [observation(endedAt: liftDate, weight: 80, repetitions: 5)],
            bodyMass: { _ in BodyMassReading(kilograms: 70, measuredAt: measuredAt, source: .measured) }
        )
        let freshAward = StrengthStandards.evaluate(
            standard("squat"),
            observations: [observation(weight: 80, repetitions: 5)],
            bodyMass: configured(50)
        )
        let payload = StrengthStandardsPayload(standards: [staleAward, freshAward])
        #expect(payload.achieved == 2)
        #expect(payload.awarded == 1)
    }

    @Test("A fresh measured body mass is verified and awarded")
    func freshMeasuredMassIsVerified() {
        let liftDate = StrengthStandardsTests.firstDay
        let measuredAt = liftDate.addingTimeInterval(-5 * StrengthStandardsTests.day)
        let payload = StrengthStandards.evaluate(
            standard("bench-press"),
            observations: [observation(endedAt: liftDate, weight: 80, repetitions: 5)],
            bodyMass: { _ in BodyMassReading(kilograms: 70, measuredAt: measuredAt, source: .measured) }
        )
        #expect(payload.achieved)
        #expect(payload.verified)
        #expect(payload.awarded)
    }

    @Test("Exactly bodyMassStaleAfterDays old is still verified")
    func exactlyStaleBoundaryIsVerified() {
        let liftDate = StrengthStandardsTests.firstDay
        let measuredAt = liftDate.addingTimeInterval(
            -StrengthStandardsConstants.default.bodyMassStaleAfterDays * StrengthStandardsTests.day
        )
        let payload = StrengthStandards.evaluate(
            standard("bench-press"),
            observations: [observation(endedAt: liftDate, weight: 80, repetitions: 5)],
            bodyMass: { _ in BodyMassReading(kilograms: 70, measuredAt: measuredAt, source: .measured) }
        )
        #expect(payload.verified)
    }

    @Test("bodyMassStaleAfterDays plus one second is unverified")
    func oneSecondPastStaleBoundaryIsUnverified() {
        let liftDate = StrengthStandardsTests.firstDay
        let measuredAt = liftDate.addingTimeInterval(
            -(StrengthStandardsConstants.default.bodyMassStaleAfterDays * StrengthStandardsTests.day + 1)
        )
        let payload = StrengthStandards.evaluate(
            standard("bench-press"),
            observations: [observation(endedAt: liftDate, weight: 80, repetitions: 5)],
            bodyMass: { _ in BodyMassReading(kilograms: 70, measuredAt: measuredAt, source: .measured) }
        )
        #expect(payload.verified == false)
    }

    @Test("A measured reading taken after the lift cannot verify it")
    func readingMeasuredAfterTheLiftIsUnverified() {
        let liftDate = StrengthStandardsTests.firstDay
        let measuredAt = liftDate.addingTimeInterval(StrengthStandardsTests.day)
        let payload = StrengthStandards.evaluate(
            standard("bench-press"),
            observations: [observation(endedAt: liftDate, weight: 80, repetitions: 5)],
            bodyMass: { _ in BodyMassReading(kilograms: 70, measuredAt: measuredAt, source: .measured) }
        )
        #expect(payload.achieved)
        #expect(payload.verified == false)
        #expect(payload.awarded == false)
    }

    @Test("A configured body mass is always verified and awarded, however deep in the past it stands in for")
    func configuredMassIsAlwaysVerified() {
        let payload = StrengthStandards.evaluate(
            standard("bench-press"),
            observations: [observation(weight: 80, repetitions: 5)],
            bodyMass: configured(70)
        )
        #expect(payload.achieved)
        #expect(payload.verified)
        #expect(payload.awarded)
        #expect(payload.bodyMassSource == "configured")
    }

    // MARK: - Progress

    @Test("An unachieved standard still reports progress towards it")
    func progressForUnachievedStandard() throws {
        let payload = StrengthStandards.evaluate(
            standard("squat"),
            observations: [observation(weight: 100, repetitions: 5)],
            bodyMass: configured(100)
        )
        let e1RM = try LiftingXP.estimatedOneRepMax(weightKilograms: 100, repetitions: 5)
        #expect(payload.achieved == false)
        #expect(abs(payload.progress - e1RM / 150) < 1e-9)
        #expect(payload.bestLift != nil)
    }

    @Test("Progress is not capped and may exceed 1")
    func progressCanExceedOne() {
        let payload = StrengthStandards.evaluate(
            standard("bench-press"),
            observations: [observation(weight: 200, repetitions: 5)],
            bodyMass: configured(50)
        )
        #expect(payload.achieved)
        #expect(payload.progress > 1)
    }

    // MARK: - Pull-ups

    @Test(
        "Pull-ups qualify with no weight or zero weight, but not with any added weight",
        arguments: [(nil, true), (0.0, true), (5.0, false)] as [(Double?, Bool)]
    )
    func pullUpWeightRules(weight: Double?, expected: Bool) {
        let payload = StrengthStandards.evaluate(
            standard("pull-up"),
            observations: [observation(weight: weight, repetitions: 10)],
            bodyMass: configured(80)
        )
        #expect(payload.achieved == expected)
    }

    @Test("Pull-up progress is repetitions over ten and needs no body mass")
    func pullUpProgress() {
        let payload = StrengthStandards.evaluate(
            standard("pull-up"),
            observations: [observation(weight: nil, repetitions: 6)],
            bodyMass: { _ in nil }
        )
        #expect(payload.achieved == false)
        #expect(payload.progress == 0.6)
        #expect(payload.bodyMassSource == nil)
        #expect(payload.bestLift?.estimatedOneRepMaxKilograms == nil)
        #expect(payload.bestLift?.bodyMassKilograms == nil)
    }

    @Test("Ten strict pull-ups is achieved and reports its requirement text")
    func pullUpAchieved() {
        let payload = StrengthStandards.evaluate(
            standard("pull-up"),
            observations: [observation(weight: nil, repetitions: 10)],
            bodyMass: { _ in nil }
        )
        #expect(payload.achieved)
        #expect(payload.requirement == "10 repetitions")
        #expect(payload.repetitions == 10)
        #expect(payload.ratio == nil)
    }

    // MARK: - Sanitising

    @Test("Non-finite repetitions are skipped", arguments: [Double.nan, .infinity, -.infinity, 0, -5])
    func nonFiniteOrNonPositiveRepetitionsSkipped(value: Double) {
        let payload = StrengthStandards.evaluate(
            standard("bench-press"),
            observations: [observation(weight: 80, repetitions: value)],
            bodyMass: configured(70)
        )
        #expect(payload.achieved == false)
        #expect(payload.progress == 0)
    }

    @Test("Non-finite or non-positive weight is skipped for a ratio standard", arguments: [Double.nan, .infinity, -.infinity, 0, -10])
    func nonFiniteOrNonPositiveWeightSkipped(value: Double) {
        let payload = StrengthStandards.evaluate(
            standard("bench-press"),
            observations: [observation(weight: value, repetitions: 5)],
            bodyMass: configured(70)
        )
        #expect(payload.achieved == false)
        #expect(payload.progress == 0)
    }

    @Test("A nil body mass for a set's date means that set cannot qualify")
    func nilBodyMassSkipsTheSet() {
        let payload = StrengthStandards.evaluate(
            standard("bench-press"),
            observations: [observation(weight: 80, repetitions: 5)],
            bodyMass: { _ in nil }
        )
        #expect(payload.achieved == false)
        #expect(payload.progress == 0)
        #expect(payload.bodyMassSource == nil)
    }

    // MARK: - Requirement text

    @Test(
        "Requirement text matches the spec's wording for every standard",
        arguments: [
            ("bench-press", "1.0 × body mass"),
            ("overhead-press", "1.0 × body mass"),
            ("squat", "1.5 × body mass"),
            ("deadlift", "2.0 × body mass"),
            ("pull-up", "10 repetitions")
        ]
    )
    func requirementText(id: String, expected: String) {
        let payload = StrengthStandards.evaluate(
            standard(id),
            observations: [],
            bodyMass: { _ in nil }
        )
        #expect(payload.requirement == expected)
    }

    @Test("Requirement text falls back to a plain description rather than trapping on a non-finite count")
    func requirementTextGuardsNonFiniteRepetitions() {
        let oddball = StrengthStandardDefinition(
            id: "oddball",
            title: "Oddball",
            requirement: .repetitions(.nan),
            matcher: standard("pull-up").matcher,
            skill: .back
        )
        let payload = StrengthStandards.evaluate(
            oddball,
            observations: [],
            bodyMass: { _ in nil }
        )
        #expect(payload.requirement == "a bodyweight repetition standard")
    }

    // MARK: - Wire format

    @Test("The payload round-trips through JSON")
    func jsonRoundTrip() throws {
        let payload = StrengthStandards.evaluate(
            standard("bench-press"),
            observations: [
                observation(templateID: "bench", templateTitle: "Bench Press (Barbell)", weight: 80, repetitions: 5)
            ],
            matchedTemplateIDs: ["bench"],
            bodyMass: configured(70)
        )

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        let data = try encoder.encode(payload)
        let decoded = try decoder.decode(StrengthStandardPayload.self, from: data)
        #expect(decoded == payload)
        #expect(decoded.matchedTemplateIDs == ["bench"])
    }

    @Test("StrengthStandardsPayload.achieved counts the achieved standards")
    func standardsPayloadCountsAchieved() {
        let achieved = StrengthStandards.evaluate(
            standard("bench-press"),
            observations: [observation(weight: 80, repetitions: 5)],
            bodyMass: configured(70)
        )
        let unachieved = StrengthStandards.evaluate(
            standard("squat"),
            observations: [],
            bodyMass: configured(70)
        )
        let payload = StrengthStandardsPayload(standards: [achieved, unachieved])
        #expect(payload.achieved == 1)
        #expect(payload.standards.count == 2)
    }
}
