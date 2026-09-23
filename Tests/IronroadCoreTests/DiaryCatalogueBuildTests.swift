import Foundation
import Testing

@testable import IronroadCore

/// The runtime `DiaryCatalogue`: `DiaryCheckKind.requirement(for:movements:)`
/// row by row, and the catalogue `init` builds around it. Small hand-built
/// documents only, the same rule as `ContentCheckerTests`.
@Suite("Diary catalogue, built from a content document")
struct DiaryCatalogueBuildTests {

    // MARK: - Requirement mapping, one case per check kind

    private static let m1 = DiaryLiftMatcher(id: "m1", allOf: ["m1"], types: ["weight_reps"])
    private static let m2 = DiaryLiftMatcher(id: "m2", allOf: ["m2"], types: ["weight_reps"])
    private static let m3 = DiaryLiftMatcher(id: "m3", allOf: ["m3"], types: ["weight_reps"])
    private static let matchers: [String: DiaryLiftMatcher] = ["m1": m1, "m2": m2, "m3": m3]

    private static func row(
        checkKind: String, movement: String? = nil, movements: String? = nil, activities: String? = nil,
        count: Int? = nil, repetitions: Double? = nil, bodyMassRatio: Double? = nil, kilograms: Double? = nil,
        metres: Double? = nil, seconds: Double? = nil, minutes: Double? = nil, windowHours: Double? = nil,
        weeks: Int? = nil
    ) -> DiaryTaskRow {
        DiaryTaskRow(id: "road.easy.x", diaryID: "road", tier: "easy", position: 1, text: "Text.",
                     checkKind: checkKind, movement: movement, movements: movements, activities: activities,
                     count: count, repetitions: repetitions, bodyMassRatio: bodyMassRatio, kilograms: kilograms,
                     metres: metres, seconds: seconds, minutes: minutes, windowHours: windowHours, weeks: weeks)
    }

    @Test("Each of the 22 check kinds builds the requirement its row and numbers describe")
    func requirementMapping() {
        let cases: [(DiaryCheckKind, DiaryTaskRow, DiaryRequirement)] = [
            (.logLift, Self.row(checkKind: "log_lift", movement: "m1"), .logLift(Self.m1)),
            (.distinctLifts, Self.row(checkKind: "distinct_lifts", movement: "m1", count: 5),
             .distinctLifts(Self.m1, count: 5)),
            (.repsInOneSet, Self.row(checkKind: "reps_in_one_set", movement: "m1", repetitions: 10),
             .repetitionsInSet(Self.m1, repetitions: 10)),
            (.loadForReps, Self.row(checkKind: "load_for_reps", movement: "m1", repetitions: 5, bodyMassRatio: 0.75),
             .loadForRepetitions(Self.m1, bodyMassRatio: 0.75, repetitions: 5)),
            (.addedLoadForReps, Self.row(checkKind: "added_load_for_reps", movement: "m1", repetitions: 5, bodyMassRatio: 0.25),
             .addedLoadForRepetitions(Self.m1, bodyMassRatio: 0.25, repetitions: 5)),
            (.estimatedMax, Self.row(checkKind: "estimated_max", movement: "m1", bodyMassRatio: 1.25),
             .estimatedMax(Self.m1, bodyMassRatio: 1.25)),
            (.estimatedTotal, Self.row(checkKind: "estimated_total", movements: "m1|m2|m3", bodyMassRatio: 5),
             .estimatedTotal([Self.m1, Self.m2, Self.m3], bodyMassRatio: 5)),
            (.hold, Self.row(checkKind: "hold", movement: "m1", seconds: 30), .holdSeconds(Self.m1, seconds: 30)),
            (.volumeInOneSitting, Self.row(checkKind: "volume_in_one_sitting", movement: "m1", kilograms: 5_000),
             .volumeInSitting(Self.m1, kilograms: 5_000)),
            (.totalVolume, Self.row(checkKind: "total_volume", movement: "m1", kilograms: 250_000),
             .lifetimeVolume(Self.m1, kilograms: 250_000)),
            (.totalReps, Self.row(checkKind: "total_reps", movement: "m1", repetitions: 1_000),
             .lifetimeRepetitions(Self.m1, repetitions: 1_000)),
            (.logActivity, Self.row(checkKind: "log_activity", activities: "running|walking"),
             .logOuting(Set([.running, .walking]))),
            (.logEachActivity, Self.row(checkKind: "log_each_activity", activities: "swimming|rowing|paddling"),
             .logEachOuting([Set([.swimming]), Set([.rowing]), Set([.paddling])])),
            (.activityDistance, Self.row(checkKind: "activity_distance", activities: "running", metres: 5_000),
             .outingDistance(Set([.running]), metres: 5_000)),
            (.activityPace, Self.row(checkKind: "activity_pace", activities: "running", metres: 5_000, minutes: 25),
             .outingPace(Set([.running]), metres: 5_000, seconds: 1_500)),
            (.activityDuration, Self.row(checkKind: "activity_duration", activities: "yoga", minutes: 10),
             .outingDuration(Set([.yoga]), seconds: 600)),
            (.activityClimb, Self.row(checkKind: "activity_climb", activities: "hiking", metres: 100),
             .outingAscent(Set([.hiking]), metres: 100)),
            (.totalDistance, Self.row(checkKind: "total_distance", activities: "running|walking|hiking", metres: 25_000),
             .totalDistance(Set([.running, .walking, .hiking]), metres: 25_000)),
            (.totalDuration, Self.row(checkKind: "total_duration", activities: "yoga|pilates", minutes: 120),
             .totalDuration(Set([.yoga, .pilates]), seconds: 7_200)),
            (.totalClimb, Self.row(checkKind: "total_climb", activities: "hiking", metres: 500),
             .totalAscent(Set([.hiking]), metres: 500)),
            (.climbWithin, Self.row(checkKind: "climb_within", activities: "hiking", metres: 3_064, windowHours: 24),
             .ascentWithin(Set([.hiking]), metres: 3_064, windowSeconds: 86_400)),
            (.weeksInARow, Self.row(checkKind: "weeks_in_a_row", activities: "yoga", minutes: 10, weeks: 12),
             .weeksInARow(Set([.yoga]), weeks: 12, minimumSecondsPerWeek: 600))
        ]
        #expect(cases.count == DiaryCheckKind.allCases.count)
        for (kind, row, expected) in cases {
            #expect(kind.requirement(for: row, movements: Self.matchers) == expected, "\(kind.rawValue)")
        }
    }

    // MARK: - Building the catalogue itself

    private static func diary(id: String, position: Int) -> DiaryRow {
        DiaryRow(id: id, position: position, name: id.capitalized, motto: "Keep moving forward.", icon: "road")
    }

    private static func movement(id: String = "press") -> MovementRow {
        MovementRow(id: id, types: "weight_reps", allOf: "press")
    }

    private static func task(id: String, diaryID: String, tier: String, position: Int) -> DiaryTaskRow {
        DiaryTaskRow(id: id, diaryID: diaryID, tier: tier, position: position,
                     text: "Log a working set of the press.", checkKind: "log_lift", movement: "press")
    }

    @Test("Diaries sort by position then id; tasks sort by diary position, tier, position then id")
    func ordering() throws {
        let document = ContentDocument(
            diaries: [Self.diary(id: "water", position: 2), Self.diary(id: "barbell", position: 1)],
            movements: [Self.movement()],
            tasks: [
                Self.task(id: "water.hard.c", diaryID: "water", tier: "hard", position: 1),
                Self.task(id: "barbell.easy.b", diaryID: "barbell", tier: "easy", position: 2),
                Self.task(id: "barbell.medium.d", diaryID: "barbell", tier: "medium", position: 1),
                Self.task(id: "barbell.easy.a", diaryID: "barbell", tier: "easy", position: 1)
            ],
            rewards: []
        )
        let catalogue = try DiaryCatalogue(document: document, knownItemIDs: [])

        #expect(catalogue.diaries.map(\.id.rawValue) == ["barbell", "water"])
        #expect(catalogue.tasks.map(\.id) == [
            "barbell.easy.a", "barbell.easy.b", "barbell.medium.d", "water.hard.c"
        ])
        #expect(catalogue.tasks(in: "barbell", tier: .easy).map(\.id) == ["barbell.easy.a", "barbell.easy.b"])
        #expect(catalogue.task("barbell.medium.d")?.tier == .medium)
        #expect(catalogue.task("no-such-task") == nil)
        #expect(catalogue.definition("barbell")?.name == "Barbell")
        #expect(catalogue.definition("hills") == nil)
        #expect(catalogue.movements["press"] == Self.movement().matcher())
    }

    @Test("init throws a ContentCheckFailure carrying every problem the checker finds")
    func initThrowsEveryProblem() {
        let document = ContentDocument(
            schemaVersion: 2,
            diaries: [Self.diary(id: "road", position: 1)],
            movements: [],
            tasks: [],
            rewards: []
        )
        let expectedProblems = ContentChecker.problems(in: document, knownItemIDs: [])
        #expect(expectedProblems.count > 1, "the fixture should trip more than one rule")

        #expect(throws: ContentCheckFailure(problems: expectedProblems)) {
            try DiaryCatalogue(document: document, knownItemIDs: [])
        }
    }

    @Test("rewards(diary:tier:) returns lines in row order")
    func rewardsInRowOrder() throws {
        let document = ContentDocument(
            diaries: [Self.diary(id: "road", position: 1)],
            movements: [Self.movement()],
            tasks: [
                Self.task(id: "road.easy.a", diaryID: "road", tier: "easy", position: 1),
                Self.task(id: "road.hard.a", diaryID: "road", tier: "hard", position: 1)
            ],
            rewards: [
                DiaryRewardRow(diaryID: "road", tier: "easy", itemID: "third", quantity: 3),
                DiaryRewardRow(diaryID: "road", tier: "hard", itemID: "wrong-tier", quantity: 9),
                DiaryRewardRow(diaryID: "road", tier: "easy", itemID: "first", quantity: 1),
                DiaryRewardRow(diaryID: "road", tier: "easy", itemID: "second", quantity: 2)
            ]
        )
        let catalogue = try DiaryCatalogue(document: document, knownItemIDs: ["third", "wrong-tier", "first", "second"])

        #expect(catalogue.rewards(diary: "road", tier: .easy) == [
            DiaryRewardLine(itemID: "third", quantity: 3),
            DiaryRewardLine(itemID: "first", quantity: 1),
            DiaryRewardLine(itemID: "second", quantity: 2)
        ])
        #expect(catalogue.rewards(diary: "road", tier: .medium).isEmpty)
    }
}
