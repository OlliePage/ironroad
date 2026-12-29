import Foundation
import Testing

@testable import IronroadCore

/// `DiaryLiftMatcher`'s own matching rules, proved with hand-made matchers
/// rather than real movements — replaces the old suite that pinned Core's
/// named-movement statics against the captured Hevy library fixture. Those
/// statics are gone now that the movements themselves come from the content
/// file (`DiaryCatalogue.builtIn.movements`), so a judge test never reads a
/// real movement id or the fixture (the plan's Global Constraints); only
/// `BuiltInContentTests`'s library check still reads the fixture, against
/// the committed content.
@Suite("Diary lift matcher")
struct DiaryLiftMatcherTests {

    @Test("An exact title matches on its own, case-insensitively")
    func exactTitleMatches() {
        let matcher = DiaryLiftMatcher(id: "test", exactTitles: ["Widget Press"], types: ["weight_reps"])
        #expect(matcher.matches(title: "Widget Press", type: "weight_reps", primaryMuscleGroup: nil, isCustom: false))
        #expect(matcher.matches(title: "widget press", type: "weight_reps", primaryMuscleGroup: nil, isCustom: false))
        #expect(!matcher.matches(title: "Other Press", type: "weight_reps", primaryMuscleGroup: nil, isCustom: false))
    }

    @Test("An exact title bypasses noneOf, unlike anyOf and allOf")
    func exactTitleBypassesNoneOf() {
        let matcher = DiaryLiftMatcher(
            id: "test", noneOf: ["assisted"], exactTitles: ["Assisted Pull Up"], types: ["reps_only"])
        #expect(matcher.matches(title: "Assisted Pull Up", type: "reps_only", primaryMuscleGroup: nil, isCustom: false))
    }

    @Test("anyOf matches on any one substring, case-insensitively")
    func anyOfMatchesAnySubstring() {
        let matcher = DiaryLiftMatcher(id: "test", anyOf: ["press", "curl"], types: ["weight_reps"])
        #expect(matcher.matches(title: "Overhead Press", type: "weight_reps", primaryMuscleGroup: nil, isCustom: false))
        #expect(matcher.matches(title: "Bicep Curl", type: "weight_reps", primaryMuscleGroup: nil, isCustom: false))
        #expect(!matcher.matches(title: "Leg Extension", type: "weight_reps", primaryMuscleGroup: nil, isCustom: false))
    }

    @Test("allOf requires every substring, and noneOf excludes a title that would otherwise match")
    func allOfRequiresEveryEntryAndNoneOfExcludes() {
        let matcher = DiaryLiftMatcher(
            id: "test", allOf: ["bench", "barbell"], noneOf: ["incline"], types: ["weight_reps"])
        #expect(matcher.matches(title: "Bench Press (Barbell)", type: "weight_reps", primaryMuscleGroup: nil, isCustom: false))
        #expect(!matcher.matches(title: "Bench Press (Dumbbell)", type: "weight_reps", primaryMuscleGroup: nil, isCustom: false))
        #expect(!matcher.matches(title: "Incline Bench Press (Barbell)", type: "weight_reps", primaryMuscleGroup: nil, isCustom: false))
    }

    @Test("A matcher with neither anyOf nor allOf matches no title unless anyTitle says every title counts")
    func emptyAnyOfAndAllOfMatchNothingWithoutAnyTitle() {
        let closed = DiaryLiftMatcher(id: "test", types: ["weight_reps"])
        #expect(!closed.matches(title: "Anything At All", type: "weight_reps", primaryMuscleGroup: nil, isCustom: false))

        let open = DiaryLiftMatcher(id: "test", noneOf: ["assisted"], anyTitle: true, types: ["reps_only"])
        #expect(open.matches(title: "Anything At All", type: "reps_only", primaryMuscleGroup: nil, isCustom: false))
        #expect(!open.matches(title: "Assisted Pull Up", type: "reps_only", primaryMuscleGroup: nil, isCustom: false))
    }

    @Test("The type must be one of the allowed types, and a nil type never matches")
    func typeMustBeAllowed() {
        let matcher = DiaryLiftMatcher(id: "test", anyOf: ["press"], types: ["weight_reps"])
        #expect(!matcher.matches(title: "Overhead Press", type: "reps_only", primaryMuscleGroup: nil, isCustom: false))
        #expect(!matcher.matches(title: "Overhead Press", type: nil, primaryMuscleGroup: nil, isCustom: false))
    }

    @Test("A primary-muscle allow-list refuses any other muscle, including a nil one")
    func primaryMuscleAllowList() {
        let matcher = DiaryLiftMatcher(
            id: "test", anyOf: ["press"], types: ["weight_reps"], primaryMuscleGroups: ["chest"])
        #expect(matcher.matches(title: "Bench Press", type: "weight_reps", primaryMuscleGroup: "chest", isCustom: false))
        #expect(!matcher.matches(title: "Bench Press", type: "weight_reps", primaryMuscleGroup: "shoulders", isCustom: false))
        #expect(!matcher.matches(title: "Bench Press", type: "weight_reps", primaryMuscleGroup: nil, isCustom: false))
    }

    @Test("An excluded primary muscle refuses a match even with no allow-list")
    func excludedPrimaryMuscleGroup() {
        let matcher = DiaryLiftMatcher(
            id: "test", anyTitle: true, types: ["reps_only"], excludedPrimaryMuscleGroups: ["cardio"])
        #expect(matcher.matches(title: "Burpee", type: "reps_only", primaryMuscleGroup: "full_body", isCustom: false))
        #expect(!matcher.matches(title: "Running in Place", type: "reps_only", primaryMuscleGroup: "cardio", isCustom: false))
    }

    @Test("A custom template never matches, whatever else about it would otherwise qualify")
    func customTemplatesNeverMatch() {
        let matcher = DiaryLiftMatcher(id: "test", exactTitles: ["Widget Press"], anyTitle: true, types: ["weight_reps"])
        #expect(!matcher.matches(title: "Widget Press", type: "weight_reps", primaryMuscleGroup: nil, isCustom: true))
    }

    @Test("matches(_:) reads a set's own title, type, primary muscle and custom flag")
    func matchesReadsSetEvidence() {
        let matcher = DiaryLiftMatcher(id: "test", exactTitles: ["Widget Press"], types: ["weight_reps"])
        let matching = DiarySetEvidence(
            workoutID: "w", startedAt: nil, occurredAt: Date(timeIntervalSince1970: 0),
            exerciseIndex: 0, setIndex: 0, templateID: nil, title: "Widget Press",
            templateType: "weight_reps", primaryMuscleGroup: "chest", isCustom: false, setType: "normal",
            weightKilograms: 10, repetitions: 5, durationSeconds: nil, distanceMetres: nil)
        #expect(matcher.matches(matching))

        let custom = DiarySetEvidence(
            workoutID: "w", startedAt: nil, occurredAt: Date(timeIntervalSince1970: 0),
            exerciseIndex: 0, setIndex: 0, templateID: nil, title: "Widget Press",
            templateType: "weight_reps", primaryMuscleGroup: "chest", isCustom: true, setType: "normal",
            weightKilograms: 10, repetitions: 5, durationSeconds: nil, distanceMetres: nil)
        #expect(!matcher.matches(custom))
    }
}
