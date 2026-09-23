import Foundation

/// Which Hevy library exercises a diary task reads. The strength standards'
/// matcher shape with an exact-title list added, because several diary
/// movements are best named outright ("Dumbbell Row", "Pistol Squat").
///
/// A title in `exactTitles` matches on its own. Any other title must satisfy
/// `anyOf` (when not empty), every `allOf`, and none of `noneOf`; a matcher
/// with neither `anyOf` nor `allOf` matches no other title unless
/// `anyTitle` says every title of the right type counts. The type must be in
/// `types`, the primary muscle group must be allowed, and a custom template
/// never matches: the diaries read Hevy's library, not what someone typed.
public struct DiaryLiftMatcher: Sendable, Equatable {
    public let id: String
    public let anyOf: [String]
    public let allOf: [String]
    public let noneOf: [String]
    public let exactTitles: [String]
    public let anyTitle: Bool
    public let types: Set<String>
    public let primaryMuscleGroups: Set<String>?
    public let excludedPrimaryMuscleGroups: Set<String>

    public init(
        id: String,
        anyOf: [String] = [],
        allOf: [String] = [],
        noneOf: [String] = [],
        exactTitles: [String] = [],
        anyTitle: Bool = false,
        types: Set<String>,
        primaryMuscleGroups: Set<String>? = nil,
        excludedPrimaryMuscleGroups: Set<String> = []
    ) {
        self.id = id
        self.anyOf = anyOf.map { $0.lowercased() }
        self.allOf = allOf.map { $0.lowercased() }
        self.noneOf = noneOf.map { $0.lowercased() }
        self.exactTitles = exactTitles.map { $0.lowercased() }
        self.anyTitle = anyTitle
        self.types = types
        self.primaryMuscleGroups = primaryMuscleGroups
        self.excludedPrimaryMuscleGroups = excludedPrimaryMuscleGroups
    }

    public func matches(title: String, type: String?, primaryMuscleGroup: String?, isCustom: Bool) -> Bool {
        guard !isCustom, let type, types.contains(type) else { return false }
        if let allowed = primaryMuscleGroups {
            guard let primaryMuscleGroup, allowed.contains(primaryMuscleGroup) else { return false }
        }
        if let primaryMuscleGroup, excludedPrimaryMuscleGroups.contains(primaryMuscleGroup) { return false }
        let lowered = title.lowercased()
        if exactTitles.contains(lowered) { return true }
        if anyTitle { return !noneOf.contains { lowered.contains($0) } }
        guard !anyOf.isEmpty || !allOf.isEmpty else { return false }
        if !anyOf.isEmpty, !anyOf.contains(where: { lowered.contains($0) }) { return false }
        guard allOf.allSatisfy({ lowered.contains($0) }) else { return false }
        return !noneOf.contains { lowered.contains($0) }
    }

    public func matches(_ set: DiarySetEvidence) -> Bool {
        matches(title: set.title, type: set.templateType,
                primaryMuscleGroup: set.primaryMuscleGroup, isCustom: set.isCustom)
    }
}

/// The named movements the catalogue reads, each pinned against the captured
/// Hevy library by `DiaryMovementsTests`. That pin exists because the
/// strength standards' deadlift matcher shipped expecting a lower-back
/// primary muscle while Hevy files the barbell deadlift under glutes.
public enum DiaryMovements {
    private static let barbellTypes: Set<String> = ["weight_reps"]
    private static let bodyweightTypes: Set<String> = ["reps_only", "bodyweight_reps"]

    public static let bench = DiaryLiftMatcher(
        id: "bench", allOf: ["bench press", "barbell"], noneOf: ["incline", "decline", "close grip"],
        types: barbellTypes, primaryMuscleGroups: ["chest"])
    public static let squat = DiaryLiftMatcher(
        id: "squat", allOf: ["squat", "barbell"],
        noneOf: ["front", "box", "pause", "hack", "split", "bulgarian", "goblet", "zercher", "overhead", "belt"],
        types: barbellTypes, primaryMuscleGroups: ["quadriceps"])
    public static let deadlift = DiaryLiftMatcher(
        id: "deadlift", allOf: ["deadlift", "barbell"],
        noneOf: ["romanian", "stiff", "sumo", "deficit", "trap bar", "hex", "single leg", "rdl", "high pull"],
        types: barbellTypes, primaryMuscleGroups: ["glutes", "lower_back", "hamstrings"])
    public static let overheadPress = DiaryLiftMatcher(
        id: "overhead-press", anyOf: ["overhead press", "military press"], allOf: ["barbell"],
        noneOf: ["seated", "push press"], types: barbellTypes, primaryMuscleGroups: ["shoulders"])
    /// Every barbell lift: the "(Barbell)" tag, plus the Olympic lifts,
    /// squat variants and other barbell titles Hevy names without it
    /// (Rack Pull, Jump Shrug, Press Under: F3 ruling).
    public static let barbellAny = DiaryLiftMatcher(
        id: "barbell-any", anyOf: ["(barbell)"],
        exactTitles: [
            "Front Squat", "Full Squat", "Zercher Squat", "Overhead Squat", "Clean", "Clean Pull",
            "Clean and Jerk", "Clean and Press", "Hang Clean", "Hang Snatch", "Power Clean",
            "Power Snatch", "Snatch", "Split Jerk", "Sumo Deadlift", "Straight Leg Deadlift",
            "Push Press", "Deadlift High Pull", "Rack Pull", "Jump Shrug", "Press Under"
        ],
        types: barbellTypes)

    public static let dumbbellBench = DiaryLiftMatcher(
        id: "dumbbell-bench", exactTitles: ["Bench Press (Dumbbell)"], types: barbellTypes)
    public static let dumbbellPress = DiaryLiftMatcher(
        id: "dumbbell-press",
        exactTitles: ["Arnold Press (Dumbbell)", "Overhead Press (Dumbbell)",
                      "Seated Overhead Press (Dumbbell)", "Shoulder Press (Dumbbell)"],
        types: barbellTypes)
    public static let dumbbellRow = DiaryLiftMatcher(
        id: "dumbbell-row",
        exactTitles: ["Bent Over Row (Dumbbell)", "Chest Supported Incline Row (Dumbbell)",
                      "Dumbbell Row", "Seal Row (Dumbbell)"],
        types: barbellTypes)
    /// Every dumbbell lift: the "dumbbell" substring, plus the titles Hevy
    /// carries with no equipment tag at all — "Goblet Squat" is the
    /// dumbbell version ("Kettlebell Goblet Squat" is a separate, excluded
    /// title); F3 ruling.
    public static let dumbbellAny = DiaryLiftMatcher(
        id: "dumbbell-any", anyOf: ["dumbbell"],
        exactTitles: ["Goblet Squat", "Concentration Curl", "Cross Body Hammer Curl",
                      "Reverse Grip Concentration Curl"],
        types: barbellTypes)
    /// One arm or one leg at a time, loaded or not.
    public static let unilateral = DiaryLiftMatcher(
        id: "unilateral",
        anyOf: ["single arm", "single leg", "one arm", "split squat", "lunge", "step up", "pistol",
                "curtsy", "dumbbell row", "landmine press"],
        noneOf: ["assisted"],
        types: ["weight_reps", "reps_only", "bodyweight_weighted", "short_distance_weight"])
    /// Single-leg squats and lunges holding a dumbbell in each hand, where
    /// Hevy's weight reads directly as the load per hand.
    public static let singleLegLoaded = DiaryLiftMatcher(
        id: "single-leg-loaded",
        exactTitles: ["Bulgarian Split Squat (Dumbbell)", "Curtsy Lunge (Dumbbell)", "Dumbbell Step Up",
                      "Lunge (Dumbbell)", "Reverse Lunge (Dumbbell)", "Split Squat (Dumbbell)"],
        types: barbellTypes)

    /// Strict pull-ups: never assisted, banded, negative or kipping.
    public static let pullUpStrict = DiaryLiftMatcher(
        id: "pull-up", anyOf: ["pull up", "pull-up", "pullup"],
        noneOf: ["assisted", "weighted", "band", "machine", "negative", "kipping", "scapular", "chin"],
        types: bodyweightTypes)
    public static let pullOrChinStrict = DiaryLiftMatcher(
        id: "pull-or-chin-up", anyOf: ["pull up", "pull-up", "pullup", "chin up", "chin-up", "chinup"],
        noneOf: ["assisted", "weighted", "band", "machine", "negative", "kipping", "scapular"],
        types: bodyweightTypes)
    public static let pushUp = DiaryLiftMatcher(
        id: "push-up", anyOf: ["push up", "pushup", "push-up"],
        noneOf: ["kneeling", "incline", "pike", "plank", "handstand", "weighted", "knee"],
        types: bodyweightTypes)
    public static let dip = DiaryLiftMatcher(
        id: "dip", anyOf: ["chest dip", "triceps dip", "ring dips"],
        noneOf: ["assisted", "weighted", "floor", "bench", "seated", "machine"],
        types: bodyweightTypes)
    /// Hevy's weighted bodyweight variants, whose weight is the added load.
    public static let weightedPullOrChin = DiaryLiftMatcher(
        id: "weighted-pull-or-chin-up", exactTitles: ["Pull Up (Weighted)", "Chin Up (Weighted)"],
        types: ["bodyweight_weighted"])
    public static let weightedDip = DiaryLiftMatcher(
        id: "weighted-dip", exactTitles: ["Chest Dip (Weighted)", "Triceps Dip (Weighted)"],
        types: ["bodyweight_weighted"])
    public static let pistol = DiaryLiftMatcher(
        id: "pistol-squat", exactTitles: ["Pistol Squat"], types: bodyweightTypes)
    public static let muscleUp = DiaryLiftMatcher(
        id: "muscle-up", exactTitles: ["Muscle Up"], types: bodyweightTypes)
    public static let handstandHold = DiaryLiftMatcher(
        id: "handstand", exactTitles: ["Handstand Hold"], types: ["duration"])
    public static let lSit = DiaryLiftMatcher(
        id: "l-sit", exactTitles: ["L-Sit Hold"], types: ["duration"])
    public static let frontLever = DiaryLiftMatcher(
        id: "front-lever", exactTitles: ["Front Lever Hold"], types: ["duration"])
    public static let deadHang = DiaryLiftMatcher(
        id: "hang", exactTitles: ["Dead Hang"], types: ["duration"])
    /// Any movement against your own body, loaded or not, except cardio and
    /// Hevy's catch-all "other". Product record, *Calisthenics*: assisted,
    /// band, negative and kipping versions never count, and neither do
    /// bench dips or kneeling push-ups (F8 ruling).
    public static let bodyweightAny = DiaryLiftMatcher(
        id: "bodyweight-any",
        noneOf: ["assisted", "band", "negative", "kipping", "bench dip", "kneeling push"],
        anyTitle: true, types: ["reps_only", "bodyweight_reps", "bodyweight_weighted"],
        excludedPrimaryMuscleGroups: ["cardio", "other"])

    public static let all: [DiaryLiftMatcher] = [
        bench, squat, deadlift, overheadPress, barbellAny, dumbbellBench, dumbbellPress, dumbbellRow,
        dumbbellAny, unilateral, singleLegLoaded, pullUpStrict, pullOrChinStrict, pushUp, dip,
        weightedPullOrChin, weightedDip, pistol, muscleUp, handstandHold, lSit, frontLever, deadHang,
        bodyweightAny
    ]
}
