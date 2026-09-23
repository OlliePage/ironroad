import Foundation

/// The 125 diary tasks, written from the tables in
/// `docs/product/2026-09-22-diaries.md`. Every threshold is an
/// **Assumption** for Ollie to move; moving one means a new task id, so a
/// stored completion keeps meaning what it said.
///
/// Renamed from `DiaryCatalogue` (pl-content-pipeline, Task 2) to make room
/// for the runtime `DiaryCatalogue` built from a checked `ContentDocument`
/// (`Sources/IronroadCore/Content/DiaryCatalogue.swift`). Every call site
/// still reads this hard-coded list; Task 4 switches them over and deletes
/// this file.
public enum LegacyDiaryCatalogue {
    public static let version = 1

    public static func tasks(in diary: DiaryID, tier: DiaryTier) -> [DiaryTask] {
        tasks.filter { $0.diary == diary && $0.tier == tier }
    }

    public static func task(_ id: String) -> DiaryTask? { byID[id] }

    private static let byID: [String: DiaryTask] = Dictionary(uniqueKeysWithValues: tasks.map { ($0.id, $0) })

    public static let tasks: [DiaryTask] = barbell + dumbbell + calisthenics + road + hills + water + mobility

    // MARK: - Shared details

    private static let estimate = "Estimated from a working set of two to twelve repetitions, against your body mass that day."
    private static let loaded = "Against your body mass on the day of the set."
    private static let eachHand = "Hevy's weight for one dumbbell, against your body mass that day."
    private static let paced = "Judged on the average pace of an outing at least that long."
    private static let streak = "Ten minutes or more in each Monday-to-Sunday week. Any week inside a decay pause is skipped."
    private static let ascent = "Elevation gain recorded by Apple Health on a walk, hike or run."

    private static let onFootKinds = DiaryOutingKind.onFoot
    private static let waterKinds = DiaryOutingKind.water
    private static let mobilityKinds = DiaryOutingKind.mobility
    private static let big3 = [DiaryMovements.squat, DiaryMovements.bench, DiaryMovements.deadlift]

    // MARK: - Barbell

    private static let barbell: [DiaryTask] = [
        DiaryTask("barbell.easy.bench-press", .barbell, .easy,
                  "Log a working set of the barbell bench press.", .logLift(DiaryMovements.bench)),
        DiaryTask("barbell.easy.squat", .barbell, .easy,
                  "Log a working set of the barbell back squat.", .logLift(DiaryMovements.squat)),
        DiaryTask("barbell.easy.deadlift", .barbell, .easy,
                  "Log a working set of the barbell deadlift.", .logLift(DiaryMovements.deadlift)),
        DiaryTask("barbell.easy.overhead-press", .barbell, .easy,
                  "Log a working set of the barbell overhead press.", .logLift(DiaryMovements.overheadPress)),
        DiaryTask("barbell.easy.five-lifts", .barbell, .easy,
                  "Log five different barbell lifts.", .distinctLifts(DiaryMovements.barbellAny, count: 5)),

        DiaryTask("barbell.medium.bench-75pc-x5", .barbell, .medium,
                  "Bench press three quarters of your body mass for five repetitions in one set.", detail: loaded,
                  .loadForRepetitions(DiaryMovements.bench, bodyMassRatio: 0.75, repetitions: 5)),
        DiaryTask("barbell.medium.squat-100pc-x5", .barbell, .medium,
                  "Squat your body mass for five repetitions in one set.", detail: loaded,
                  .loadForRepetitions(DiaryMovements.squat, bodyMassRatio: 1.0, repetitions: 5)),
        DiaryTask("barbell.medium.deadlift-125pc-x5", .barbell, .medium,
                  "Deadlift 1.25 × your body mass for five repetitions in one set.", detail: loaded,
                  .loadForRepetitions(DiaryMovements.deadlift, bodyMassRatio: 1.25, repetitions: 5)),
        DiaryTask("barbell.medium.sitting-5000kg", .barbell, .medium,
                  "Move 5,000 kg on the bar in one sitting.",
                  .volumeInSitting(DiaryMovements.barbellAny, kilograms: 5_000)),
        DiaryTask("barbell.medium.ten-lifts", .barbell, .medium,
                  "Log ten different barbell lifts.", .distinctLifts(DiaryMovements.barbellAny, count: 10)),

        DiaryTask("barbell.hard.bench-125pc", .barbell, .hard,
                  "Reach an estimated one-rep max of 1.25 × body mass on the bench press.", detail: estimate,
                  .estimatedMax(DiaryMovements.bench, bodyMassRatio: 1.25)),
        DiaryTask("barbell.hard.squat-175pc", .barbell, .hard,
                  "Reach an estimated one-rep max of 1.75 × body mass on the squat.", detail: estimate,
                  .estimatedMax(DiaryMovements.squat, bodyMassRatio: 1.75)),
        DiaryTask("barbell.hard.deadlift-225pc", .barbell, .hard,
                  "Reach an estimated one-rep max of 2.25 × body mass on the deadlift.", detail: estimate,
                  .estimatedMax(DiaryMovements.deadlift, bodyMassRatio: 2.25)),
        DiaryTask("barbell.hard.overhead-press-80pc", .barbell, .hard,
                  "Reach an estimated one-rep max of 0.8 × body mass on the overhead press.", detail: estimate,
                  .estimatedMax(DiaryMovements.overheadPress, bodyMassRatio: 0.8)),
        DiaryTask("barbell.hard.total-500pc", .barbell, .hard,
                  "Reach a barbell total of 5 × body mass: your best estimated squat, bench press and deadlift added together.",
                  detail: estimate, .estimatedTotal(big3, bodyMassRatio: 5)),
        DiaryTask("barbell.hard.volume-250000kg", .barbell, .hard,
                  "Move 250,000 kg on the bar in all.",
                  .lifetimeVolume(DiaryMovements.barbellAny, kilograms: 250_000)),

        DiaryTask("barbell.elite.bench-150pc", .barbell, .elite,
                  "Reach an estimated one-rep max of 1.5 × body mass on the bench press.", detail: estimate,
                  .estimatedMax(DiaryMovements.bench, bodyMassRatio: 1.5)),
        DiaryTask("barbell.elite.squat-225pc", .barbell, .elite,
                  "Reach an estimated one-rep max of 2.25 × body mass on the squat.", detail: estimate,
                  .estimatedMax(DiaryMovements.squat, bodyMassRatio: 2.25)),
        DiaryTask("barbell.elite.deadlift-275pc", .barbell, .elite,
                  "Reach an estimated one-rep max of 2.75 × body mass on the deadlift.", detail: estimate,
                  .estimatedMax(DiaryMovements.deadlift, bodyMassRatio: 2.75)),
        DiaryTask("barbell.elite.total-650pc", .barbell, .elite,
                  "Reach a barbell total of 6.5 × body mass.", detail: estimate,
                  .estimatedTotal(big3, bodyMassRatio: 6.5)),
        DiaryTask("barbell.elite.volume-1000000kg", .barbell, .elite,
                  "Move 1,000,000 kg on the bar in all.",
                  .lifetimeVolume(DiaryMovements.barbellAny, kilograms: 1_000_000))
    ]

    // MARK: - Dumbbell

    private static let dumbbell: [DiaryTask] = [
        DiaryTask("dumbbell.easy.bench-press", .dumbbell, .easy,
                  "Log a working set of the dumbbell bench press.", .logLift(DiaryMovements.dumbbellBench)),
        DiaryTask("dumbbell.easy.shoulder-press", .dumbbell, .easy,
                  "Log a working set of the dumbbell shoulder press.", .logLift(DiaryMovements.dumbbellPress)),
        DiaryTask("dumbbell.easy.row", .dumbbell, .easy,
                  "Log a working set of a dumbbell row.", .logLift(DiaryMovements.dumbbellRow)),
        DiaryTask("dumbbell.easy.one-side", .dumbbell, .easy,
                  "Log a single-arm or single-leg lift.", .logLift(DiaryMovements.unilateral)),
        DiaryTask("dumbbell.easy.five-lifts", .dumbbell, .easy,
                  "Log five different dumbbell lifts.", .distinctLifts(DiaryMovements.dumbbellAny, count: 5)),

        DiaryTask("dumbbell.medium.bench-30pc-x8", .dumbbell, .medium,
                  "Dumbbell bench press 0.3 × your body mass in each hand for eight repetitions in one set.",
                  detail: eachHand, .loadForRepetitions(DiaryMovements.dumbbellBench, bodyMassRatio: 0.3, repetitions: 8)),
        DiaryTask("dumbbell.medium.shoulder-press-20pc-x8", .dumbbell, .medium,
                  "Dumbbell shoulder press 0.2 × your body mass in each hand for eight repetitions in one set.",
                  detail: eachHand, .loadForRepetitions(DiaryMovements.dumbbellPress, bodyMassRatio: 0.2, repetitions: 8)),
        DiaryTask("dumbbell.medium.row-30pc-x10", .dumbbell, .medium,
                  "Row a dumbbell of 0.3 × your body mass for ten repetitions in one set.",
                  detail: eachHand, .loadForRepetitions(DiaryMovements.dumbbellRow, bodyMassRatio: 0.3, repetitions: 10)),
        DiaryTask("dumbbell.medium.four-one-side", .dumbbell, .medium,
                  "Log four different single-arm or single-leg lifts.",
                  .distinctLifts(DiaryMovements.unilateral, count: 4)),
        DiaryTask("dumbbell.medium.ten-lifts", .dumbbell, .medium,
                  "Log ten different dumbbell lifts.", .distinctLifts(DiaryMovements.dumbbellAny, count: 10)),

        DiaryTask("dumbbell.hard.bench-45pc-x8", .dumbbell, .hard,
                  "Dumbbell bench press 0.45 × your body mass in each hand for eight repetitions in one set.",
                  detail: eachHand, .loadForRepetitions(DiaryMovements.dumbbellBench, bodyMassRatio: 0.45, repetitions: 8)),
        DiaryTask("dumbbell.hard.shoulder-press-30pc-x8", .dumbbell, .hard,
                  "Dumbbell shoulder press 0.3 × your body mass in each hand for eight repetitions in one set.",
                  detail: eachHand, .loadForRepetitions(DiaryMovements.dumbbellPress, bodyMassRatio: 0.3, repetitions: 8)),
        DiaryTask("dumbbell.hard.row-50pc-x10", .dumbbell, .hard,
                  "Row a dumbbell of 0.5 × your body mass for ten repetitions in one set.",
                  detail: eachHand, .loadForRepetitions(DiaryMovements.dumbbellRow, bodyMassRatio: 0.5, repetitions: 10)),
        DiaryTask("dumbbell.hard.single-leg-25pc-x8", .dumbbell, .hard,
                  "Hold 0.25 × your body mass in each hand for eight repetitions of a single-leg squat or lunge.",
                  detail: eachHand, .loadForRepetitions(DiaryMovements.singleLegLoaded, bodyMassRatio: 0.25, repetitions: 8)),
        DiaryTask("dumbbell.hard.volume-50000kg", .dumbbell, .hard,
                  "Move 50,000 kg with dumbbells in all.",
                  .lifetimeVolume(DiaryMovements.dumbbellAny, kilograms: 50_000)),

        DiaryTask("dumbbell.elite.bench-60pc-x8", .dumbbell, .elite,
                  "Dumbbell bench press 0.6 × your body mass in each hand for eight repetitions in one set.",
                  detail: eachHand, .loadForRepetitions(DiaryMovements.dumbbellBench, bodyMassRatio: 0.6, repetitions: 8)),
        DiaryTask("dumbbell.elite.shoulder-press-40pc-x8", .dumbbell, .elite,
                  "Dumbbell shoulder press 0.4 × your body mass in each hand for eight repetitions in one set.",
                  detail: eachHand, .loadForRepetitions(DiaryMovements.dumbbellPress, bodyMassRatio: 0.4, repetitions: 8)),
        DiaryTask("dumbbell.elite.row-70pc-x10", .dumbbell, .elite,
                  "Row a dumbbell of 0.7 × your body mass for ten repetitions in one set.",
                  detail: eachHand, .loadForRepetitions(DiaryMovements.dumbbellRow, bodyMassRatio: 0.7, repetitions: 10)),
        DiaryTask("dumbbell.elite.single-leg-40pc-x8", .dumbbell, .elite,
                  "Hold 0.4 × your body mass in each hand for eight repetitions of a single-leg squat or lunge.",
                  detail: eachHand, .loadForRepetitions(DiaryMovements.singleLegLoaded, bodyMassRatio: 0.4, repetitions: 8)),
        DiaryTask("dumbbell.elite.volume-250000kg", .dumbbell, .elite,
                  "Move 250,000 kg with dumbbells in all.",
                  .lifetimeVolume(DiaryMovements.dumbbellAny, kilograms: 250_000))
    ]

    // MARK: - Calisthenics

    private static let calisthenics: [DiaryTask] = [
        DiaryTask("calisthenics.easy.pull-up", .calisthenics, .easy,
                  "Log a pull-up or a chin-up.", .logLift(DiaryMovements.pullOrChinStrict)),
        DiaryTask("calisthenics.easy.push-ups-10", .calisthenics, .easy,
                  "Do ten push-ups in one set.", .repetitionsInSet(DiaryMovements.pushUp, repetitions: 10)),
        DiaryTask("calisthenics.easy.dips-5", .calisthenics, .easy,
                  "Do five dips in one set.", .repetitionsInSet(DiaryMovements.dip, repetitions: 5)),
        DiaryTask("calisthenics.easy.hang-30s", .calisthenics, .easy,
                  "Hang from a bar for 30 seconds.", .holdSeconds(DiaryMovements.deadHang, seconds: 30)),
        DiaryTask("calisthenics.easy.five-movements", .calisthenics, .easy,
                  "Log five different bodyweight movements.",
                  .distinctLifts(DiaryMovements.bodyweightAny, count: 5)),

        DiaryTask("calisthenics.medium.pull-ups-5", .calisthenics, .medium,
                  "Do five pull-ups in one set.", .repetitionsInSet(DiaryMovements.pullUpStrict, repetitions: 5)),
        DiaryTask("calisthenics.medium.push-ups-30", .calisthenics, .medium,
                  "Do 30 push-ups in one set.", .repetitionsInSet(DiaryMovements.pushUp, repetitions: 30)),
        DiaryTask("calisthenics.medium.dips-15", .calisthenics, .medium,
                  "Do 15 dips in one set.", .repetitionsInSet(DiaryMovements.dip, repetitions: 15)),
        DiaryTask("calisthenics.medium.handstand-10s", .calisthenics, .medium,
                  "Hold a handstand for ten seconds.", .holdSeconds(DiaryMovements.handstandHold, seconds: 10)),
        DiaryTask("calisthenics.medium.l-sit-10s", .calisthenics, .medium,
                  "Hold an L-sit for ten seconds.", .holdSeconds(DiaryMovements.lSit, seconds: 10)),
        DiaryTask("calisthenics.medium.hang-60s", .calisthenics, .medium,
                  "Hang from a bar for 60 seconds.", .holdSeconds(DiaryMovements.deadHang, seconds: 60)),

        DiaryTask("calisthenics.hard.pull-ups-15", .calisthenics, .hard,
                  "Do 15 pull-ups in one set.", .repetitionsInSet(DiaryMovements.pullUpStrict, repetitions: 15)),
        DiaryTask("calisthenics.hard.pistols-5", .calisthenics, .hard,
                  "Do five pistol squats in one set.", .repetitionsInSet(DiaryMovements.pistol, repetitions: 5)),
        DiaryTask("calisthenics.hard.weighted-pull-25pc-x5", .calisthenics, .hard,
                  "Do five pull-ups or chin-ups with a quarter of your body mass added.", detail: loaded,
                  .addedLoadForRepetitions(DiaryMovements.weightedPullOrChin, bodyMassRatio: 0.25, repetitions: 5)),
        DiaryTask("calisthenics.hard.weighted-dip-25pc-x5", .calisthenics, .hard,
                  "Do five dips with a quarter of your body mass added.", detail: loaded,
                  .addedLoadForRepetitions(DiaryMovements.weightedDip, bodyMassRatio: 0.25, repetitions: 5)),
        DiaryTask("calisthenics.hard.handstand-30s", .calisthenics, .hard,
                  "Hold a handstand for 30 seconds.", .holdSeconds(DiaryMovements.handstandHold, seconds: 30)),
        DiaryTask("calisthenics.hard.pull-ups-1000", .calisthenics, .hard,
                  "Do 1,000 pull-ups and chin-ups in all.",
                  .lifetimeRepetitions(DiaryMovements.pullOrChinStrict, repetitions: 1_000)),

        DiaryTask("calisthenics.elite.pull-ups-20", .calisthenics, .elite,
                  "Do 20 pull-ups in one set.", .repetitionsInSet(DiaryMovements.pullUpStrict, repetitions: 20)),
        DiaryTask("calisthenics.elite.muscle-up", .calisthenics, .elite,
                  "Do a muscle-up.", .logLift(DiaryMovements.muscleUp)),
        DiaryTask("calisthenics.elite.weighted-pull-50pc-x3", .calisthenics, .elite,
                  "Do three pull-ups or chin-ups with half your body mass added.", detail: loaded,
                  .addedLoadForRepetitions(DiaryMovements.weightedPullOrChin, bodyMassRatio: 0.5, repetitions: 3)),
        DiaryTask("calisthenics.elite.handstand-60s", .calisthenics, .elite,
                  "Hold a handstand for 60 seconds.", .holdSeconds(DiaryMovements.handstandHold, seconds: 60)),
        DiaryTask("calisthenics.elite.front-lever-10s", .calisthenics, .elite,
                  "Hold a front lever for ten seconds.", .holdSeconds(DiaryMovements.frontLever, seconds: 10))
    ]

    // MARK: - Road

    private static let road: [DiaryTask] = [
        DiaryTask("road.easy.run-1km", .road, .easy, "Run 1 km in one outing.", .outingDistance([.running], metres: 1_000)),
        DiaryTask("road.easy.run-5km", .road, .easy, "Run 5 km in one outing.", .outingDistance([.running], metres: 5_000)),
        DiaryTask("road.easy.walk-10km", .road, .easy, "Walk 10 km in one outing.",
                  .outingDistance([.walking, .hiking], metres: 10_000)),
        DiaryTask("road.easy.total-25km", .road, .easy, "Cover 25 km on foot in all.",
                  .totalDistance(onFootKinds, metres: 25_000)),

        DiaryTask("road.medium.run-10km", .road, .medium, "Run 10 km in one outing.",
                  .outingDistance([.running], metres: 10_000)),
        DiaryTask("road.medium.5km-30min", .road, .medium, "Run 5 km in 30 minutes or less.", detail: paced,
                  .outingPace([.running], metres: 5_000, seconds: 30 * 60)),
        DiaryTask("road.medium.run-15km", .road, .medium, "Run 15 km in one outing.",
                  .outingDistance([.running], metres: 15_000)),
        DiaryTask("road.medium.total-100km", .road, .medium, "Cover 100 km on foot in all.",
                  .totalDistance(onFootKinds, metres: 100_000)),

        DiaryTask("road.hard.half-marathon", .road, .hard, "Run a half marathon (21.1 km) in one outing.",
                  .outingDistance([.running], metres: 21_097.5)),
        DiaryTask("road.hard.5km-25min", .road, .hard, "Run 5 km in 25 minutes or less.", detail: paced,
                  .outingPace([.running], metres: 5_000, seconds: 25 * 60)),
        DiaryTask("road.hard.10km-55min", .road, .hard, "Run 10 km in 55 minutes or less.", detail: paced,
                  .outingPace([.running], metres: 10_000, seconds: 55 * 60)),
        DiaryTask("road.hard.total-500km", .road, .hard, "Cover 500 km on foot in all.",
                  .totalDistance(onFootKinds, metres: 500_000)),

        DiaryTask("road.elite.marathon", .road, .elite, "Run a marathon (42.2 km) in one outing.",
                  .outingDistance([.running], metres: 42_195)),
        DiaryTask("road.elite.5km-20min", .road, .elite, "Run 5 km in 20 minutes or less.", detail: paced,
                  .outingPace([.running], metres: 5_000, seconds: 20 * 60)),
        DiaryTask("road.elite.10km-45min", .road, .elite, "Run 10 km in 45 minutes or less.", detail: paced,
                  .outingPace([.running], metres: 10_000, seconds: 45 * 60)),
        DiaryTask("road.elite.half-marathon-1h45", .road, .elite, "Run a half marathon in 1 hour 45 minutes or less.",
                  detail: paced, .outingPace([.running], metres: 21_097.5, seconds: 105 * 60)),
        DiaryTask("road.elite.total-2000km", .road, .elite, "Cover 2,000 km on foot in all.",
                  .totalDistance(onFootKinds, metres: 2_000_000))
    ]

    // MARK: - Hills

    private static let hills: [DiaryTask] = [
        DiaryTask("hills.easy.hike", .hills, .easy, "Go for a hike.", .logOuting([.hiking])),
        DiaryTask("hills.easy.climb-100m", .hills, .easy, "Climb 100 m in one outing.", detail: ascent,
                  .outingAscent(onFootKinds, metres: 100)),
        DiaryTask("hills.easy.total-500m", .hills, .easy, "Climb 500 m in all.", detail: ascent,
                  .totalAscent(onFootKinds, metres: 500)),

        DiaryTask("hills.medium.climb-300m", .hills, .medium, "Climb 300 m in one outing.", detail: ascent,
                  .outingAscent(onFootKinds, metres: 300)),
        DiaryTask("hills.medium.hike-10km", .hills, .medium, "Hike 10 km in one outing.",
                  .outingDistance([.hiking], metres: 10_000)),
        DiaryTask("hills.medium.scafell-pike", .hills, .medium, "Climb the height of Scafell Pike (978 m) in all.",
                  detail: ascent, .totalAscent(onFootKinds, metres: 978)),

        DiaryTask("hills.hard.climb-750m", .hills, .hard, "Climb 750 m in one outing.", detail: ascent,
                  .outingAscent(onFootKinds, metres: 750)),
        DiaryTask("hills.hard.hike-20km", .hills, .hard, "Hike 20 km in one outing.",
                  .outingDistance([.hiking], metres: 20_000)),
        DiaryTask("hills.hard.mont-blanc", .hills, .hard, "Climb the height of Mont Blanc (4,808 m) in all.",
                  detail: ascent, .totalAscent(onFootKinds, metres: 4_808)),

        DiaryTask("hills.elite.ben-nevis", .hills, .elite, "Climb the height of Ben Nevis (1,345 m) in one outing.",
                  detail: ascent, .outingAscent(onFootKinds, metres: 1_345)),
        DiaryTask("hills.elite.three-peaks", .hills, .elite,
                  "Climb 3,064 m inside 24 hours, the ascent of the National Three Peaks.",
                  detail: "Every walk, hike or run that starts and ends inside one 24-hour window adds up, as the challenge is walked: three climbs with drives between them.",
                  .ascentWithin(onFootKinds, metres: 3_064, windowSeconds: 86_400)),
        DiaryTask("hills.elite.everest", .hills, .elite, "Climb the height of Everest (8,849 m) in all.",
                  detail: ascent, .totalAscent(onFootKinds, metres: 8_849))
    ]

    // MARK: - Water

    private static let water: [DiaryTask] = [
        DiaryTask("water.easy.swim-row-paddle", .water, .easy, "Log a swim, a row and a paddle.",
                  .logEachOuting([[.swimming], [.rowing], [.paddling]])),
        DiaryTask("water.easy.swim-400m", .water, .easy, "Swim 400 m in one outing.",
                  .outingDistance([.swimming], metres: 400)),
        DiaryTask("water.easy.row-2000m", .water, .easy, "Row 2,000 m in one outing.",
                  .outingDistance([.rowing], metres: 2_000)),
        DiaryTask("water.easy.total-10km", .water, .easy, "Cover 10 km swimming, rowing or paddling in all.",
                  .totalDistance(waterKinds, metres: 10_000)),

        DiaryTask("water.medium.swim-1000m", .water, .medium, "Swim 1,000 m in one outing.",
                  .outingDistance([.swimming], metres: 1_000)),
        DiaryTask("water.medium.row-5000m", .water, .medium, "Row 5,000 m in one outing.",
                  .outingDistance([.rowing], metres: 5_000)),
        DiaryTask("water.medium.row-2000m-8m30", .water, .medium, "Row 2,000 m in 8 minutes 30 seconds or less.",
                  detail: paced, .outingPace([.rowing], metres: 2_000, seconds: 510)),
        DiaryTask("water.medium.paddle-5km", .water, .medium, "Paddle 5 km in one outing.",
                  .outingDistance([.paddling], metres: 5_000)),
        DiaryTask("water.medium.total-50km", .water, .medium, "Cover 50 km swimming, rowing or paddling in all.",
                  .totalDistance(waterKinds, metres: 50_000)),

        DiaryTask("water.hard.swim-1500m", .water, .hard, "Swim 1,500 m in one outing.",
                  .outingDistance([.swimming], metres: 1_500)),
        DiaryTask("water.hard.swim-1000m-20min", .water, .hard, "Swim 1,000 m in 20 minutes or less.",
                  detail: paced, .outingPace([.swimming], metres: 1_000, seconds: 20 * 60)),
        DiaryTask("water.hard.row-10000m", .water, .hard, "Row 10,000 m in one outing.",
                  .outingDistance([.rowing], metres: 10_000)),
        DiaryTask("water.hard.row-2000m-7m45", .water, .hard, "Row 2,000 m in 7 minutes 45 seconds or less.",
                  detail: paced, .outingPace([.rowing], metres: 2_000, seconds: 465)),
        DiaryTask("water.hard.total-200km", .water, .hard, "Cover 200 km swimming, rowing or paddling in all.",
                  .totalDistance(waterKinds, metres: 200_000)),

        DiaryTask("water.elite.row-2000m-7m30", .water, .elite, "Row 2,000 m in 7 minutes 30 seconds or less.",
                  detail: paced, .outingPace([.rowing], metres: 2_000, seconds: 450)),
        DiaryTask("water.elite.swim-3800m", .water, .elite, "Swim 3,800 m in one outing.",
                  .outingDistance([.swimming], metres: 3_800)),
        DiaryTask("water.elite.row-half-marathon", .water, .elite, "Row a half marathon (21,097 m) in one outing.",
                  .outingDistance([.rowing], metres: 21_097)),
        DiaryTask("water.elite.swim-1500m-25min", .water, .elite, "Swim 1,500 m in 25 minutes or less.",
                  detail: paced, .outingPace([.swimming], metres: 1_500, seconds: 25 * 60)),
        DiaryTask("water.elite.total-1000km", .water, .elite, "Cover 1,000 km swimming, rowing or paddling in all.",
                  .totalDistance(waterKinds, metres: 1_000_000))
    ]

    // MARK: - Mobility

    private static let mobility: [DiaryTask] = [
        DiaryTask("mobility.easy.ten-minutes", .mobility, .easy, "Do ten minutes of mobility work in one sitting.",
                  .outingDuration(mobilityKinds, seconds: 600)),
        DiaryTask("mobility.easy.yoga", .mobility, .easy, "Log some yoga.", .logOuting([.yoga])),
        DiaryTask("mobility.easy.two-weeks", .mobility, .easy, "Do mobility work in two weeks in a row.",
                  detail: streak, .weeksInARow(mobilityKinds, weeks: 2, minimumSecondsPerWeek: 600)),
        DiaryTask("mobility.easy.two-hours", .mobility, .easy, "Do two hours of mobility work in all.",
                  .totalDuration(mobilityKinds, seconds: 2 * 3_600)),

        DiaryTask("mobility.medium.thirty-minutes", .mobility, .medium, "Do 30 minutes of mobility work in one sitting.",
                  .outingDuration(mobilityKinds, seconds: 30 * 60)),
        DiaryTask("mobility.medium.yoga-pilates-stretching", .mobility, .medium, "Log yoga, Pilates and stretching.",
                  .logEachOuting([[.yoga], [.pilates], [.stretching]])),
        DiaryTask("mobility.medium.four-weeks", .mobility, .medium, "Do mobility work in four weeks in a row.",
                  detail: streak, .weeksInARow(mobilityKinds, weeks: 4, minimumSecondsPerWeek: 600)),
        DiaryTask("mobility.medium.ten-hours", .mobility, .medium, "Do ten hours of mobility work in all.",
                  .totalDuration(mobilityKinds, seconds: 10 * 3_600)),

        DiaryTask("mobility.hard.sixty-minutes", .mobility, .hard, "Do 60 minutes of mobility work in one sitting.",
                  .outingDuration(mobilityKinds, seconds: 60 * 60)),
        DiaryTask("mobility.hard.twelve-weeks", .mobility, .hard, "Do mobility work in twelve weeks in a row.",
                  detail: streak, .weeksInARow(mobilityKinds, weeks: 12, minimumSecondsPerWeek: 600)),
        DiaryTask("mobility.hard.fifty-hours", .mobility, .hard, "Do 50 hours of mobility work in all.",
                  .totalDuration(mobilityKinds, seconds: 50 * 3_600)),

        DiaryTask("mobility.elite.ninety-minutes", .mobility, .elite, "Do 90 minutes of mobility work in one sitting.",
                  .outingDuration(mobilityKinds, seconds: 90 * 60)),
        DiaryTask("mobility.elite.fifty-two-weeks", .mobility, .elite, "Do mobility work in 52 weeks in a row.",
                  detail: streak, .weeksInARow(mobilityKinds, weeks: 52, minimumSecondsPerWeek: 600)),
        DiaryTask("mobility.elite.two-hundred-hours", .mobility, .elite, "Do 200 hours of mobility work in all.",
                  .totalDuration(mobilityKinds, seconds: 200 * 3_600))
    ]
}
