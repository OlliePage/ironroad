import Foundation

@testable import IronroadCore

/// Hand-made matchers and tasks for the judge tests (`DiaryJudgeLiftTests`,
/// `DiaryJudgeOutingTests`), so a judge test never reads
/// `DiaryCatalogue.builtIn` — a row Ollie edits in DataGrip can never change
/// what a judge test asserts (the plan's Global Constraints).
///
/// `TestMovements`' matchers are literal `DiaryLiftMatcher` values copied
/// from the named-movement statics Core held before `pl-content-pipeline`
/// (Task 4) moved the named movements into the content file; only the ones
/// the judge tests actually exercise are copied here.
enum TestMovements {
    private static let barbellTypes: Set<String> = ["weight_reps"]
    private static let bodyweightTypes: Set<String> = ["reps_only", "bodyweight_reps"]

    static let bench = DiaryLiftMatcher(
        id: "bench", allOf: ["bench press", "barbell"], noneOf: ["incline", "decline", "close grip"],
        types: barbellTypes, primaryMuscleGroups: ["chest"])
    static let squat = DiaryLiftMatcher(
        id: "squat", allOf: ["squat", "barbell"],
        noneOf: ["front", "box", "pause", "hack", "split", "bulgarian", "goblet", "zercher", "overhead", "belt"],
        types: barbellTypes, primaryMuscleGroups: ["quadriceps"])
    static let deadlift = DiaryLiftMatcher(
        id: "deadlift", allOf: ["deadlift", "barbell"],
        noneOf: ["romanian", "stiff", "sumo", "deficit", "trap bar", "hex", "single leg", "rdl", "high pull"],
        types: barbellTypes, primaryMuscleGroups: ["glutes", "lower_back", "hamstrings"])
    /// Every barbell lift: the "(Barbell)" tag, plus the Olympic lifts,
    /// squat variants and other barbell titles Hevy names without it.
    static let barbellAny = DiaryLiftMatcher(
        id: "barbell-any", anyOf: ["(barbell)"],
        exactTitles: [
            "Front Squat", "Full Squat", "Zercher Squat", "Overhead Squat", "Clean", "Clean Pull",
            "Clean and Jerk", "Clean and Press", "Hang Clean", "Hang Snatch", "Power Clean",
            "Power Snatch", "Snatch", "Split Jerk", "Sumo Deadlift", "Straight Leg Deadlift",
            "Push Press", "Deadlift High Pull", "Rack Pull", "Jump Shrug", "Press Under"
        ],
        types: barbellTypes)
    /// Strict pull-ups: never assisted, banded, negative or kipping.
    static let pullUpStrict = DiaryLiftMatcher(
        id: "pull-up", anyOf: ["pull up", "pull-up", "pullup"],
        noneOf: ["assisted", "weighted", "band", "machine", "negative", "kipping", "scapular", "chin"],
        types: bodyweightTypes)
    static let pullOrChinStrict = DiaryLiftMatcher(
        id: "pull-or-chin-up", anyOf: ["pull up", "pull-up", "pullup", "chin up", "chin-up", "chinup"],
        noneOf: ["assisted", "weighted", "band", "machine", "negative", "kipping", "scapular"],
        types: bodyweightTypes)
    /// Hevy's weighted bodyweight variant, whose weight is the added load.
    static let weightedPullOrChin = DiaryLiftMatcher(
        id: "weighted-pull-or-chin-up", exactTitles: ["Pull Up (Weighted)", "Chin Up (Weighted)"],
        types: ["bodyweight_weighted"])
    static let handstandHold = DiaryLiftMatcher(
        id: "handstand", exactTitles: ["Handstand Hold"], types: ["duration"])
    static let deadHang = DiaryLiftMatcher(
        id: "hang", exactTitles: ["Dead Hang"], types: ["duration"])
}

/// Hand-built tasks for the judge tests that need a small stand-in
/// "diary" of several requirement kinds — proving "this evidence ticks
/// nothing" across a shape of task without naming a real content-file id or
/// reading its row count.
enum TestTasks {
    /// A handful of Road-shaped tasks spanning distance, pace and total
    /// requirements.
    static let roadSample: [DiaryTask] = [
        DiaryTask("test.road.distance", "road", .easy, "Run 5 km in one outing.",
                  .outingDistance([.running], metres: 5_000)),
        DiaryTask("test.road.pace", "road", .hard, "Run 5 km in 25 minutes or less.",
                  .outingPace([.running], metres: 5_000, seconds: 25 * 60)),
        DiaryTask("test.road.total", "road", .medium, "Cover 100 km on foot in all.",
                  .totalDistance(DiaryOutingKind.onFoot, metres: 100_000))
    ]

    /// A handful of Mobility-shaped tasks spanning duration, total and
    /// streak requirements.
    static let mobilitySample: [DiaryTask] = [
        DiaryTask("test.mobility.duration", "mobility", .easy, "Do ten minutes of mobility work in one sitting.",
                  .outingDuration(DiaryOutingKind.mobility, seconds: 600)),
        DiaryTask("test.mobility.total", "mobility", .medium, "Do ten hours of mobility work in all.",
                  .totalDuration(DiaryOutingKind.mobility, seconds: 10 * 3_600)),
        DiaryTask("test.mobility.streak", "mobility", .hard, "Do mobility work in twelve weeks in a row.",
                  .weeksInARow(DiaryOutingKind.mobility, weeks: 12, minimumSecondsPerWeek: 600))
    ]

    /// A handful of Cycling-shaped tasks: one that any ride ticks, then one
    /// each of the kinds only a ride outdoors can.
    static let rideSample: [DiaryTask] = [
        DiaryTask("test.ride.log", "cycling", .easy, "Log a ride.", .logOuting([.cycling, .indoorCycling])),
        DiaryTask("test.ride.distance", "cycling", .easy, "Ride 10 km in one outing.",
                  .outingDistance([.cycling], metres: 10_000)),
        DiaryTask("test.ride.total", "cycling", .easy, "Cover 100 km by bike in all.",
                  .totalDistance([.cycling], metres: 100_000)),
        DiaryTask("test.ride.pace", "cycling", .easy, "Ride 20 km in one hour or less.",
                  .outingPace([.cycling], metres: 20_000, seconds: 3_600)),
        DiaryTask("test.ride.climb", "cycling", .medium, "Climb 500 m on one ride.",
                  .outingAscent([.cycling], metres: 500))
    ]

    static let marathon = DiaryTask("test.road.marathon", "road", .elite, "Run a marathon in one outing.",
                                    .outingDistance([.running], metres: 42_195))
}
